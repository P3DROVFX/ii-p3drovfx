pragma Singleton
pragma ComponentBehavior: Bound

import qs
import qs.modules.common
import QtQuick
import QtMultimedia
import Quickshell
import Quickshell.Io

/**
 * XDG sound theme event player (freedesktop sound theme & naming specs, simplified).
 *
 * Discovers themes from /usr/share/sounds and ~/.local/share/sounds, resolves
 * event names against the configured theme with fallback to inherited themes
 * and freedesktop.
 *
 * Sounds are played by pw-play, a process that is gone once they end. Qt
 * Multimedia never unloads: the first sound it played left FFmpeg, PulseAudio and
 * four threads in the shell for good (~40 MB resident). It is only used for what
 * pw-play cannot do (the alarm's loop and fade, repeated theme previews) and where
 * pw-play is missing or refuses the file.
 *
 * Playback entry points:
 *  - playEvent(category, events): gated by Config.options.sounds.enable and
 *    Config.options.sounds[category], rate-limited per category, honors
 *    per-event custom file overrides (Config.options.sounds.custom).
 *  - preview(themeId, events): ungated, for the settings page. Resolves
 *    theme-first so each card demos its own sounds, and repeats very short
 *    samples so they're actually audible.
 *  - startLoop/stopLoop: continuous ring (alarms); ignores the master switch,
 *    the caller checks its own category toggle. Supports gentle fade-in.
 */
