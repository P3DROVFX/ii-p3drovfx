pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.music

Singleton {
    id: root
    property bool started: false
    property bool available: false
    // Packages the helper reported as absent; empty until the first check answers.
    property var missing: []
    property bool connected: false
    property bool paused: false
    property bool pending: false
    property bool failed: false
    property bool busy: false
    property bool live: false
    signal raiseRequested()

    function start(): void {
        if (started || MusicStore.backend.fake || Quickshell.env("II_MUSIC_MPRIS") === "0") return;
        started = true;
        MusicIntegrations.refresh();
        auth("status");
    }

    function auth(action: string): void {
        if (!started || busy) return;
        busy = true;
        failed = false;
        helper.command = ["python3", Directories.scriptPath + "/ytmusic/scrobbler.py", action];
        helper.running = true;
    }

    Process {
        id: helper
        stdout: SplitParser {
            onRead: line => {
                const result = JSON.parse(line);
                if (result.available !== undefined) {
                    root.available = result.available;
                    root.missing = result.missing;
                    root.connected = result.connected;
                    root.paused = result.paused;
                    root.pending = result.pending;
                }
                root.failed = !!result.failed;
            }
        }
        onExited: code => {
            root.busy = false;
            if (code !== 0) root.failed = true;
        }
    }

    readonly property int artTargetPx: 1200

    function mprisArtUrl(rawUrl: string): string {
        const u = MusicStyle.normalizeImageUrl(rawUrl);
        if (!u) return "";
        if (u.startsWith("file://")) return u;
        if (!/^https?:\/\//i.test(u)) return "";
        const m = u.match(/^(https?:\/\/)([^/?#]+)([^?#]*)(\?[^#]*)?(#.*)?$/i);
        if (!m) return "";
        const authority = m[2];
        const path = m[3] || "";
        const query = m[4] || "";
        const hash = m[5] || "";
        // Never publish userinfo or credential query params onto the session D-Bus.
        if (authority.includes("@")) return "";
        if (query && /[?&](?:api[_-]?key|apikey|access[_-]?token|x-emby-token|token|password|passwd|auth|authorization)=/i.test(query))
            return "";
        // Preserve signed URLs untouched so signatures remain valid.
        const signed = query && /[?&](?:x-amz-signature|x-amz-credential|x-goog-signature|x-goog-credential|signature|sig|policy|key-pair-id|expires|hmac|sqp|rs)=/i.test(query);
        if (signed) return u;
        const host = (authority.startsWith("[") ? authority.slice(0, authority.indexOf("]") + 1) : authority.split(":")[0]).toLowerCase();
        // Google CDN (YouTube Music / ggpht): match MusicCover's MusicStyle.thumb sizing at high res.
        if (/(^|\.)(googleusercontent|ggpht)\.com$/.test(host))
            return MusicStyle.thumb(u, root.artTargetPx);
        // Jellyfin primary image endpoint from sources.py defaults to maxWidth=512.
        if (/\/Items\/[^/]+\/Images\/Primary$/i.test(path) && /[?&](?:maxWidth|maxHeight)=\d+/i.test(query)) {
            const nextQuery = query.replace(/([?&](?:maxWidth|maxHeight)=)(\d+)/gi, (_, prefix, val) => {
                const n = Number(val);
                return prefix + (n > 0 && n < root.artTargetPx ? root.artTargetPx : val);
            });
            return m[1] + authority + path + nextQuery + hash;
        }
        return u;
    }

    readonly property var prefs: MusicIntegrations.prefs
    readonly property bool allowed: started && MusicIntegrations.ready && !MusicIntegrations.info.silent
        && !prefs.private && MusicPlayer.hasTrack && (!MusicPlayer.current.isEpisode || prefs.podcasts)
        && (!MusicPlayer.current.isUpload || prefs.uploads)
    readonly property string snapshot: !allowed ? "" : JSON.stringify({
        state: MusicPlayer.state, serial: MusicPlayer.trackSerial,
        title: MusicPlayer.current.title || "",
        // Names only: local and server tracks carry {name,id} objects, which the bridge's
        // string array (xesam:artist) rejects.
        artists: MusicPlayer.current.artists?.length
            ? MusicPlayer.current.artists.map(a => typeof a === "string" ? a : String(a?.name || "")).filter(Boolean)
            : (MusicPlayer.current.artistsText ? [MusicPlayer.current.artistsText] : []),
        album: prefs.album ? MusicPlayer.current.album || "" : "",
        cover: prefs.cover ? root.mprisArtUrl(MusicPlayer.current.coverUrl || "") : "",
        duration: MusicPlayer.durationMs, next: MusicPlayer.canNext, previous: MusicPlayer.canPrevious,
        volume: MusicPlayer.muted ? 0 : MusicPlayer.volume,
        loopStatus: root.loopStatusOf(MusicPlayer.repeatMode),
        shuffle: Boolean(MusicPlayer.shuffled),
        queue: queueLink.address,
        mix: Boolean(MusicMix.enabled && MusicMix.available),
        external: available && connected && !paused && !prefs.lastfm && !failed
    })
    onSnapshotChanged: Qt.callLater(publish)

    function loopStatusOf(mode): string {
        if (mode === "one") return "Track";
        if (mode === "all") return "Playlist";
        return "None";
    }

    function setLoopStatus(status): void {
        const target = status === "Track" ? "one" : status === "Playlist" ? "all" : status === "None" ? "off" : "";
        if (!target) return;
        for (let i = 0; i < 3 && (MusicPlayer.repeatMode || "off") !== target; i++)
            MusicPlayer.cycleRepeat();
    }

    function setShuffle(value): void {
        if (typeof value !== "boolean") return;
        if (Boolean(MusicPlayer.shuffled) !== value)
            MusicPlayer.toggleShuffle();
    }

    function publish(seeked = false): void {
        if (!live || !snapshot) return;
        const data = JSON.parse(snapshot);
        data.position = MusicPlayer.positionMs;
        data.seeked = seeked;
        bridge.write(JSON.stringify(data) + "\n");
    }

    // The integration prefs load from the backend once at start; when that first call misses
    // (backend still booting, or the app opened on a Local/Server source before the online
    // backend answered), MPRIS stayed off for the whole session. Ask again on playback.
    Connections {
        target: MusicPlayer
        enabled: root.started && !MusicIntegrations.ready
        function onStateChanged() {
            if (MusicPlayer.state === "loading" || MusicPlayer.state === "playing")
                MusicIntegrations.refresh();
        }
    }

    Connections {
        target: MusicPlayer
        function onSeekRequested() { root.publish(true); }
        function onPositionMsChanged() { Qt.callLater(root.publish); }
    }

    // Open for as long as the player is on the bus, so private listening hides the queue too.
    MusicQueueLink { id: queueLink; open: bridge.running }

    Process {
        id: bridge
        command: ["python3", Directories.scriptPath + "/ytmusic/mpris.py"]
        stdinEnabled: true
        running: root.allowed && MusicHandoff.alone && ["loading", "playing", "paused"].includes(MusicPlayer.state)
        onStarted: {
            root.live = true;
            root.publish();
        }
        onExited: (code, status) => {
            root.live = false;
            if (code !== 0 && root.allowed && root.connected) root.failed = true;
        }
        stdout: SplitParser {
            onRead: line => {
                if (!root.allowed) return;
                const msg = JSON.parse(line);
                switch (msg.op) {
                case "play": if (MusicPlayer.state === "paused") MusicPlayer.resume(); break;
                case "pause": if (MusicPlayer.isPlaying) MusicPlayer.pause(); break;
                case "toggle": MusicPlayer.togglePlay(); break;
                case "next": MusicPlayer.next(); break;
                case "previous": MusicPlayer.previous(); break;
                case "stop": MusicPlayer.stop(); break;
                case "seek": MusicPlayer.seek(msg.value); break;
                case "volume": MusicPlayer.setVolume(msg.value); break;
                case "loop": root.setLoopStatus(msg.value); break;
                case "shuffle": root.setShuffle(msg.value); break;
                case "raise": root.raiseRequested(); break;
                case "failed": root.failed = true; break;
                }
            }
        }
    }
}
