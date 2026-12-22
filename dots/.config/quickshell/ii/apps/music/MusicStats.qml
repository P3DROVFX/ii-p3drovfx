pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.music
import "MusicStatsLogic.js" as Logic
import "MusicSessionHelpers.js" as SessionHelpers

// What was played on this computer: real play counts, listened time and where each episode
// stopped. Stored in music-stats.json, never sent anywhere; private mode records nothing.
Singleton {
    id: root
    readonly property string path: Directories.appsState + "/music-stats.json"
    property bool ready: false
    property bool writable: false
    property var log: Logic.empty()
    property int version: 0             // bumps when counts change; views read through it
    property int episodesVersion: 0
    readonly property bool allowed: ready && MusicIntegrations.ready && !MusicIntegrations.prefs?.private
    readonly property string thisMonth: { void root.version; return Logic.monthKey(Date.now()); }
    readonly property string thisYear: thisMonth.slice(0, 4)

    // ── Reading ─────────────────────────────────────────────────────────────
    function onlineOnly(id): bool { return MusicSources.sourceKindOf(id) === "online"; }
    function topTracks(period: string, limit: int, accept): var {
        void root.version;
        return Logic.topTracks(root.log, period, limit, accept);
    }
    function topArtists(period: string, limit: int, accept): var {
        void root.version;
        return Logic.topArtists(root.log, period, limit, accept);
    }
    // `source`: "online", "local" or a server id; none for everything.
    function totals(period: string, source): var {
        void root.version;
        return Logic.totals(root.log, period, source || "");
    }
    function newFinds(limit: int, accept): var {
        void root.version;
        return Logic.newFinds(root.log, limit, accept, Date.now());
    }
    function forgotten(limit: int, accept): var {
        void root.version;
        return Logic.forgotten(root.log, limit, accept, Date.now());
    }
    function playsOf(id: string): int {
        void root.version;
        return root.log.tracks[id]?.n ?? 0;
    }
    function lastPlayedOf(id: string): real {
        void root.version;
        return root.log.tracks[id]?.l ?? 0;
    }
    function episodePosition(id): real {
        void root.episodesVersion;
        return root.log.episodes[id || ""]?.p ?? 0;
    }
    function episodeDuration(id): real {
        void root.episodesVersion;
        return root.log.episodes[id || ""]?.d ?? 0;
    }
    function reset(): void {
        root.log = Logic.empty();
        root.version++;
        root.episodesVersion++;
        root.save();
    }

    // ── Recording ───────────────────────────────────────────────────────────
    property var _track: null
    property int _serial: -1
    property real _lastPos: 0
    property real _heard: 0             // seconds heard of the current track
    property real _unsaved: 0           // of those, not yet added to the log
    property bool _counted: false

    function start(): void {}           // instantiates the singleton

    function _flush(): void {
        if (root._track && root._unsaved > 0 && root.allowed) {
            Logic.addSeconds(root.log, root._track.id, root._unsaved, Date.now());
            root._scheduleSave();
        }
        root._unsaved = 0;
    }
    function _begin(): void {
        root._flush();
        const c = MusicPlayer.current;
        root._serial = MusicPlayer.trackSerial;
        root._lastPos = MusicPlayer.positionMs;
        root._heard = 0;
        root._counted = false;
        root._track = c?.videoId ? {
            id: c.videoId, title: c.title || "", artists: Array.from(c.artists || []), artistIds: Array.from(c.artistIds || []),
            album: c.album || "", albumId: c.albumId || "", cover: SessionHelpers.cleanCoverUrl(c.coverUrl || ""),
            duration: Math.round((c.durationMs || 0) / 1000), episode: !!c.isEpisode
        } : null;
    }
    function _observe(): void {
        if (MusicPlayer.trackSerial !== root._serial) return root._begin();
        const pos = MusicPlayer.positionMs;
        const step = pos - root._lastPos;
        root._lastPos = pos;
        // Seeks and pauses are not listening: only steps the clock itself could have made.
        if (!root._track || !root.allowed || !MusicPlayer.isPlaying || step <= 0 || step > 5000) return;
        root._heard += step / 1000;
        root._unsaved += step / 1000;
        const duration = MusicPlayer.durationMs / 1000 || root._track.duration;
        if (root._track.episode) {
            episodeTimer.running = true;
        } else if (!root._counted && root._heard >= Logic.countsAfter(duration)) {
            root._counted = true;
            Logic.addPlay(root.log, Object.assign({}, root._track, { duration: Math.round(duration) }), Date.now());
            root._flush();
            root.version++;
            root._scheduleSave();
        }
    }
    function saveEpisode(): void {
        if (!root.allowed || !root._track?.episode || root._serial !== MusicPlayer.trackSerial) return;
        if (Logic.setEpisode(root.log, root._track.id, root._lastPos, MusicPlayer.durationMs, Date.now())) {
            root.episodesVersion++;
            root._scheduleSave();
        }
    }
    function _scheduleSave(): void { if (!saveTimer.running) saveTimer.start(); }
    function save(): void {
        saveTimer.stop();
        if (root.ready && root.writable) store.setText(JSON.stringify(root.log));
    }
    function shutdown(): void {
        root.saveEpisode();
        root._flush();
        root.save();
    }

    Connections {
        target: MusicPlayer
        function onPositionMsChanged() { root._observe(); }
        function onStateChanged() {
            if (["paused", "idle"].includes(MusicPlayer.state)) {
                root.saveEpisode();
                root._flush();
            }
        }
    }
    Timer { id: episodeTimer; interval: 10000; onTriggered: root.saveEpisode() }
    Timer { id: saveTimer; interval: 15000; onTriggered: { root._flush(); root.save(); } }

    FileView {
        id: store
        path: root.path
        printErrors: false
        atomicWrites: true
        blockWrites: true
        onLoaded: {
            root.log = Logic.parse(store.text());
            root.writable = true;
            root.ready = true;
            root.version++;
            root.episodesVersion++;
        }
        onLoadFailed: error => {
            root.writable = error === FileViewError.FileNotFound;
            root.ready = true;
        }
        onSaveFailed: root.writable = false
    }
}
