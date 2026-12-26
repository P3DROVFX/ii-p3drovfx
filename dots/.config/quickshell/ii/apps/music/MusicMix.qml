pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services
import qs.music
import "MusicMixLogic.js" as MixLogic

// Central coordinator for Spotify-style Pro DJ Mix Mode:
// - Dual-Deck DSP + Club FX + Analysis Python daemon (mix_daemon.py)
// - Playlist mix persistence + Export/Import JSON + Offline 320kbps MP3 DJ Set Export
// - Smart Reorder & 1-Click Auto-Remix Set Generator with Undo & Restore Original
// - Live DJ Performance Deck controls (3-Band EQ Isolator, Color Filter, FX Pads, Tempo, Mix Now)
// - Per-track Lyrics Sync Offset store (fixes desynced online/local lyrics permanently)
Singleton {
    id: root

    // ── Live Playback & Transition Telemetry ─────────────────────────────────
    property bool active: false
    property string activePlaylistId: ""
    property bool inTransition: false
    property real transitionProgress: 0.0
    property string activeTransitionPreset: ""
    property string activeFromId: ""
    property string activeToId: ""
    property real playbackRate: 1.0
    property real nextMixStartMs: -1
    property real nextMixDurationMs: 0
    property bool nextMixBypass: false
    property real vuA: 0.0
    property real vuB: 0.0
    property real vuL: 0.0
    property real vuR: 0.0

    // ── Live DJ Deck Performance Controls ────────────────────────────────────
    property bool djDeckOpen: false
    property real liveEqLow: 1.0
    property real liveEqMid: 1.0
    property real liveEqHigh: 1.0
    property real liveFilter: 0.0                // -1.0 (LPF) .. 0 .. +1.0 (HPF)
    property string liveFxPad: "none"
    property real liveTempoScale: 1.0            // 0.92 .. 1.08

    // ── Daemon Lifecycle & Optional Dependencies ─────────────────────────────
    property bool daemonReady: false
    property bool available: true
    property var missingDependencies: []
    property string dependencyMessage: ""
    property string dependencyInstallHint: ""
    property bool rubberbandAvailable: false
    property bool closing: false
    property int _nextId: 1
    property var _pending: ({})

    // ── Reactive Caches ──────────────────────────────────────────────────────
    property int analysisVersion: 0
    property var analysisMap: ({})

    property int stateVersion: 0
    property var playlistStates: ({})
    property var _loadedPlaylists: ({})

    property int progressVersion: 0
    property var analysisProgress: ({})

    // ── Per-Track Lyrics Sync Offset (-8.0s .. +8.0s) ────────────────────────
    property int lyricsOffsetVersion: 0
    property var lyricsOffsets: ({})
    property bool _lyricsOffsetsLoaded: false

    readonly property FileView _lyricsOffsetsFile: FileView {
        path: {
            const xdg = Quickshell.env("XDG_DATA_HOME");
            const base = xdg && xdg.length > 0 ? xdg : (Quickshell.env("HOME") + "/.local/share");
            return base + "/ii-p3drovfx/music-mix/lyrics_offsets.json";
        }
        printErrors: false
        onLoaded: {
            try {
                const parsed = JSON.parse(text());
                if (parsed && typeof parsed === "object") {
                    root.lyricsOffsets = Object.assign({}, parsed, root.lyricsOffsets);
                    root.lyricsOffsetVersion++;
                }
            } catch (_) {}
        }
    }

    // ── Audio Set Export Progress ────────────────────────────────────────────
    property bool exportActive: false
    property real exportPercent: 0.0
    property string exportStage: ""

    // ── Copy / Paste Transition Clipboard ────────────────────────────────────
    property var clipboardTransition: null
    readonly property bool hasClipboard: clipboardTransition !== null

    // ── Smart Reorder Preview & Undo Snapshots ───────────────────────────────
    property var _undoSnapshots: ({})
    property bool reorderPreviewOpen: false
    property var reorderPreviewRequest: null

    // ── Transition Editor Modal State ────────────────────────────────────────
    property bool editorOpen: false
    property var editorRequest: null
    property bool previewPlaying: false
    property string previewPhase: "preroll"
    property real previewLoopProgress: 0.0
    property real previewTransProgress: 0.0
    property real previewTimelineT: 0.0
    property real previewPhaseProgress: 0.0
    property real previewPrerollSec: 0.0
    property real previewTransSec: 0.0
    property real previewPostrollSec: 0.0
    property real previewPosASec: 0.0
    property real previewPosBSec: 0.0

    // ── Signals to MusicPlayer, Lyrics & Editor ──────────────────────────────
    signal statusUpdated(real positionMs, real durationMs, int index, bool inTransition, real transitionProgress)
    signal trackChanged(int index, string videoId, real positionMs, real durationMs)
    signal playbackEnded()
    signal playbackError(string detail)
    signal previewStatusUpdated(var msg)
    signal playlistStateChanged(string playlistId)
    signal lyricsOffsetChanged(string videoId, real offsetSec)

    // ── Daemon Process (lazy-started on first request) ───────────────────────
    readonly property Process daemon: Process {
        id: daemonProc
        command: {
            const cmd = ["python3", Directories.scriptPath + "/ytmusic/mix_daemon.py"];
            if (Quickshell.env("II_MUSIC_MIX_SILENT") === "1" || MusicStore.backend.fake.length > 0)
                cmd.push("--silent");
            return cmd;
        }
        stdinEnabled: true
        stdout: SplitParser { onRead: line => root._receive(line) }
        onStarted: {
            root.daemonReady = true;
            for (const id of Object.keys(root._pending)) root._send(id);
        }
        onExited: {
            root.daemonReady = false;
            if (root.closing) return;
            for (const id of Object.keys(root._pending)) {
                root._finish(id, { ok: false, error: "mix_daemon_exited" });
            }
            if (root.active) {
                root.active = false;
                root.inTransition = false;
                root.playbackError("mix_daemon_exited");
            }
        }
    }

    function request(payload, cb): void {
        if (root.closing) {
            if (cb) cb({ ok: false, error: "closing" });
            return;
        }
        const id = root._nextId++;
        const req = Object.assign({}, payload, { id: id });
        root._pending[id] = { cb: cb || null, line: JSON.stringify(req) + "\n" };
        if (root.daemonReady) root._send(id);
        else if (!daemonProc.running) daemonProc.running = true;
    }

    function _send(id): void {
        const entry = root._pending[id];
        if (!entry || !entry.line) return;
        daemonProc.write(entry.line);
        entry.line = "";
    }

    function _finish(id, res): void {
        const entry = root._pending[id];
        if (!entry) return;
        delete root._pending[id];
        if (entry.cb) entry.cb(res);
    }

    function _receive(line: string): void {
        let msg;
        try { msg = JSON.parse(line); } catch (_) { return; }
        if (!msg || typeof msg !== "object") return;

        if (msg.event) {
            root._handleEvent(msg);
            return;
        }
        if (typeof msg.id === "number" || typeof msg.id === "string") {
            if (msg.error) root._finish(msg.id, { ok: false, error: String(msg.error) });
            else root._finish(msg.id, { ok: true, data: msg.result });
        }
    }

    function _applyDependencies(deps, availFlag): void {
        const isAvail = (availFlag !== undefined)
            ? Boolean(availFlag)
            : (deps && typeof deps === "object" && deps.available !== undefined ? Boolean(deps.available) : true);
        root.available = isAvail;
        if (deps && typeof deps === "object") {
            root.missingDependencies = Array.isArray(deps.missingRequired) ? deps.missingRequired.slice() : [];
            root.dependencyMessage = String(deps.message || "");
            root.dependencyInstallHint = String(deps.installHint || "");
        } else if (!isAvail) {
            root.dependencyMessage = Translation.tr("Mixer deshabilitado: faltan dependencias opcionales (numpy, scipy, ffmpeg).");
        }
    }

    function notifyUnavailable(): void {
        const msg = root.dependencyMessage.length > 0
            ? root.dependencyMessage
            : Translation.tr("Mixer deshabilitado: faltan dependencias opcionales (numpy, scipy, ffmpeg).");
        MusicStore.toast(msg, "warning", "info", "", null);
    }

    function _handleEvent(msg): void {
        const ev = String(msg.event || "");
        if (ev === "ready") {
            if (msg.dependencies || msg.available !== undefined)
                root._applyDependencies(msg.dependencies, msg.available);
            root.request({ op: "ping" }, res => {
                if (res.ok && res.data) {
                    root.rubberbandAvailable = !!res.data.rubberband;
                    if (res.data.dependencies || res.data.available !== undefined)
                        root._applyDependencies(res.data.dependencies, res.data.available);
                }
            });
            root.ensureLyricsOffsetsLoaded();
        } else if (ev === "analysisReady") {
            const vid = String(msg.videoId || "");
            if (vid && msg.summary) {
                const next = Object.assign({}, root.analysisMap);
                next[vid] = msg.summary;
                root.analysisMap = next;
                root.analysisVersion++;
            }
        } else if (ev === "analysisProgress") {
            const pid = String(msg.playlistId || "");
            if (pid) {
                const next = Object.assign({}, root.analysisProgress);
                next[pid] = {
                    done: Number(msg.done || 0),
                    total: Number(msg.total || 0),
                    active: !!msg.active
                };
                root.analysisProgress = next;
                root.progressVersion++;
            }
        } else if (ev === "status") {
            const posMs = Number(msg.position || 0) * 1000;
            const durMs = Number(msg.duration || 0) * 1000;
            const idx = typeof msg.index === "number" ? msg.index : -1;
            root.inTransition = !!msg.inTransition;
            root.transitionProgress = Number(msg.transitionProgress || 0);
            if (typeof msg.playbackRate === "number" && msg.playbackRate > 0)
                root.playbackRate = msg.playbackRate;
            root.nextMixStartMs = (typeof msg.nextMixStartSec === "number" && msg.nextMixStartSec >= 0)
                ? msg.nextMixStartSec * 1000 : -1;
            root.nextMixDurationMs = (typeof msg.nextMixDurationSec === "number" && msg.nextMixDurationSec > 0)
                ? msg.nextMixDurationSec * 1000 : 0;
            root.nextMixBypass = Boolean(msg.nextMixBypass);
            root.vuA = Number(msg.vuA || 0);
            root.vuB = Number(msg.vuB || 0);
            root.vuL = Number(msg.vuL || 0);
            root.vuR = Number(msg.vuR || 0);
            root.statusUpdated(posMs, durMs, idx, root.inTransition, root.transitionProgress);
        } else if (ev === "transitionState") {
            root.inTransition = !!msg.active;
            root.transitionProgress = Number(msg.progress || 0);
            root.activeTransitionPreset = msg.active ? String(msg.presetName || "auto") : "";
            root.activeFromId = msg.active ? String(msg.fromVideoId || "") : "";
            root.activeToId = msg.active ? String(msg.toVideoId || "") : "";
        } else if (ev === "trackChanged") {
            const idx = typeof msg.index === "number" ? msg.index : -1;
            const vid = String(msg.videoId || "");
            const posMs = Number(msg.position || 0) * 1000;
            const durMs = Number(msg.duration || 0) * 1000;
            root.nextMixStartMs = -1;
            root.nextMixDurationMs = 0;
            root.nextMixBypass = false;
            root.trackChanged(idx, vid, posMs, durMs);
        } else if (ev === "ended") {
            root.inTransition = false;
            root.nextMixStartMs = -1;
            root.nextMixDurationMs = 0;
            root.nextMixBypass = false;
            root.vuA = root.vuB = root.vuL = root.vuR = 0;
            root.playbackEnded();
            root.active = false;
        } else if (ev === "error") {
            root.playbackError(String(msg.detail || msg.error || "mix_error"));
        } else if (ev === "previewStatus") {
            root.previewPhase = String(msg.phase || "preroll");
            root.previewLoopProgress = Number(msg.loopProgress || 0);
            root.previewTransProgress = Number(msg.transitionProgress || 0);
            root.previewTimelineT = (typeof msg.timelineT === "number" && isFinite(msg.timelineT))
                ? msg.timelineT : root.previewTransProgress;
            root.previewPhaseProgress = Number(msg.phaseProgress || 0);
            root.previewPrerollSec = Number(msg.prerollSec || 0);
            root.previewTransSec = Number(msg.transitionSec || 0);
            root.previewPostrollSec = Number(msg.postrollSec || 0);
            root.previewPosASec = Number(msg.posASec || 0);
            root.previewPosBSec = Number(msg.posBSec || 0);
            root.previewStatusUpdated(msg);
        } else if (ev === "exportProgress") {
            root.exportPercent = Number(msg.percent || 0);
            root.exportStage = String(msg.stage || "");
            if (root.exportStage === "done") root.exportActive = false;
        }
    }

    // ── Per-Track Lyrics Sync Offset ─────────────────────────────────────────

    function ensureLyricsOffsetsLoaded(): void {
        if (root._lyricsOffsetsLoaded) return;
        root._lyricsOffsetsLoaded = true;
        root.request({ op: "getLyricsOffsets" }, res => {
            if (!res.ok || !res.data?.offsets) return;
            root.lyricsOffsets = Object.assign({}, root.lyricsOffsets, res.data.offsets);
            root.lyricsOffsetVersion++;
        });
    }

    function lyricsOffsetOf(videoId: string): real {
        void root.lyricsOffsetVersion;
        if (!videoId) return 0.0;
        const val = root.lyricsOffsets[videoId];
        return typeof val === "number" && isFinite(val) ? val : 0.0;
    }

    function setLyricsOffset(videoId: string, sec: real): void {
        if (!videoId) return;
        const clamped = Math.round(Math.max(-8.0, Math.min(8.0, Number(sec) || 0)) * 100) / 100;
        const next = Object.assign({}, root.lyricsOffsets);
        if (Math.abs(clamped) < 0.005) delete next[videoId];
        else next[videoId] = clamped;
        root.lyricsOffsets = next;
        root.lyricsOffsetVersion++;
        root.lyricsOffsetChanged(videoId, Math.abs(clamped) < 0.005 ? 0.0 : clamped);
        root.request({ op: "setLyricsOffset", videoId: videoId, offsetSec: clamped }, null);
    }

    function nudgeLyricsOffset(videoId: string, deltaSec: real): void {
        if (!videoId) return;
        root.setLyricsOffset(videoId, root.lyricsOffsetOf(videoId) + deltaSec);
    }

    // ── Live DJ Deck Performance API ─────────────────────────────────────────

    function setLiveControl(patch): void {
        if (!patch || typeof patch !== "object") return;
        if (patch.resetAll) {
            root.liveEqLow = 1.0;
            root.liveEqMid = 1.0;
            root.liveEqHigh = 1.0;
            root.liveFilter = 0.0;
            root.liveFxPad = "none";
            root.liveTempoScale = 1.0;
        } else {
            if (patch.eqLow !== undefined) root.liveEqLow = Math.max(0, Math.min(1.45, Number(patch.eqLow)));
            if (patch.eqMid !== undefined) root.liveEqMid = Math.max(0, Math.min(1.45, Number(patch.eqMid)));
            if (patch.eqHigh !== undefined) root.liveEqHigh = Math.max(0, Math.min(1.45, Number(patch.eqHigh)));
            if (patch.filter !== undefined) root.liveFilter = Math.max(-1, Math.min(1, Number(patch.filter)));
            if (patch.fxPad !== undefined) root.liveFxPad = String(patch.fxPad || "none");
            if (patch.tempoScale !== undefined) root.liveTempoScale = Math.max(0.92, Math.min(1.08, Number(patch.tempoScale)));
        }
        if (root.daemonReady) {
            root.request(Object.assign({ op: "setLiveControl" }, patch), null);
        }
    }

    function resetLiveControls(): void {
        root.setLiveControl({ resetAll: true });
    }

    function triggerMixNow(presetOverride: string): void {
        if (!root.active) {
            MusicStore.toast(Translation.tr("Activá el modo Mix y reproducí una playlist primero"), "graphic_eq", "info", "", null);
            return;
        }
        root.request({ op: "triggerMixNow", presetName: presetOverride || null }, res => {
            if (res.ok && res.data?.ok) {
                MusicStore.toast(
                    Translation.tr("Mezcla en vivo sincronizada al próximo compás (%1s)").arg(res.data.inSeconds ?? 0),
                    "graphic_eq",
                    "success",
                    "",
                    null
                );
            } else {
                MusicStore.toast(Translation.tr("No hay siguiente canción lista para mezclar ahora"), "info", "info", "", null);
            }
        });
    }

    // ── Playlist Mix State & Persistence ─────────────────────────────────────

    function _defaultState(playlistId: string): var {
        return {
            version: 1,
            playlistId: playlistId,
            mixEnabled: false,
            customOrder: [],
            originalOrder: [],
            transitions: []
        };
    }

    function stateOf(playlistId: string): var {
        void root.stateVersion;
        if (!playlistId) return root._defaultState("");
        return root.playlistStates[playlistId] || root._defaultState(playlistId);
    }

    function isMixEnabled(playlistId: string): bool {
        return Boolean(root.stateOf(playlistId).mixEnabled);
    }

    function analysisOf(videoId: string): var {
        void root.analysisVersion;
        if (!videoId) return null;
        return root.analysisMap[videoId] || null;
    }

    function progressOf(playlistId: string): var {
        void root.progressVersion;
        if (!playlistId) return null;
        return root.analysisProgress[playlistId] || null;
    }

    function hasCustomOrder(playlistId: string): bool {
        const st = root.stateOf(playlistId);
        return Array.isArray(st.customOrder) && st.customOrder.length > 0;
    }

    function ensurePlaylistLoaded(playlistId: string, tracks): void {
        if (!playlistId) return;
        if (root._loadedPlaylists[playlistId]) {
            if (root.isMixEnabled(playlistId) && Array.isArray(tracks) && tracks.length > 0)
                root.analyzePlaylist(playlistId, tracks);
            return;
        }
        root._loadedPlaylists[playlistId] = true;
        root.request({ op: "loadPlaylistMix", playlistId: playlistId }, res => {
            if (!res.ok || !res.data) return;
            const next = Object.assign({}, root.playlistStates);
            next[playlistId] = res.data;
            root.playlistStates = next;
            root.stateVersion++;
            root.playlistStateChanged(playlistId);
            if (res.data.mixEnabled && Array.isArray(tracks) && tracks.length > 0)
                root.analyzePlaylist(playlistId, tracks);
        });
    }

    function _commitState(playlistId: string, nextState, cb): void {
        if (!playlistId) return;
        const map = Object.assign({}, root.playlistStates);
        map[playlistId] = nextState;
        root.playlistStates = map;
        root.stateVersion++;
        root.playlistStateChanged(playlistId);
        root.request({ op: "savePlaylistMix", playlistId: playlistId, state: nextState }, res => {
            if (cb) cb(res);
        });
    }

    function setMixEnabled(playlistId: string, enabled: bool, tracks): void {
        if (!playlistId) return;
        if (enabled && !root.available) {
            root.notifyUnavailable();
            return;
        }
        const cur = Object.assign({}, root.stateOf(playlistId));
        cur.mixEnabled = Boolean(enabled);
        if (enabled && (!cur.originalOrder || cur.originalOrder.length === 0) && Array.isArray(tracks)) {
            cur.originalOrder = tracks.map(t => String(t?.videoId || "")).filter(Boolean);
        }
        root._commitState(playlistId, cur, null);
        if (enabled && Array.isArray(tracks) && tracks.length > 0) {
            root.analyzePlaylist(playlistId, tracks);
        }
        if (!enabled && root.active && root.activePlaylistId === playlistId) {
            root.stopPlayback();
        }
    }

    function toggleMix(playlistId: string, tracks): bool {
        if (!root.isMixEnabled(playlistId) && !root.available) {
            root.notifyUnavailable();
            return false;
        }
        const next = !root.isMixEnabled(playlistId);
        root.setMixEnabled(playlistId, next, tracks);
        return next;
    }

    function analyzePlaylist(playlistId: string, tracks): void {
        if (!root.available || !playlistId || !Array.isArray(tracks) || tracks.length === 0) return;
        const payload = tracks.map(t => ({
            videoId: String(t?.videoId || ""),
            localPath: t?.localPath || t?.path || ""
        })).filter(t => t.videoId.length > 0);
        if (payload.length === 0) return;
        root.request({ op: "analyzePlaylist", playlistId: playlistId, tracks: payload }, res => {
            if (!res.ok || !res.data || !res.data.cached) return;
            const cached = res.data.cached;
            const keys = Object.keys(cached);
            if (keys.length === 0) return;
            const next = Object.assign({}, root.analysisMap);
            for (const k of keys) next[k] = cached[k];
            root.analysisMap = next;
            root.analysisVersion++;
        });
    }

    // ── Track Ordering, Smart Reorder & 1-Click Auto-Remix Set ───────────────

    function orderedTracks(playlistId: string, rawTracks): var {
        void root.stateVersion;
        const list = Array.isArray(rawTracks) ? rawTracks : [];
        if (!playlistId) return list;
        const st = root.stateOf(playlistId);
        if (!st.mixEnabled || !Array.isArray(st.customOrder) || st.customOrder.length === 0)
            return list;
        return MixLogic.applySavedOrder(list, st.customOrder);
    }

    function openReorderPreview(playlistId: string, rawTracks, anchorVideoId: string): bool {
        if (!playlistId || !Array.isArray(rawTracks) || rawTracks.length < 3) {
            MusicStore.toast(Translation.tr("Se necesitan al menos 3 canciones para Smart Reorder"), "auto_awesome", "info", "", null);
            return false;
        }
        const curTracks = root.orderedTracks(playlistId, rawTracks);
        const probe = MixLogic.smartReorder(curTracks, root.analysisMap, { multiStart: true });
        if (probe.analyzedCount < 3) {
            MusicStore.toast(Translation.tr("Analizando pistas… esperá unos segundos a que terminen los BPM"), "hourglass_top", "info", "", null);
            root.analyzePlaylist(playlistId, rawTracks);
            return false;
        }
        root.reorderPreviewRequest = {
            playlistId: playlistId,
            rawTracks: rawTracks.slice(),
            curTracks: curTracks.slice(),
            anchorVideoId: anchorVideoId || String(MusicPlayer.current?.videoId || "")
        };
        root.reorderPreviewOpen = true;
        return true;
    }

    function closeReorderPreview(): void {
        root.reorderPreviewOpen = false;
        root.reorderPreviewRequest = null;
    }

    function commitSmartReorder(playlistId: string, rawTracks, plan): void {
        if (!playlistId || !plan || !Array.isArray(plan.videoIds) || plan.videoIds.length < 2) return;
        const cur = Object.assign({}, root.stateOf(playlistId));
        const snaps = Object.assign({}, root._undoSnapshots);
        snaps[playlistId] = {
            prevCustomOrder: Array.isArray(cur.customOrder) ? cur.customOrder.slice() : [],
            prevTransitions: Array.isArray(cur.transitions) ? cur.transitions.slice() : []
        };
        root._undoSnapshots = snaps;

        if (!Array.isArray(cur.originalOrder) || cur.originalOrder.length === 0) {
            cur.originalOrder = (rawTracks || []).map(t => String(t?.videoId || "")).filter(Boolean);
        }
        cur.mixEnabled = true;
        cur.customOrder = plan.videoIds.slice();

        // Preserve consecutive custom/none transitions & recompute ONLY new/auto pairs via daemon!
        const existingTrs = Array.isArray(cur.transitions) ? cur.transitions : [];
        root.request({
            op: "recomputeAutoMix",
            playlistId: playlistId,
            videoIds: cur.customOrder,
            existingTransitions: existingTrs
        }, res => {
            const nextState = Object.assign({}, root.stateOf(playlistId), cur);
            if (res.ok && res.data && Array.isArray(res.data.transitions)) {
                nextState.transitions = res.data.transitions;
            }
            root._commitState(playlistId, nextState, null);
        });
        root._commitState(playlistId, cur, null);

        const st = plan.stats || {};
        const summary = Translation.tr("Smart Reorder guardado · -%1% costo · %2/%3 armónicos")
            .arg(st.costReductionPct ?? 0)
            .arg(st.harmonicPairs ?? 0)
            .arg(st.totalPairs ?? 0);
        MusicStore.toast(summary, "auto_awesome", "success", Translation.tr("Deshacer"), () => root.undoReorder(playlistId));
    }

    function smartReorder(playlistId: string, rawTracks): var {
        if (!playlistId || !Array.isArray(rawTracks) || rawTracks.length < 3) {
            MusicStore.toast(Translation.tr("Se necesitan al menos 3 canciones para Smart Reorder"), "auto_awesome", "info", "", null);
            return null;
        }
        const curTracks = root.orderedTracks(playlistId, rawTracks);
        const curState = root.stateOf(playlistId);
        const result = MixLogic.smartReorder(curTracks, root.analysisMap, {
            multiStart: true,
            existingTransitions: curState.transitions || []
        });
        if (result.analyzedCount < 3) {
            MusicStore.toast(Translation.tr("Analizando pistas… esperá unos segundos a que terminen los BPM"), "hourglass_top", "info", "", null);
            root.analyzePlaylist(playlistId, rawTracks);
            return null;
        }
        root.commitSmartReorder(playlistId, rawTracks, result);
        return result;
    }

    function autoRemix(playlistId: string, rawTracks, arcMode: string): var {
        if (!playlistId || !Array.isArray(rawTracks) || rawTracks.length < 2) {
            MusicStore.toast(Translation.tr("Se necesitan al menos 2 canciones para Auto-Remix"), "auto_awesome", "info", "", null);
            return null;
        }
        const cur = Object.assign({}, root.stateOf(playlistId));
        const existingTrs = Array.isArray(cur.transitions) ? cur.transitions : [];
        const plan = MixLogic.autoRemixPlan(rawTracks, root.analysisMap, arcMode || "club", existingTrs);
        if (plan.analyzedCount < 2) {
            MusicStore.toast(Translation.tr("Analizando canciones… en cuanto estén los BPM podés armar el Auto-Remix"), "hourglass_top", "info", "", null);
            root.analyzePlaylist(playlistId, rawTracks);
            return null;
        }

        const snaps = Object.assign({}, root._undoSnapshots);
        snaps[playlistId] = {
            prevCustomOrder: Array.isArray(cur.customOrder) ? cur.customOrder.slice() : [],
            prevTransitions: existingTrs.slice()
        };
        root._undoSnapshots = snaps;

        if (!Array.isArray(cur.originalOrder) || cur.originalOrder.length === 0) {
            cur.originalOrder = rawTracks.map(t => String(t?.videoId || "")).filter(Boolean);
        }
        cur.mixEnabled = true;
        cur.customOrder = plan.videoIds;
        cur.transitions = plan.transitions;
        root._commitState(playlistId, cur, null);

        // Also refine new/auto pairs via daemon's full v5 phrase & vocal-clash analyzer (still preserving custom!)
        root.request({
            op: "recomputeAutoMix",
            playlistId: playlistId,
            videoIds: plan.videoIds,
            existingTransitions: existingTrs
        }, res => {
            if (res.ok && res.data && Array.isArray(res.data.transitions)) {
                const updated = Object.assign({}, root.stateOf(playlistId), { transitions: res.data.transitions });
                root._commitState(playlistId, updated, null);
            }
        });

        const st = plan.stats;
        MusicStore.toast(
            Translation.tr("Auto-Remix creado · %1 transiciones (%2 Custom intactas)")
                .arg(plan.transitions.length)
                .arg(st.preservedCustomCount || 0),
            "electric_bolt",
            "success",
            Translation.tr("Deshacer"),
            () => root.undoReorder(playlistId)
        );
        return plan;
    }

    function undoReorder(playlistId: string): void {
        const snap = root._undoSnapshots[playlistId];
        if (!snap) return;
        const cur = Object.assign({}, root.stateOf(playlistId));
        cur.customOrder = snap.prevCustomOrder || [];
        if (Array.isArray(snap.prevTransitions)) cur.transitions = snap.prevTransitions;
        const snaps = Object.assign({}, root._undoSnapshots);
        delete snaps[playlistId];
        root._undoSnapshots = snaps;
        root._commitState(playlistId, cur, null);
        MusicStore.toast(Translation.tr("Estado anterior restaurado"), "undo", "info", "", null);
    }

    function restoreOriginalOrder(playlistId: string): void {
        if (!playlistId) return;
        const cur = Object.assign({}, root.stateOf(playlistId));
        if (!Array.isArray(cur.customOrder) || cur.customOrder.length === 0) return;
        const snaps = Object.assign({}, root._undoSnapshots);
        snaps[playlistId] = {
            prevCustomOrder: cur.customOrder.slice(),
            prevTransitions: Array.isArray(cur.transitions) ? cur.transitions.slice() : []
        };
        root._undoSnapshots = snaps;
        cur.customOrder = [];
        root._commitState(playlistId, cur, null);
        MusicStore.toast(
            Translation.tr("Orden original de YouTube Music restaurado"),
            "restore",
            "info",
            Translation.tr("Deshacer"),
            () => root.undoReorder(playlistId)
        );
    }

    // ── Transitions CRUD & Copy / Paste ──────────────────────────────────────

    function transitionFor(playlistId: string, fromId: string, toId: string): var {
        const st = root.stateOf(playlistId);
        return MixLogic.findTransition(st, fromId, toId);
    }

    function transitionLabelFor(playlistId: string, fromId: string, toId: string): string {
        return MixLogic.transitionLabel(root.transitionFor(playlistId, fromId, toId));
    }

    function saveTransition(playlistId: string, tr): void {
        const fid = tr ? String(tr.from_track_id || tr.fromVideoId || "") : "";
        const tid = tr ? String(tr.to_track_id || tr.toVideoId || "") : "";
        if (!playlistId || !fid || !tid) return;
        const cur = Object.assign({}, root.stateOf(playlistId));
        cur.transitions = MixLogic.upsertTransition(cur.transitions, tr);
        root._commitState(playlistId, cur, null);
    }

    function setNoTransition(playlistId: string, fromId: string, toId: string): void {
        if (!playlistId || !fromId || !toId) return;
        const a = root.analysisOf(fromId);
        const durA = Number(a?.duration || 180);
        const endSec = Math.max(0, Number(a?.lastActiveSec || (durA - 0.5)));
        const macro = MixLogic.buildMacroPatch("no_transition");
        const tr = Object.assign({}, macro, {
            schema_version: 2,
            from_track_id: fromId,
            to_track_id: toId,
            fromVideoId: fromId,
            toVideoId: toId,
            mode: "none",
            preset_name: "no_transition",
            presetName: "no_transition",
            bars: 0,
            out_start_sec: Math.round(endSec * 1000) / 1000,
            in_start_sec: 0.0,
            outCueSec: Math.round(endSec * 1000) / 1000,
            inCueSec: 0.0,
            beatmatch_mode: "off",
            beatmatch: false,
            speed_override_a: 1.0,
            speed_override_b: 1.0
        });
        root.saveTransition(playlistId, tr);
        MusicStore.toast(Translation.tr("Marcado sin transición (corte limpio)"), "content_cut", "info", "", null);
    }

    function setNoMix(playlistId: string, fromId: string, toId: string): void {
        if (!playlistId || !fromId || !toId) return;
        const a = root.analysisOf(fromId);
        const durA = Number(a?.duration || 180);
        const macro = MixLogic.buildMacroPatch("no_mix");
        const tr = Object.assign({}, macro, {
            schema_version: 2,
            from_track_id: fromId,
            to_track_id: toId,
            fromVideoId: fromId,
            toVideoId: toId,
            mode: "bypass",
            bypass: true,
            preset_name: "no_mix",
            presetName: "no_mix",
            bars: 0,
            out_start_sec: Math.round(Math.max(0, durA) * 1000) / 1000,
            in_start_sec: 0.0,
            outCueSec: Math.round(Math.max(0, durA) * 1000) / 1000,
            inCueSec: 0.0,
            beatmatch_mode: "off",
            beatmatch: false,
            soft_entry_beats: 0.0,
            speed_override_a: 1.0,
            speed_override_b: 1.0
        });
        root.saveTransition(playlistId, tr);
        MusicStore.toast(Translation.tr("Sin mix activado para este par (pista completa)"), "link_off", "info", "", null);
    }

    function toggleNoMix(playlistId: string, fromId: string, toId: string): bool {
        if (!playlistId || !fromId || !toId) return false;
        const existing = root.transitionFor(playlistId, fromId, toId);
        if (MixLogic.isNoMix(existing)) {
            root.resetTransition(playlistId, fromId, toId);
            return false;
        }
        root.setNoMix(playlistId, fromId, toId);
        return true;
    }

    function resetTransition(playlistId: string, fromId: string, toId: string): void {
        if (!playlistId || !fromId || !toId) return;
        const cur = Object.assign({}, root.stateOf(playlistId));
        cur.transitions = (cur.transitions || []).filter(t => {
            const fid = String(t?.from_track_id || t?.fromVideoId || "");
            const tid = String(t?.to_track_id || t?.toVideoId || "");
            return !(fid === fromId && tid === toId);
        });
        root._commitState(playlistId, cur, null);
        MusicStore.toast(Translation.tr("Transición restablecida a Auto"), "auto_fix_high", "info", "", null);
    }

    function copyTransition(playlistId: string, fromId: string, toId: string): void {
        const existing = root.transitionFor(playlistId, fromId, toId);
        const a = root.analysisOf(fromId);
        const b = root.analysisOf(toId);
        const src = existing || MixLogic.defaultTransitionObj(fromId, toId, a, b);
        const cloned = MixLogic.deepClone(src);
        delete cloned.from_track_id;
        delete cloned.to_track_id;
        delete cloned.fromVideoId;
        delete cloned.toVideoId;
        delete cloned.out_start_sec;
        delete cloned.in_start_sec;
        delete cloned.outCueSec;
        delete cloned.inCueSec;
        root.clipboardTransition = cloned;
        MusicStore.toast(
            Translation.tr("Transición copiada (%1)").arg(MixLogic.transitionLabel(src)),
            "content_copy",
            "info",
            "",
            null
        );
    }

    function pasteTransition(playlistId: string, fromId: string, toId: string): void {
        if (!root.clipboardTransition || !playlistId || !fromId || !toId) return;
        const existing = root.transitionFor(playlistId, fromId, toId);
        const a = root.analysisOf(fromId);
        const b = root.analysisOf(toId);
        const base = existing || MixLogic.defaultTransitionObj(fromId, toId, a, b);
        const clampedBars = MixLogic.clampBars(root.clipboardTransition.bars, a?.bpm, b?.bpm);
        const next = Object.assign({}, MixLogic.deepClone(base), MixLogic.deepClone(root.clipboardTransition), {
            schema_version: 2,
            from_track_id: fromId,
            to_track_id: toId,
            fromVideoId: fromId,
            toVideoId: toId,
            bars: clampedBars
        });
        root.saveTransition(playlistId, next);
        MusicStore.toast(
            Translation.tr("Transición pegada (%1 · %2 bars)").arg(MixLogic.transitionLabel(next)).arg(clampedBars),
            "content_paste",
            "success",
            "",
            null
        );
    }

    // ── Export / Import Mix JSON & Export Continuous DJ Set Audio (MP3/WAV) ──

    property string _pendingImportPlaylistId: ""
    property string _pendingExportPlaylistId: ""
    property string _pendingExportTitle: ""
    property string _pendingAudioPlaylistId: ""
    property string _pendingAudioTitle: ""
    property var _pendingAudioTracks: []
    property string _pendingAudioFormat: "mp3"

    readonly property Process _exportPicker: Process {
        id: exportPicker
        stdout: StdioCollector {
            onStreamFinished: {
                const picked = (text || "").trim().split("\n")[0].trim();
                const pid = root._pendingExportPlaylistId;
                const title = root._pendingExportTitle;
                root._pendingExportPlaylistId = "";
                if (!pid || !picked) return;
                root.request({ op: "exportPlaylistMix", playlistId: pid, title: title, targetDir: picked }, res => {
                    if (res.ok && res.data?.path)
                        MusicStore.toast(Translation.tr("Mix exportado en %1").arg(res.data.path), "download_done", "success", "", null);
                    else
                        MusicStore.toast(Translation.tr("No se pudo exportar el Mix JSON"), "error", "error", "", null);
                });
            }
        }
    }

    readonly property Process _audioExportPicker: Process {
        id: audioExportPicker
        stdout: StdioCollector {
            onStreamFinished: {
                const picked = (text || "").trim().split("\n")[0].trim();
                const pid = root._pendingAudioPlaylistId;
                const title = root._pendingAudioTitle;
                const tracks = root._pendingAudioTracks;
                const fmt = root._pendingAudioFormat;
                root._pendingAudioPlaylistId = "";
                root._pendingAudioTracks = [];
                if (!pid || !picked || !tracks.length) return;
                const st = root.stateOf(pid);
                root.exportActive = true;
                root.exportPercent = 2;
                root.exportStage = "preparing";
                MusicStore.toast(Translation.tr("Renderizando DJ Set (%1)…").arg(fmt.toUpperCase()), "album", "info", "", null);
                root.request({
                    op: "exportAudioSet",
                    playlistId: pid,
                    title: title,
                    tracks: tracks.map(t => ({
                        videoId: String(t?.videoId || ""),
                        title: String(t?.title || ""),
                        localPath: t?.localPath || t?.path || ""
                    })).filter(t => t.videoId.length > 0),
                    transitions: st.transitions || [],
                    targetDir: picked,
                    format: fmt
                }, res => {
                    root.exportActive = false;
                    if (res.ok && res.data?.path)
                        MusicStore.toast(Translation.tr("DJ Set exportado: %1").arg(res.data.path), "album", "success", "", null);
                    else
                        MusicStore.toast(Translation.tr("Error al exportar DJ Set: %1").arg(res?.error || ""), "error", "error", "", null);
                });
            }
        }
    }

    readonly property Process _importPicker: Process {
        id: importPicker
        stdout: StdioCollector {
            onStreamFinished: {
                const picked = (text || "").trim().split("\n")[0].trim();
                const pid = root._pendingImportPlaylistId;
                root._pendingImportPlaylistId = "";
                if (!pid || !picked) return;
                root.importFromPath(pid, picked);
            }
        }
    }

    function exportMix(playlistId: string, title: string): void {
        if (!playlistId) return;
        root._pendingExportPlaylistId = playlistId;
        root._pendingExportTitle = title || playlistId;
        exportPicker.command = [
            "python3", Directories.scriptPath + "/portal_pick.py",
            "--title", Translation.tr("Elegí carpeta para exportar Mix JSON"),
            "--directory"
        ];
        exportPicker.running = true;
    }

    function exportAudioSet(playlistId: string, title: string, tracks, fmt: string): void {
        if (!playlistId || !Array.isArray(tracks) || tracks.length < 2 || root.exportActive) return;
        root._pendingAudioPlaylistId = playlistId;
        root._pendingAudioTitle = title || playlistId;
        root._pendingAudioTracks = tracks.slice();
        root._pendingAudioFormat = fmt || "mp3";
        audioExportPicker.command = [
            "python3", Directories.scriptPath + "/portal_pick.py",
            "--title", Translation.tr("Elegí carpeta para exportar DJ Set (%1)").arg((fmt || "mp3").toUpperCase()),
            "--directory"
        ];
        audioExportPicker.running = true;
    }

    function importMix(playlistId: string): void {
        if (!playlistId) return;
        root._pendingImportPlaylistId = playlistId;
        importPicker.command = [
            "python3", Directories.scriptPath + "/portal_pick.py",
            "--title", Translation.tr("Importar Mix JSON"),
            "--filter", "JSON (*.json)|*.json"
        ];
        importPicker.running = true;
    }

    function importFromPath(playlistId: string, sourcePath: string): void {
        if (!playlistId || !sourcePath) return;
        const cur = root.stateOf(playlistId);
        const snaps = Object.assign({}, root._undoSnapshots);
        snaps[playlistId] = {
            prevCustomOrder: Array.isArray(cur.customOrder) ? cur.customOrder.slice() : [],
            prevTransitions: Array.isArray(cur.transitions) ? cur.transitions.slice() : []
        };
        root._undoSnapshots = snaps;
        root.request({ op: "importPlaylistMix", playlistId: playlistId, sourcePath: sourcePath }, res => {
            if (res.ok && res.data?.state) {
                const map = Object.assign({}, root.playlistStates);
                map[playlistId] = res.data.state;
                root.playlistStates = map;
                root.stateVersion++;
                root.playlistStateChanged(playlistId);
                MusicStore.toast(Translation.tr("Mix importado correctamente"), "upload_file", "success", "", null);
            } else {
                MusicStore.toast(Translation.tr("Archivo Mix JSON inválido"), "error", "error", "", null);
            }
        });
    }

    // ── Dual-Deck Playback Bridge ────────────────────────────────────────────

    function playMixedCollection(playlistId: string, tracks, startIndex: int, cb): void {
        if (!root.available) {
            root.notifyUnavailable();
            if (cb) cb({ ok: false, error: "mixer_dependencies_missing" });
            return;
        }
        if (!Array.isArray(tracks) || tracks.length === 0) {
            if (cb) cb({ ok: false, error: "empty_tracks" });
            return;
        }
        const st = root.stateOf(playlistId);
        const payloadTracks = tracks.map(t => ({
            videoId: String(t?.videoId || ""),
            title: String(t?.title || ""),
            duration: Number(t?.duration || (Number(t?.durationMs || 0) / 1000) || 0),
            localPath: t?.localPath || t?.path || ""
        })).filter(t => t.videoId.length > 0);

        root.active = true;
        root.activePlaylistId = playlistId;
        root.inTransition = false;
        root.nextMixStartMs = -1;
        root.nextMixDurationMs = 0;
        root.nextMixBypass = false;
        root.playbackRate = root.liveTempoScale;
        root.request({ op: "volume", value: MusicStore.volume }, null);
        root.request({ op: "muted", value: MusicStore.muted }, null);
        root.request({
            op: "setLiveControl",
            eqLow: root.liveEqLow, eqMid: root.liveEqMid, eqHigh: root.liveEqHigh,
            filter: root.liveFilter, fxPad: root.liveFxPad, tempoScale: root.liveTempoScale
        }, null);
        root.request({
            op: "playQueue",
            playlistId: playlistId,
            tracks: payloadTracks,
            startIndex: Math.max(0, Math.min(payloadTracks.length - 1, startIndex)),
            transitions: st.transitions || []
        }, res => {
            if (!res.ok) {
                root.active = false;
                if (String(res.error || "").indexOf("mixer_dependencies_missing") === 0) {
                    root.available = false;
                    root.notifyUnavailable();
                }
            }
            if (cb) cb(res);
        });
    }

    function pausePlayback(): void {
        if (root.active || root.previewPlaying) root.request({ op: "pause" }, null);
    }

    function resumePlayback(): void {
        if (root.active) root.request({ op: "resume" }, null);
    }

    function stopPlayback(): void {
        root.active = false;
        root.inTransition = false;
        root.activeTransitionPreset = "";
        root.nextMixStartMs = -1;
        root.nextMixDurationMs = 0;
        root.nextMixBypass = false;
        root.previewPlaying = false;
        root.playbackRate = 1.0;
        root.vuA = root.vuB = root.vuL = root.vuR = 0;
        if (root.daemonReady) root.request({ op: "stop" }, null);
    }

    function seekPlayback(ms: real, cb): void {
        if (root.active) root.request({ op: "seek", value: Math.max(0, ms / 1000.0) }, cb || null);
        else if (cb) cb({ ok: false, error: "not_active" });
    }

    function syncQueue(tracks, currentIndex: int): void {
        if (!root.active || !Array.isArray(tracks) || tracks.length === 0) return;
        const payloadTracks = tracks.map(t => ({
            videoId: String(t?.videoId || ""),
            title: String(t?.title || ""),
            duration: Number(t?.duration || (Number(t?.durationMs || 0) / 1000) || 0),
            localPath: String(t?.localPath || t?.path || "")
        })).filter(t => t.videoId.length > 0);
        if (payloadTracks.length === 0) return;
        const st = root.activePlaylistId ? root.stateOf(root.activePlaylistId) : null;
        root.request({
            op: "updateQueue",
            tracks: payloadTracks,
            currentIndex: Math.max(0, Math.min(payloadTracks.length - 1, currentIndex)),
            transitions: st?.transitions || []
        }, null);
    }

    function nextTrack(cb): void {
        if (root.active) root.request({ op: "next" }, cb || null);
    }

    function previousTrack(cb): void {
        if (root.active) root.request({ op: "previous" }, cb || null);
    }

    function setVolume(v: real): void {
        if (root.daemonReady) root.request({ op: "volume", value: Math.max(0, Math.min(1, v)) }, null);
    }

    function setMuted(m: bool): void {
        if (root.daemonReady) root.request({ op: "muted", value: Boolean(m) }, null);
    }

    // ── Transition Editor Modal & Live Loop Preview ──────────────────────────

    function openEditor(playlistId: string, fromTrack, toTrack): void {
        if (!root.available) {
            root.notifyUnavailable();
            return;
        }
        if (!playlistId || !fromTrack?.videoId || !toTrack?.videoId) return;
        const fromId = String(fromTrack.videoId);
        const toId = String(toTrack.videoId);
        const existing = root.transitionFor(playlistId, fromId, toId);
        root.editorRequest = {
            playlistId: playlistId,
            fromTrack: root._plainTrack(fromTrack),
            toTrack: root._plainTrack(toTrack),
            transition: existing ? Object.assign({}, existing) : null
        };
        root.editorOpen = true;
    }

    // Queue rows are live ListModel objects; reading unknown roles from them inside bindings
    // loops the readers, so the editor always works on a plain copy.
    function _plainTrack(t): var {
        if (!t) return null;
        const pick = k => { try { const v = t[k]; return v === undefined || v === null ? "" : v; } catch (_) { return ""; } };
        return {
            videoId: String(pick("videoId")),
            title: String(pick("title")),
            coverUrl: String(pick("coverUrl") || pick("thumbnail")),
            thumbnail: String(pick("thumbnail")),
            artists: Array.isArray(pick("artists")) ? pick("artists") : [],
            artistsText: String(pick("artistsText") || (Array.isArray(pick("artistNames")) ? pick("artistNames").join(", ") : pick("artistNames"))),
            duration: Number(pick("duration") || 0),
            localPath: String(pick("localPath") || pick("path"))
        };
    }

    function closeEditor(): void {
        root.stopPreview();
        root.editorOpen = false;
        root.editorRequest = null;
    }

    function overrideTrackBpm(videoId: string, localPath: string, newBpm: real, cb): void {
        if (!videoId || !(newBpm > 0)) return;
        const clamped = Math.round(Math.max(45, Math.min(220, Number(newBpm))) * 10) / 10;
        root.request({
            op: "overrideBpm",
            videoId: videoId,
            localPath: localPath || "",
            bpm: clamped
        }, res => {
            if (res.ok && res.data?.summary) {
                const next = Object.assign({}, root.analysisMap);
                next[videoId] = res.data.summary;
                root.analysisMap = next;
                root.analysisVersion++;
            }
            if (cb) cb(res);
        });
    }

    function fetchTransitionData(fromTrack, toTrack, transition, cb): void {
        if (!fromTrack?.videoId || !toTrack?.videoId) return;
        root.request({
            op: "getTransitionData",
            fromVideoId: String(fromTrack.videoId),
            toVideoId: String(toTrack.videoId),
            fromLocal: fromTrack.localPath || fromTrack.path || "",
            toLocal: toTrack.localPath || toTrack.path || "",
            transition: transition || null,
            points: 96
        }, cb);
    }

    function sampleCurves(transition, analysisA, analysisB, cb): void {
        root.request({
            op: "sampleCurves",
            transition: transition,
            bpmA: analysisA?.bpm || 120,
            bpmB: analysisB?.bpm || 120,
            camelotA: analysisA?.camelot || "",
            camelotB: analysisB?.camelot || "",
            energyA: analysisA?.energyAvg ?? 0.5,
            energyB: analysisB?.energyAvg ?? 0.5,
            points: 96
        }, cb);
    }

    function startPreview(fromTrack, toTrack, transition, cb): void {
        if (!fromTrack?.videoId || !toTrack?.videoId) return;
        if (!root.active && MusicPlayer.isPlaying) MusicPlayer.pause();
        root.setVolume(MusicStore.volume);
        root.setMuted(MusicStore.muted);
        root.request({
            op: "startPreview",
            fromVideoId: String(fromTrack.videoId),
            toVideoId: String(toTrack.videoId),
            fromLocal: fromTrack.localPath || fromTrack.path || "",
            toLocal: toTrack.localPath || toTrack.path || "",
            transition: transition
        }, res => {
            root.previewPlaying = !!res.ok;
            if (cb) cb(res);
        });
    }

    function updatePreview(transition): void {
        if (!root.previewPlaying) return;
        root.request({ op: "updatePreview", transition: transition }, null);
    }

    function stopPreview(): void {
        if (!root.previewPlaying && !root.daemonReady) return;
        root.previewPlaying = false;
        root.previewTimelineT = 0.0;
        root.previewPhaseProgress = 0.0;
        if (root.daemonReady) root.request({ op: "stopPreview" }, null);
    }

    function shutdown(): void {
        root.closing = true;
        root.active = false;
        root.previewPlaying = false;
        root.djDeckOpen = false;
        root.reorderPreviewOpen = false;
        root.reorderPreviewRequest = null;
        root.nextMixStartMs = -1;
        root.nextMixDurationMs = 0;
        root.nextMixBypass = false;
        root._pending = {};
        if (exportPicker.running) exportPicker.running = false;
        if (audioExportPicker.running) audioExportPicker.running = false;
        if (importPicker.running) importPicker.running = false;
        daemonProc.stdinEnabled = false;
    }
}