Singleton {
    id: root

    // [{id, dir, name, comment, inherits}]
    property list<var> themes: []
    property bool indexReady: false
    property var _soundFiles: ({})
    property var _lastPlayed: ({})
    readonly property real _initTime: Date.now()
    readonly property var _minIntervalMs: ({
        notifications: 500,
        volumeChange: 150,
        screenshot: 300,
        devices: 1000
    })
    // Suppress categories that misfire while services settle on startup:
    // UPower flips isPluggedIn once real values arrive, Bluetooth/KDE Connect
    // report already-connected devices as "new", lock-on-startup engages late.
    readonly property var _startupGraceMs: ({
        battery: 5000,
        devices: 10000,
        lock: 10000
    })

    readonly property real volume: (Config.options.sounds.volume ?? 100) / 100
    readonly property bool activePlayback: soundProcess0.running || soundProcess1.running || blipProcess.running || playersLoader.active
    readonly property list<string> _extensions: ["oga", "ogg", "wav"]

    function rescan() {
        root.indexReady = false;
        themeScanProc.running = true;
        fileScanProc.running = true;
    }

    Component.onCompleted: rescan()

    /**
     * Resolve event names to a playable file url.
     * `events` is a name or a list of names ordered by preference.
     * Default order tries each event name across the whole theme chain
     * (selected theme, its Inherits, freedesktop) — right for real playback
     * where the event's meaning matters most. With themeFirst, each theme is
     * exhausted before falling back — right for previews, where hearing the
     * card's own theme matters most.
     */
    // Lists that cross the QML boundary (Repeater models, list properties)
    // arrive as QVariantList sequences where Array.isArray is false, so
    // normalize by shape instead.
    function _toNames(events) {
        return typeof events === "string" ? [events] : Array.from(events);
    }

    function resolve(events, themeId, themeFirst) {
        const names = root._toNames(events);
        const chain = root._themeChain(themeId ?? Config.options.sounds.theme);
        if (themeFirst) {
            for (const dir of chain) {
                for (const name of names) {
                    const url = root._fileUrl(dir, name);
                    if (url !== "") return url;
                }
            }
        } else {
            for (const name of names) {
                for (const dir of chain) {
                    const url = root._fileUrl(dir, name);
                    if (url !== "") return url;
                }
            }
        }
        return "";
    }

    function _fileUrl(dir, name) {
        for (const ext of root._extensions) {
            const path = `${dir}/stereo/${name}.${ext}`;
            if (root._soundFiles[path]) return "file://" + path;
        }
        return "";
    }

    function _themeChain(themeId) {
        const dirs = [];
        const visited = {};
        const queue = [themeId];
        while (queue.length > 0) {
            const id = queue.shift();
            if (!id || visited[id]) continue;
            visited[id] = true;
            const theme = root.themes.find(t => t.id === id);
            dirs.push(theme?.dir ?? `/usr/share/sounds/${id}`);
            if (theme?.inherits) queue.push(...theme.inherits.split(",").map(s => s.trim()));
        }
        if (!visited["freedesktop"]) dirs.push("/usr/share/sounds/freedesktop");
        return dirs;
    }

    /** True if the theme itself ships any of these event sounds (no fallback). */
    function hasOwnSound(themeId, events) {
        const names = root._toNames(events);
        const theme = root.themes.find(t => t.id === themeId);
        const dir = theme?.dir ?? `/usr/share/sounds/${themeId}`;
        return names.some(name => root._fileUrl(dir, name) !== "");
    }

    /** Number of sound files a theme ships. */
    function soundCount(themeId) {
        const theme = root.themes.find(t => t.id === themeId);
        const dir = (theme?.dir ?? `/usr/share/sounds/${themeId}`) + "/";
        return Object.keys(root._soundFiles).filter(path => path.startsWith(dir)).length;
    }

    function _customUrl(category) {
        const custom = Config.options.sounds.custom[category] ?? "";
        if (custom === "") return "";
        return custom.startsWith("file://") ? custom : "file://" + custom;
    }

    function playEvent(category, events) {
        if (!Config.options.sounds.enable) return;
        if (!Config.options.sounds[category]) return;

        const now = Date.now();
        if (now - root._initTime < (root._startupGraceMs[category] ?? 0)) return;
        const minInterval = root._minIntervalMs[category] ?? 0;
        if (minInterval > 0 && now - (root._lastPlayed[category] ?? 0) < minInterval) return;

        const url = root._customUrl(category) || root.resolve(events);
        if (url === "") return;
        root._lastPlayed[category] = now;
        // Volume blips restart a dedicated player: rapid changes cut the
        // previous tick short instead of stacking overlapping ones.
        root._playUrl(url, category === "volumeChange" ? "blip" : "");
    }

    function playEventFile(category, path) {
        if (!Config.options.sounds.enable) return;
        if (!Config.options.sounds[category]) return;
        root._playUrl(path.startsWith("file://") ? path : "file://" + path);
    }

    function preview(themeId, events) {
        const url = root.resolve(events, themeId, true);
        if (url !== "") root._playUrl(url, "preview");
    }

    function previewFile(path) {
        if (!path) return;
        root._playUrl(path.startsWith("file://") ? path : "file://" + path);
    }

    property int _poolIndex: 0
    // Reduced from 8000 to 3000: the QtMultimedia backend (ffmpeg + libpulse/PipeWire + VA-API)
    // keeps 80-100 MB resident while any MediaPlayer exists. 3s is enough to cover
    // rapid consecutive sounds (notification bursts) without holding the backend idle.
    readonly property int playersIdleUnloadMs: 3000
    // Urls pw-play failed on, "*" when it is not installed.
    property var _inProcessUrls: ({})
    property int _processIndex: 0

    component SoundProcess: Process {
        id: soundProcess
        property string url: ""
        property string playerName: ""
        // A newer sound took this process over: its exit is not a failure.
        property bool replaced: false

        function play(url, playerName) {
            soundProcess.replaced = soundProcess.replaced || soundProcess.running;
            soundProcess.url = url;
            soundProcess.playerName = playerName;
            // Through sh, so a missing pw-play is an exit code (127) as well.
            // Mark as an Event stream + shell-sound marker so mixers and the
            // expanded OSD ignore transient shell feedback ticks (shell sounds
            // already have their own fixed slider).
            soundProcess.exec(["sh", "-c", 'exec pw-play --volume "$1" --media-role Event -P "{ application.name = quickshell ii.shell.sound = true }" -- "$2" 2>/dev/null',
                "sh", Math.max(0, Math.min(1, root.volume)).toFixed(3), url.replace(/^file:\/\//, "")]);
        }

        onExited: (exitCode, exitStatus) => {
            if (soundProcess.replaced) {
                soundProcess.replaced = false;
                return;
            }
            if (exitCode === 0)
                return;
            root._inProcessUrls[exitCode === 127 ? "*" : soundProcess.url] = true;
            root._playInProcess(soundProcess.url, soundProcess.playerName);
        }
    }

    SoundProcess { id: soundProcess0 }
    SoundProcess { id: soundProcess1 }
    SoundProcess { id: blipProcess }

    function _playUrl(url, dedicatedPlayerName) {
        const name = dedicatedPlayerName ?? "";
        if (name === "preview" || root._inProcessUrls["*"] || root._inProcessUrls[url]) {
            root._playInProcess(url, name);
            return;
        }
        if (name === "blip") {
            blipProcess.play(url, name);
            return;
        }
        root._processIndex = 1 - root._processIndex;
        (root._processIndex === 0 ? soundProcess0 : soundProcess1).play(url, name);
    }

    function _playInProcess(url, dedicatedPlayerName) {
        const players = root._ensurePlayers();
        let player = dedicatedPlayerName === "blip" ? players.blipPlayer : (dedicatedPlayerName === "preview" ? players.previewPlayer : null);
        if (!player) {
            player = players.pool[root._poolIndex];
            root._poolIndex = (root._poolIndex + 1) % players.pool.length;
        }
        player.stop();
        player.source = url;
        player.play();
        // Keep a short safety timeout for decode failures, but let playback
        // state changes cancel it for long custom notification sounds.
        playersUnloadTimer.restart();
    }

    // Continuous ring for alarms; bypasses the master switch on purpose:
    // disabling UI blips shouldn't silence a wake-up alarm.
    // fadeSeconds > 0 ramps the volume from silent for a gentle wake.
    function startLoop(category, events, fadeSeconds) {
        const url = root._customUrl(category) || root.resolve(events);
        if (url === "") return;
        const players = root._ensurePlayers();
        playersUnloadTimer.stop();
        players.loopFadeAnim.stop();
        players.loopPlayer.stop();
        players.loopPlayer.volumeScale = 1;
        if (fadeSeconds > 0) {
            players.loopPlayer.volumeScale = 0;
            players.loopFadeAnim.duration = fadeSeconds * 1000;
            players.loopFadeAnim.start();
        }
        players.loopPlayer.source = url;
        players.loopPlayer.play();
    }

    function stopLoop() {
        // Nothing can be looping if the pool was never built.
        if (!playersLoader.item) return;
        playersLoader.item.loopFadeAnim.stop();
        playersLoader.item.loopPlayer.stop();
        playersUnloadTimer.restart();
    }

    // Instantiating MediaPlayer/MediaDevices links QtMultimedia's backend — ffmpeg, VA-API and
    // libpulse — and starts an audio thread, none of which is needed until a sound actually
    // plays. Keep the pool lazy and tear it down after a quiet period; event sounds are short
    // and the next playback simply rebuilds the small pool.
    component EventPlayer: MediaPlayer {
        id: eventPlayer

        property real volumeScale: 1
        required property var outputDevice

        onPlaybackStateChanged: root._handlePlayerStateChanged(eventPlayer)

        audioOutput: AudioOutput {
            // Explicitly follow the system default so event sounds move with
            // output switches instead of sticking to the device at creation.
            device: eventPlayer.outputDevice
            volume: root.volume * eventPlayer.volumeScale
        }
    }

    component SoundPlayers: Item {
        readonly property list<MediaPlayer> pool: [player0, player1]
        readonly property list<MediaPlayer> allPlayers: [player0, player1, blip, preview, loop]
        readonly property MediaPlayer blipPlayer: blip
        readonly property MediaPlayer previewPlayer: preview
        readonly property MediaPlayer loopPlayer: loop
        readonly property NumberAnimation loopFadeAnim: loopFade

        function stopAll() {
            loopFade.stop();
            player0.stop();
            player1.stop();
            blip.stop();
            preview.stop();
            loop.stop();
        }

        MediaDevices {
            id: mediaDevices
        }

        EventPlayer { id: player0; outputDevice: mediaDevices.defaultAudioOutput }
        EventPlayer { id: player1; outputDevice: mediaDevices.defaultAudioOutput }

        EventPlayer { id: blip; outputDevice: mediaDevices.defaultAudioOutput }

        EventPlayer {
            id: preview
            outputDevice: mediaDevices.defaultAudioOutput

            // Sub-150ms samples (like FreeDesktop's 67ms volume tick) are nearly
            // imperceptible as a one-shot preview — repeat them a few times.
            onDurationChanged: loops = (duration > 0 && duration < 150) ? 3 : 1
        }

        EventPlayer {
            id: loop
            outputDevice: mediaDevices.defaultAudioOutput
            loops: MediaPlayer.Infinite
        }

        NumberAnimation {
            id: loopFade
            target: loop
            property: "volumeScale"
            from: 0
            to: 1
            easing.type: Easing.InQuad
        }
    }

    Loader {
        id: playersLoader
        active: false
        sourceComponent: SoundPlayers {}
    }

    Timer {
        id: playersUnloadTimer
        interval: root.playersIdleUnloadMs
        repeat: false
        onTriggered: root._releasePlayers()
    }

    function _ensurePlayers() {
        playersUnloadTimer.stop();
        playersLoader.active = true;
        return playersLoader.item;
    }

    function _handlePlayerStateChanged(player) {
        if (!playersLoader.item)
            return;
        if (player.playbackState === MediaPlayer.PlayingState) {
            playersUnloadTimer.stop();
            return;
        }
        root._schedulePlayersUnload();
    }

    function _schedulePlayersUnload() {
        const players = playersLoader.item;
        if (!players)
            return;
        const active = Array.from(players.allPlayers)
            .some(player => player.playbackState === MediaPlayer.PlayingState);
        if (!active)
            playersUnloadTimer.restart();
    }

    function _releasePlayers() {
        if (!playersLoader.item)
            return;
        playersLoader.item.stopAll();
        playersLoader.active = false;
        root._poolIndex = 0;
    }

    // Screen lock/unlock. No mainstream theme ships screen-locked/unlocked
    // sounds, so the service login/logout pair acts as the audible fallback.
    Connections {
        target: GlobalStates
        function onScreenLockedChanged() {
            root.playEvent("lock", GlobalStates.screenLocked
                ? ["screen-locked", "service-logout"]
                : ["screen-unlocked", "service-login"]);
        }
    }

    // Login sound: PersistentProperties survives QML live-reloads within the
    // same process, so this only fires once per shell process (= per session).
    PersistentProperties {
        id: session
        reloadableId: "soundServiceSession"
        property bool loginSoundPlayed: false
    }

    function _maybePlayLoginSound() {
        if (session.loginSoundPlayed || !root.indexReady || !Config.ready) return;
        session.loginSoundPlayed = true;
        root.playEvent("session", ["desktop-login", "service-login"]);
    }

    Connections {
        target: Config
        function onReadyChanged() {
            root._maybePlayLoginSound();
        }
    }

    // ── Theme installation ────────────────────────────────────────────────
    signal installFinished(bool success, string message)

    function installFromArchive(archivePath) {
        if (installProc.running) return;
        installProc.archivePath = archivePath.startsWith("file://") ? archivePath.substring(7) : archivePath;
        installProc.running = true;
    }

    Process {
        id: installProc
        property string archivePath: ""
        command: ["bash", "-c", `
            set -e
            dest="$HOME/.local/share/sounds"
            mkdir -p "$dest"
            tmp=$(mktemp -d)
            trap 'rm -rf "$tmp"' EXIT
            bsdtar -xf "$1" -C "$tmp"
            found=""
            if [ -f "$tmp/index.theme" ]; then
                name=$(basename "$1"); name="\${name%%.tar*}"; name="\${name%.zip}"
                mkdir -p "$dest/$name"
                cp -a "$tmp"/. "$dest/$name/"
                found="$name"
            else
                for d in "$tmp"/*/; do
                    [ -f "$d/index.theme" ] || continue
                    cp -a "$d" "$dest/"
                    found="$found $(basename "$d")"
                done
            fi
            [ -n "$found" ] || { echo "NO_THEME"; exit 1; }
            echo "OK$found"
        `, "--", installProc.archivePath]
        stdout: StdioCollector {
            onStreamFinished: {
                const out = text.trim();
                if (out.startsWith("OK")) {
                    root.rescan();
                    root.installFinished(true, Translation.tr("Installed: %1").arg(out.substring(2).trim()));
                } else {
                    root.installFinished(false, Translation.tr("No sound theme (index.theme) found in archive"));
                }
            }
        }
        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0) {
                root.installFinished(false, Translation.tr("Extraction failed — is the archive valid?"));
            }
        }
    }

    // ── Theme discovery ───────────────────────────────────────────────────
    Process {
        id: themeScanProc
        command: ["bash", "-c", `
            for dir in /usr/share/sounds/* "$HOME/.local/share/sounds"/*; do
                [ -f "$dir/index.theme" ] || continue
                grep -q '^Hidden=true' "$dir/index.theme" && continue
                jq -n --arg id "$(basename "$dir")" --arg dir "$dir" \
                    --arg name "$(sed -n 's/^Name=//p' "$dir/index.theme" | head -1)" \
                    --arg comment "$(sed -n 's/^Comment=//p' "$dir/index.theme" | head -1)" \
                    --arg inherits "$(sed -n 's/^Inherits=//p' "$dir/index.theme" | head -1)" \
                    '{id: $id, dir: $dir, name: (if $name == "" then $id else $name end), comment: $comment, inherits: $inherits}'
            done | jq -s 'sort_by(.name)'
        `]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    // The freedesktop index.theme just says "Name=Default"; label
                    // it like KDE does so users recognize it as the fallback theme.
                    root.themes = JSON.parse(text).map(t => t.id === "freedesktop" ? Object.assign({}, t, {
                        name: "FreeDesktop",
                        comment: Translation.tr("Fallback sound theme from freedesktop.org")
                    }) : t);
                } catch (e) {
                    console.warn("[SoundService] Failed to parse theme list:", e);
                }
            }
        }
    }

    Process {
        id: fileScanProc
        command: ["bash", "-c", `find -L /usr/share/sounds "$HOME/.local/share/sounds" -maxdepth 3 -type f \\( -name '*.oga' -o -name '*.ogg' -o -name '*.wav' \\) 2>/dev/null`]
        stdout: StdioCollector {
            onStreamFinished: {
                const files = {};
                for (const line of text.split("\n")) {
                    if (line !== "") files[line] = true;
                }
                root._soundFiles = files;
                root.indexReady = true;
                root._maybePlayLoginSound();
            }
        }
    }
}
