pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.video
import qs.services
import qs.video

Item {
    id: root

    property var player: null
    property var osd: null
    property var window: null
    property bool chromeVisible: true
    property bool pipActive: false
    property bool menuOpen: false
    property bool sheetOpen: false
    property bool dockShown: false
    property real dockCoveredPx: 0

    signal closeMenuRequested()

    readonly property var engine: root.player ? root.player.engine : null
    readonly property var caps: root.player ? root.player.caps : ({})
    readonly property var current: VideoStore.current
    readonly property string currentPath: root.current ? String(root.current.path || "") : ""
    readonly property bool isPlaying: Boolean(root.engine && root.engine.playing)
    readonly property bool isPaused: Boolean(root.engine ? root.engine.paused : true)
    readonly property bool isEnded: Boolean(root.engine && root.engine.status === "ended")
    readonly property bool isError: Boolean(root.engine && root.engine.status === "error")
    readonly property bool isLoading: Boolean(root.engine && (root.engine.status === "loading" || root.engine.status === "buffering"))
    readonly property real position: root.engine ? Number(root.engine.position || 0) : 0
    readonly property real duration: root.engine ? Number(root.engine.duration || 0) : 0
    readonly property real buffered: root.engine ? Number(root.engine.buffered || 0) : 0

    property bool showResumeAsk: false
    property real resumeAskPos: 0
    property bool showUpNext: false
    property int upNextSeconds: 5
    property var upNextItem: null
    property bool loadingDelayed: false

    property int _lastSerial: -1
    property string _loadedPath: ""
    property bool _prefsRestored: false
    property string _savedPipGeometry: ""
    property string _lastAtEnd: ""
    property real _pendingPipScale: 1.0
    property bool _hasPendingPipScale: false
    // Last size with the right proportion, to tell which side the user pulled.
    property size _pipFitted: Qt.size(0, 0)
    property int _lastPid: 0
    property var _lastApplied: ({})
    property real _pendingSeekTarget: -1
    property real _pendingSeekDelta: 0

    readonly property var speedPresets: [0.5, 0.75, 1, 1.25, 1.5, 2]

    visible: false
    width: 0
    height: 0

    function decoderLabel(raw: string): string {
        const s = String(raw || "").trim().toLowerCase();
        if (!s || s === "no" || s === "none")
            return Translation.tr("Software");
        if (s.indexOf("vaapi") >= 0)
            return Translation.tr("Hardware (VA-API)");
        if (s.indexOf("nvdec") >= 0 || s.indexOf("cuda") >= 0)
            return Translation.tr("Hardware (NVDEC)");
        if (s.indexOf("vdpau") >= 0)
            return Translation.tr("Hardware (VDPAU)");
        if (s.indexOf("vulkan") >= 0)
            return Translation.tr("Hardware (Vulkan)");
        if (s.indexOf("drm") >= 0)
            return Translation.tr("Hardware (DRM)");
        return Translation.tr("Hardware (%1)").arg(raw);
    }

    function effectiveSubtitlePosition(): real {
        const userPos = Number(VideoStore.opt("subPosition") ?? 100);
        const e = root.engine;
        const p = root.player;
        if (!root.dockShown || root.pipActive || !e || !p || p.height <= 0 || root.dockCoveredPx <= 0)
            return userPos;

        const fillMode = String(e.fillMode || "fit");
        let bottomGapPx = 0;
        if (fillMode === "fit" || fillMode === "original") {
            const vw = Number(e.videoWidth || 0);
            const vh = Number(e.videoHeight || 0);
            if (vw > 0 && vh > 0) {
                const zoomFactor = Math.pow(2, Number(e.zoom || 0));
                const scale = fillMode === "original" ? zoomFactor : Math.min(p.width / vw, p.height / vh) * zoomFactor;
                const renderedH = vh * scale;
                bottomGapPx = Math.max(0, (p.height - renderedH) / 2);
            }
        }
        if (root.dockCoveredPx <= bottomGapPx)
            return userPos;

        const coveredPct = (root.dockCoveredPx / p.height) * 100;
        const lifted = Math.max(0, Math.min(100, Math.floor(100 - coveredPct - 2)));
        return Math.min(userPos, lifted);
    }

    function syncSubtitlePosition(force: bool): void {
        const e = root.engine;
        if (!e)
            return;
        const target = root.effectiveSubtitlePosition();
        if (force || Math.abs(Number(e.subtitlePosition) - target) > 0.01)
            e.subtitlePosition = target;
    }

    function _syncPositionInterval(): void {
        if (!root.engine)
            return;
        root.engine.positionInterval = root.pipActive ? 1000 : (root.chromeVisible ? 250 : 0);
    }

    function _applyKey(key: string, value: var, force: bool, applyFn: var): void {
        if (!force && root._lastApplied[key] === value)
            return;
        root._lastApplied[key] = value;
        applyFn(value);
    }

    function _osd(icon: string, text: string, level: real): void {
        if (root.osd && typeof root.osd.show === "function")
            root.osd.show(icon, text, level !== undefined ? level : -1);
    }

    function _saveCurrentProgress(): void {
        if (!root._loadedPath || !root.engine)
            return;
        const pos = Number(root.engine.position || 0);
        const dur = Number(root.engine.duration || 0);
        const title = root.current ? String(root.current.title || "") : "";
        if (dur > 0 && pos > 0)
            VideoStore.saveProgress(root._loadedPath, pos, dur, title);
    }

    function applyGlobalSettings(force: bool): void {
        const e = root.engine;
        if (!e)
            return;
        const doForce = Boolean(force);
        const boost = Boolean(VideoStore.opt("boost"));
        root._applyKey("boost", boost, doForce, v => { e.volumeMax = v ? 150 : 100; });
        if (VideoStore.opt("rememberVolume")) {
            root._applyKey("volume", Number(VideoStore.opt("volume")), doForce, v => {
                const target = Math.min(e.volumeMax, v);
                if (Math.abs(e.volume - target) > 0.01)
                    e.volume = target;
            });
        }
        root._applyKey("muted", Boolean(VideoStore.opt("muted")), doForce, v => {
            if (e.muted !== v)
                e.muted = v;
        });
        if (VideoStore.opt("rememberSpeed")) {
            root._applyKey("speed", Number(VideoStore.opt("speed")), doForce, v => {
                if (Math.abs(e.speed - v) > 0.001)
                    e.speed = v;
            });
        }
        root._applyKey("hwdec", String(VideoStore.opt("hwdec") || "auto"), doForce, v => { e.hwdec = v; });
        root._applyKey("quality", String(VideoStore.opt("quality") || "balanced"), doForce, v => { e.quality = v; });
        root._applyKey("fillMode", String(VideoStore.opt("fillMode") || "fit"), doForce, v => { e.fillMode = v; });
        root._applyKey("normalize", Boolean(VideoStore.opt("normalize")), doForce, v => { e.normalize = v; });
        root._applyKey("audioDevice", String(VideoStore.opt("audioDevice") || "auto"), doForce, v => { e.audioDevice = v; });
        root._applyKey("audioLang", String(VideoStore.opt("audioLang") || ""), doForce, v => { e.preferredAudioLanguage = v; });
        root._applyKey("subLang", String(VideoStore.opt("subLang") || ""), doForce, v => { e.preferredSubtitleLanguage = v; });
        root._applyKey("subAuto", Boolean(VideoStore.opt("subAuto")), doForce, v => { e.autoLoadSubtitles = v; });
        root._applyKey("subScale", Number(VideoStore.opt("subScale") || 1), doForce, v => { e.subtitleScale = v; });
        root._applyKey("subFont", String(VideoStore.opt("subFont") || ""), doForce, v => { e.subtitleFont = v; });
        const sc = String(VideoStore.opt("subColor") || "");
        if (sc)
            root._applyKey("subColor", sc, doForce, v => { e.subtitleColor = v; });
        root._applyKey("subOutline", Number(VideoStore.opt("subOutline")), doForce, v => { e.subtitleOutline = v; });
        const sb = String(VideoStore.opt("subBackground") || "");
        root._applyKey("subBackground", sb ? sb : "transparent", doForce, v => { e.subtitleBackground = v; });
        root._applyKey("subKeepAss", Boolean(VideoStore.opt("subKeepAss")), doForce, v => { e.subtitleKeepAss = v; });
        root._applyKey("subPosition", Number(VideoStore.opt("subPosition")), doForce, _ => { root.syncSubtitlePosition(doForce); });
        const curAtEnd = String(VideoStore.opt("atEnd") || "next");
        if (root._lastAtEnd !== "" && curAtEnd !== root._lastAtEnd && root.showUpNext)
            root.cancelUpNext();
        else if (curAtEnd !== "next" && root.showUpNext)
            root.cancelUpNext();
        root._lastAtEnd = curAtEnd;
        root._syncPositionInterval();
    }

    function _restoreFilePrefs(path: string): void {
        const e = root.engine;
        if (!e || !path || root._prefsRestored)
            return;
        root._prefsRestored = true;
        const prefs = VideoStore.filePrefs(path);
        if (!prefs)
            return;
        if (prefs.audioDelay !== undefined)
            e.audioDelay = Number(prefs.audioDelay);
        if (prefs.subtitleDelay !== undefined)
            e.subtitleDelay = Number(prefs.subtitleDelay);
        if (prefs.audioTrack !== undefined && root.caps.tracks)
            e.selectAudioTrack(Number(prefs.audioTrack));
        if (prefs.subtitleTrack !== undefined && root.caps.tracks)
            e.selectSubtitleTrack(Number(prefs.subtitleTrack));
    }

    function saveFilePref(patch: var): void {
        if (root._loadedPath)
            VideoStore.setFilePrefs(root._loadedPath, patch);
    }

    function loadCurrent(force: bool): void {
        const e = root.engine;
        const path = root.currentPath;
        if (!e || !path)
            return;
        const serial = VideoStore.openSerial !== undefined ? VideoStore.openSerial : 0;
        if (!force && serial === root._lastSerial && path === root._loadedPath)
            return;
        if (root._loadedPath && root._loadedPath !== path)
            root._saveCurrentProgress();
        root._lastSerial = serial;
        root._loadedPath = path;
        root._prefsRestored = false;
        root.showUpNext = false;
        upNextTimer.stop();
        root.showResumeAsk = false;
        resumeAskTimer.stop();
        seekAccumTimer.stop();
        root._pendingSeekTarget = -1;
        root._pendingSeekDelta = 0;

        const resumeMode = String(VideoStore.opt("resume") || "always");
        const savedPos = VideoStore.resumePosition(path);
        let startAt = Number(VideoStore.startAtPending || 0);
        if (startAt <= 0 && resumeMode === "always" && savedPos > 2)
            startAt = savedPos;
        else if (resumeMode === "ask" && savedPos > 5) {
            root.resumeAskPos = savedPos;
            root.showResumeAsk = true;
            resumeAskTimer.restart();
        }
        e.startAt = Math.max(0, startAt);
        e.paused = !VideoStore.autoPlayPending;
        if (e.source === path)
            e.source = "";
        e.source = path;
    }

    function retry(): void {
        if (!root.engine || !root.currentPath)
            return;
        root.loadCurrent(true);
    }

    function acceptResume(): void {
        if (root.engine && root.resumeAskPos > 0) {
            root.engine.seek(root.resumeAskPos);
            root._osd("history", VideoStyle.formatTime(root.resumeAskPos, root.duration >= 3600), -1);
        }
        root.showResumeAsk = false;
        resumeAskTimer.stop();
        seekAccumTimer.stop();
        root._pendingSeekTarget = -1;
        root._pendingSeekDelta = 0;
    }

    function dismissResume(): void {
        root.showResumeAsk = false;
        resumeAskTimer.stop();
        seekAccumTimer.stop();
        root._pendingSeekTarget = -1;
        root._pendingSeekDelta = 0;
    }

    function cancelUpNext(): void {
        root.showUpNext = false;
        upNextTimer.stop();
    }

    function playNext(): void {
        root.cancelUpNext();
        root._saveCurrentProgress();
        const idx = VideoQueue.next();
        if (idx >= 0)
            VideoStore.switchToQueueItem(idx);
    }

    function playPrevious(): void {
        root.cancelUpNext();
        root._saveCurrentProgress();
        const curPos = root.engine ? Number(root.engine.position || 0) : 0;
        if (curPos > 5 && root.engine) {
            root.engine.seek(0);
            return;
        }
        const idx = VideoQueue.previous();
        if (idx >= 0)
            VideoStore.switchToQueueItem(idx);
    }

    function togglePlay(): void {
        if (!root.engine)
            return;
        root.cancelUpNext();
        if (root.isEnded) {
            root.engine.seek(0);
            root.engine.paused = false;
            root._osd("replay", Translation.tr("Playing"), -1);
            return;
        }
        const wasPlaying = root.isPlaying;
        root.engine.togglePause();
        root._osd(wasPlaying ? "pause" : "play_arrow", wasPlaying ? Translation.tr("Paused") : Translation.tr("Playing"), -1);
    }

    function seekTo(sec: real): void {
        const e = root.engine;
        const dur = e ? Number(e.duration || 0) : 0;
        if (!e || dur <= 0)
            return;
        seekAccumTimer.stop();
        root._pendingSeekTarget = -1;
        root._pendingSeekDelta = 0;
        const t = Math.max(0, Math.min(dur, sec));
        e.seek(t);
    }

    function seekBy(delta: real): void {
        const e = root.engine;
        const dur = e ? Number(e.duration || 0) : 0;
        if (!e || dur <= 0)
            return;
        const base = (seekAccumTimer.running && root._pendingSeekTarget >= 0)
            ? root._pendingSeekTarget
            : Number(e.position || 0);
        const t = Math.max(0, Math.min(dur, base + delta));
        root._pendingSeekTarget = t;
        root._pendingSeekDelta = seekAccumTimer.running ? (root._pendingSeekDelta + delta) : delta;
        seekAccumTimer.restart();
        e.seekRelative(delta);
        const totalDelta = root._pendingSeekDelta;
        const icon = delta >= 0 ? "forward_10" : "replay_10";
        const label = (totalDelta >= 0 ? "+" : "−") + Math.abs(Math.round(totalDelta)) + " s · " + VideoStyle.formatTime(t, dur >= 3600);
        root._osd(icon, label, t / dur);
    }

    function setVolume(vol: real): void {
        if (!root.engine)
            return;
        const maxV = root.engine.volumeMax || 100;
        const v = Math.max(0, Math.min(maxV, Math.round(vol)));
        root.engine.volume = v;
        if (VideoStore.opt("rememberVolume"))
            VideoStore.set("volume", v);
        if (v > 0 && root.engine.muted) {
            root.engine.muted = false;
            VideoStore.set("muted", false);
        }
        root._osd(v <= 0 ? "volume_off" : (v < 50 ? "volume_down" : "volume_up"), v + "%", v / Math.max(100, maxV));
    }

    function adjustVolume(delta: real): void {
        if (!root.engine)
            return;
        root.setVolume(root.engine.volume + delta);
    }

    function toggleMute(): void {
        if (!root.engine)
            return;
        const next = !root.engine.muted;
        root.engine.muted = next;
        VideoStore.set("muted", next);
        root._osd(next ? "volume_off" : "volume_up", next ? Translation.tr("Muted") : Math.round(root.engine.volume) + "%", next ? 0 : root.engine.volume / Math.max(100, root.engine.volumeMax || 100));
    }

    function setSpeed(s: real): void {
        if (!root.engine)
            return;
        const clamped = Math.max(0.25, Math.min(4, Math.round(s * 100) / 100));
        root.engine.speed = clamped;
        if (VideoStore.opt("rememberSpeed"))
            VideoStore.set("speed", clamped);
        root._osd("speed", clamped.toFixed(2).replace(/\.?0+$/, "") + "×", -1);
    }

    function adjustSpeed(delta: real): void {
        if (!root.engine)
            return;
        root.setSpeed(root.engine.speed + delta);
    }

    function cycleSpeed(): void {
        if (!root.engine)
            return;
        const cur = root.engine.speed;
        let next = root.speedPresets[0];
        for (let i = 0; i < root.speedPresets.length; i++) {
            if (root.speedPresets[i] > cur + 0.01) {
                next = root.speedPresets[i];
                break;
            }
        }
        root.setSpeed(next);
    }

    function toggleSubtitles(): void {
        if (!root.engine)
            return;
        const next = !root.engine.subtitlesVisible;
        root.engine.subtitlesVisible = next;
        root._osd(next ? "subtitles" : "subtitles_off", next ? Translation.tr("Subtitles on") : Translation.tr("Subtitles off"), -1);
    }

    function toggleLoop(): void {
        if (!root.engine)
            return;
        const next = !root.engine.loopFile;
        root.engine.loopFile = next;
        root._osd(next ? "repeat_one_on" : "repeat", next ? Translation.tr("Repeat on") : Translation.tr("Repeat off"), -1);
    }

    function toggleFullscreen(): void {
        VideoStore.fullscreen = !VideoStore.fullscreen;
    }

    function toggleSheet(name: string): void {
        VideoStore.sheet = (VideoStore.sheet === name) ? "" : name;
    }

    function toggleFav(): void {
        if (!root.currentPath)
            return;
        const added = VideoStore.toggleFavorite(root.currentPath);
        root._osd(added ? "favorite" : "favorite_border", added ? Translation.tr("Added to favourites") : Translation.tr("Removed from favourites"), -1);
    }

    function pipAspectRatio(): real {
        if (root.engine && root.engine.videoWidth > 0 && root.engine.videoHeight > 0)
            return Math.max(0.25, Math.min(4.0, root.engine.videoWidth / root.engine.videoHeight));
        return 16 / 9;
    }

    function scalePip(factor: real): void {
        if (!VideoStore.pip || !isFinite(factor) || factor <= 0)
            return;
        root._pendingPipScale = Math.max(0.2, Math.min(5.0, root._pendingPipScale * factor));
        root._hasPendingPipScale = true;
        if (!pipFitProc.running && !pipProc.running)
            root._flushPipFit();
    }

    function _flushPipFit(): void {
        const pid = Quickshell.processId || 0;
        if (!VideoStore.pip || pid <= 0 || !root._hasPendingPipScale)
            return;
        const sc = root._pendingPipScale;
        root._pendingPipScale = 1.0;
        root._hasPendingPipScale = false;
        pipFitProc.command = [
            Directories.scriptPath + "/video/window_mode.sh",
            "pipfit",
            String(pid),
            root.pipAspectRatio().toFixed(4),
            sc.toFixed(4)
        ];
        pipFitProc.running = true;
    }

    function schedulePipFitCheck(): void {
        if (!VideoStore.pip || pipProc.running || pipFitProc.running)
            return;
        pipFitTimer.restart();
    }

    function togglePip(): void {
        const next = !VideoStore.pip;
        VideoStore.pip = next;
        const pid = Quickshell.processId || 0;
        if (next && pid > 0) {
            const aspect = root.pipAspectRatio();
            const savedW = Number(VideoStore.opt("pipWidth") || 0);
            const isRemembered = savedW >= 240;
            const w = isRemembered ? Math.round(savedW) : 440;
            const h = Math.max(100, Math.round(w / aspect));
            pipProc.mode = "pip";
            pipProc.command = [
                Directories.scriptPath + "/video/window_mode.sh",
                "pip",
                String(pid),
                String(w),
                String(h),
                isRemembered ? "1" : "0"
            ];
            pipProc.running = true;
        } else if (!next && root._savedPipGeometry) {
            pipFitTimer.stop();
            root._hasPendingPipScale = false;
            root._pendingPipScale = 1.0;
            pipProc.mode = "normal";
            pipProc.command = [Directories.scriptPath + "/video/window_mode.sh", "normal", root._savedPipGeometry];
            pipProc.running = true;
        }
    }

    function loadSubtitleFile(path: string): void {
        if (!root.engine || !path)
            return;
        root.engine.loadSubtitle(path);
        root.engine.subtitlesVisible = true;
        root._osd("subtitles", Translation.tr("Subtitle loaded"), -1);
    }

    function loadAudioFile(path: string): void {
        if (!root.engine || !path)
            return;
        root.engine.loadAudio(path);
        root._osd("audiotrack", Translation.tr("Audio track loaded"), -1);
    }

    function _handleEof(): void {
        root._saveCurrentProgress();
        if (root.engine && root.engine.loopFile)
            return;
        const atEnd = String(VideoStore.opt("atEnd") || "next");
        if (atEnd === "close") {
            VideoStore.closePlayer();
            return;
        }
        if (atEnd === "stop") {
            root.cancelUpNext();
            return;
        }
        // atEnd === "next": 5 s up-next countdown when another item is available, else stop.
        if (VideoQueue.canNext) {
            const nextIdx = VideoQueue.index + 1;
            const nextItem = (nextIdx >= 0 && nextIdx < VideoQueue.items.length)
                ? VideoQueue.items[nextIdx]
                : (VideoStore.opt("loopQueue") && VideoQueue.items.length > 0 ? VideoQueue.items[0] : null);
            if (nextItem) {
                root.upNextItem = nextItem;
                root.upNextSeconds = 5;
                root.showUpNext = true;
                upNextTimer.restart();
            }
        }
    }

    function handleAction(action: string): bool {
        if (!action)
            return false;
        if (action === "playPause") { root.togglePlay(); return true; }
        if (action === "fullscreen") { root.toggleFullscreen(); return true; }
        if (action === "back") {
            if (root.menuOpen) { root.closeMenuRequested(); return true; }
            if (VideoStore.sheet) { VideoStore.sheet = ""; return true; }
            if (VideoStore.fullscreen) { VideoStore.fullscreen = false; return true; }
            if (VideoStore.pip) { root.togglePip(); return true; }
            root._saveCurrentProgress();
            VideoStore.closePlayer();
            return true;
        }
        if (action === "seekShortBack") { root.seekBy(-Number(VideoStore.opt("seekShort") || 5)); return true; }
        if (action === "seekShortForward") { root.seekBy(Number(VideoStore.opt("seekShort") || 5)); return true; }
        if (action === "seekLongBack") { root.seekBy(-Number(VideoStore.opt("seekLong") || 30)); return true; }
        if (action === "seekLongForward") { root.seekBy(Number(VideoStore.opt("seekLong") || 30)); return true; }
        if (action === "seekButtonBack") { root.seekBy(-Number(VideoStore.opt("seekButton") || 10)); return true; }
        if (action === "seekButtonForward") { root.seekBy(Number(VideoStore.opt("seekButton") || 10)); return true; }
        if (action === "frameBack") { if (root.engine && root.caps.frameStep) root.engine.frameBackStep(); return true; }
        if (action === "frameForward") { if (root.engine && root.caps.frameStep) root.engine.frameStep(); return true; }
        if (action === "speedDown") { root.adjustSpeed(-0.1); return true; }
        if (action === "speedUp") { root.adjustSpeed(0.1); return true; }
        if (action === "resetSpeed") { root.setSpeed(1); return true; }
        if (action === "volumeUp") { root.adjustVolume(5); return true; }
        if (action === "volumeDown") { root.adjustVolume(-5); return true; }
        if (action === "mute") { root.toggleMute(); return true; }
        if (action === "toggleSubtitles") { root.toggleSubtitles(); return true; }
        if (action === "subtitlesSheet") { root.toggleSheet("subtitles"); return true; }
        if (action === "audioSheet") { root.toggleSheet("audio"); return true; }
        if (action === "queueSheet") { root.toggleSheet("queue"); return true; }
        if (action === "info") { root.toggleSheet("info"); return true; }
        if (action === "shortcuts") { root.toggleSheet("shortcuts"); return true; }
        if (action === "next") { root.playNext(); return true; }
        if (action === "previous") { root.playPrevious(); return true; }
        if (action === "loop") { root.toggleLoop(); return true; }
        if (action === "pip") { root.togglePip(); return true; }
        if (action === "close") { root._saveCurrentProgress(); VideoStore.closePlayer(); return true; }
        if (action.indexOf("seekPercent:") === 0) {
            const pct = Number(action.slice("seekPercent:".length));
            const dur = root.engine ? Number(root.engine.duration || 0) : 0;
            if (isFinite(pct) && dur > 0)
                root.seekTo((pct / 100) * dur);
            return true;
        }
        return false;
    }

    onChromeVisibleChanged: root._syncPositionInterval()
    onDockShownChanged: root.syncSubtitlePosition(false)
    onDockCoveredPxChanged: root.syncSubtitlePosition(false)
    onPipActiveChanged: {
        root._syncPositionInterval();
        root.syncSubtitlePosition(false);
    }
    onEngineChanged: {
        if (root.engine) {
            root.applyGlobalSettings(true);
            if (root.currentPath && !root._loadedPath)
                root.loadCurrent(true);
        }
    }

    Component.onCompleted: {
        if (root.engine) {
            root.applyGlobalSettings(true);
            if (root.currentPath && !root._loadedPath)
                root.loadCurrent(true);
        }
    }

    onIsLoadingChanged: {
        if (root.isLoading)
            loadingDelayTimer.restart();
        else {
            loadingDelayTimer.stop();
            root.loadingDelayed = false;
        }
    }

    onIsPausedChanged: {
        if (root.isPaused && root._loadedPath)
            root._saveCurrentProgress();
    }

    Component.onDestruction: {
        root._saveCurrentProgress();
        if (root.engine)
            root.engine.positionInterval = 0;
    }

    Connections {
        target: VideoStore
        ignoreUnknownSignals: true
        function onOpenSerialChanged() {
            root.loadCurrent(true);
        }
        function onCurrentChanged() {
            if (VideoStore.current && VideoStore.current.path !== root._loadedPath)
                root.loadCurrent(true);
        }
        function onSettingsRevChanged() {
            root.applyGlobalSettings(false);
        }
    }

    Connections {
        target: root.player
        ignoreUnknownSignals: true
        function onEngineReady() {
            root.applyGlobalSettings(true);
            root.loadCurrent(true);
        }
        function onHeightChanged() {
            root.syncSubtitlePosition(false);
        }
        function onWidthChanged() {
            root.syncSubtitlePosition(false);
        }
    }

    Connections {
        target: root.engine
        ignoreUnknownSignals: true
        function onLoaded() {
            if (root.engine && root.engine.duration > 0 && root._loadedPath)
                VideoQueue.updateDuration(root._loadedPath, root.engine.duration);
            root._restoreFilePrefs(root._loadedPath);
            root.syncSubtitlePosition(false);
        }
        function onVideoWidthChanged() { root.syncSubtitlePosition(false); }
        function onVideoHeightChanged() { root.syncSubtitlePosition(false); }
        function onFillModeChanged() { root.syncSubtitlePosition(false); }
        function onZoomChanged() { root.syncSubtitlePosition(false); }
        function onEnded() {
            root._handleEof();
        }
        function onDurationChanged() {
            if (root.engine && root.engine.duration > 0 && root._loadedPath)
                VideoQueue.updateDuration(root._loadedPath, root.engine.duration);
        }
    }

    // Save progress every 10 s ONLY while actively playing.
    Timer {
        id: progressSaveTimer
        interval: 10000
        repeat: true
        running: root.isPlaying && root._loadedPath.length > 0
        onTriggered: root._saveCurrentProgress()
    }

    Timer {
        id: loadingDelayTimer
        interval: 300
        repeat: false
        onTriggered: {
            if (root.isLoading)
                root.loadingDelayed = true;
        }
    }

    Timer {
        id: seekAccumTimer
        interval: 900
        repeat: false
        onTriggered: {
            root._pendingSeekTarget = -1;
            root._pendingSeekDelta = 0;
        }
    }

    Timer {
        id: resumeAskTimer
        interval: 8000
        repeat: false
        onTriggered: root.showResumeAsk = false
    }

    Timer {
        id: upNextTimer
        interval: 1000
        repeat: true
        onTriggered: {
            if (root.upNextSeconds <= 1) {
                stop();
                root.playNext();
            } else {
                root.upNextSeconds = root.upNextSeconds - 1;
            }
        }
    }

    Connections {
        target: root.window
        ignoreUnknownSignals: true
        function onWidthChanged() { root.schedulePipFitCheck(); }
        function onHeightChanged() { root.schedulePipFitCheck(); }
    }

    Timer {
        id: pipFitTimer
        interval: 220
        repeat: false
        onTriggered: {
            if (!VideoStore.pip || !root.window || pipProc.running || pipFitProc.running)
                return;
            const w = Number(root.window.width || 0);
            const h = Number(root.window.height || 0);
            if (w <= 0 || h <= 0)
                return;
            const ratio = root.pipAspectRatio();
            const actual = w / h;
            if (Math.abs(actual - ratio) / ratio > 0.01) {
                // Only the top or bottom edge moved: the width follows the height.
                const byHeight = Math.abs(w - root._pipFitted.width) <= 2;
                root.scalePip(byHeight ? h * ratio / w : 1.0);
            } else if (w >= 240) {
                root._pipFitted = Qt.size(w, h);
                VideoStore.set("pipWidth", Math.round(w));
            }
        }
    }

    Process {
        id: pipProc
        property string mode: ""
        stdout: StdioCollector {
            onStreamFinished: {
                if (pipProc.mode === "pip") {
                    const raw = String(this.text || "").trim();
                    if (raw && raw !== "{}")
                        root._savedPipGeometry = raw;
                } else if (pipProc.mode === "normal") {
                    root._savedPipGeometry = "";
                }
            }
        }
        onExited: {
            if (root._hasPendingPipScale && VideoStore.pip && !pipFitProc.running)
                root._flushPipFit();
            else
                root.schedulePipFitCheck();
        }
    }

    Process {
        id: pipFitProc
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = String(this.text || "").trim();
                if (!raw || raw === "{}")
                    return;
                try {
                    const parsed = JSON.parse(raw);
                    if (parsed && Number(parsed.w) >= 240) {
                        root._pipFitted = Qt.size(Number(parsed.w), Number(parsed.h));
                        VideoStore.set("pipWidth", Math.round(Number(parsed.w)));
                    }
                } catch (e) {}
            }
        }
        onExited: {
            if (root._hasPendingPipScale && VideoStore.pip)
                root._flushPipFit();
        }
    }

    // Load MPRIS + IdleGuard lazily by URL only once the plugin is ready and active.
    Loader {
        id: mprisLoader
        active: Boolean(root.engine) && VideoEngineSetup.state === "ready" && root.engine.backendName === "libmpv"
        source: Qt.resolvedUrl("../VideoMpris.qml")
        onLoaded: {
            if (item && "engine" in item)
                item.engine = root.engine;
        }
        Connections {
            target: root
            function onEngineChanged() {
                if (mprisLoader.item && "engine" in mprisLoader.item)
                    mprisLoader.item.engine = root.engine;
            }
        }
    }
}
