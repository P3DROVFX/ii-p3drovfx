pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services
import qs.music
import "MusicMixLogic.js" as MixLogic

// One daemon per player. Keep queue ownership in MusicPlayer and persistent
// playlist state here. Each controller owns its own request lifetime.
Singleton {
    id: root

    readonly property MixBackend backend: MixBackend {
        onReceived: msg => {
            switch (msg.event) {
            case "ready": root.ensureLyricsOffsetsLoaded(); break;
            case "analysisReady":
            case "analysisProgress": root.analysis.receive(msg); break;
            case "exportProgress": root.files.receive(msg); break;
            case "previewStatus":
                if (root.preview.playing) root.preview.status = msg;
                break;
            default: root.playback.receive(msg);
            }
        }
        onDisconnected: {
            root.preview.reset();
            root.analysis.disconnectBackend();
            root.playback.disconnectBackend();
        }
    }
    readonly property MixAnalysis analysis: MixAnalysis { backend: root.backend }
    readonly property MixPreview preview: MixPreview { backend: root.backend }
    readonly property MixPlayback playback: MixPlayback {
        backend: root.backend
        playlists: root
        preview: root.preview
    }
    readonly property MixEditorSession editor: MixEditorSession {
        backend: root.backend
        playlists: root
        preview: root.preview
        analysis: root.analysis
    }
    readonly property MixFiles files: MixFiles {
        backend: root.backend
        playlists: root
    }
    readonly property bool available: backend.available
    readonly property string dependencyMessage: backend.dependencyMessage
    readonly property bool editorOpen: editor.opened

    function notifyUnavailable(): void { root.backend.notifyUnavailable(); }
    function closeEditor(): void { root.editor.close(); }

    function previewDraft(cb): void {
        if (!root.editor.draft) return;
        if (!root.playback.active && MusicPlayer.isPlaying) MusicPlayer.pause();
        root.playback.setVolume(MusicStore.volume);
        root.playback.setMuted(MusicStore.muted);
        root.preview.start(root.editor.fromTrack, root.editor.toTrack, root.editor.draft, cb);
    }

    property int stateVersion: 0
    property var playlistStates: ({})
    property var _loadedPlaylists: ({})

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

    // ── Copy / Paste Transition Clipboard ────────────────────────────────────
    property var clipboardTransition: null
    readonly property bool hasClipboard: clipboardTransition !== null

    // ── Smart Reorder Preview & Undo Snapshots ───────────────────────────────
    property var _undoSnapshots: ({})
    property bool reorderPreviewOpen: false
    property var reorderPreviewRequest: null

    signal playlistStateChanged(string playlistId)
    signal lyricsOffsetChanged(string videoId, real offsetSec)

    // ── Per-Track Lyrics Sync Offset ─────────────────────────────────────────

    function ensureLyricsOffsetsLoaded(): void {
        if (root._lyricsOffsetsLoaded) return;
        root._lyricsOffsetsLoaded = true;
        root.backend.request({ op: "getLyricsOffsets" }, res => {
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
        root.backend.request({ op: "setLyricsOffset", videoId: videoId, offsetSec: clamped }, null);
    }

    function nudgeLyricsOffset(videoId: string, deltaSec: real): void {
        if (!videoId) return;
        root.setLyricsOffset(videoId, root.lyricsOffsetOf(videoId) + deltaSec);
    }

    // ── Live DJ Deck Performance API ─────────────────────────────────────────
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

    function hasCustomOrder(playlistId: string): bool {
        const st = root.stateOf(playlistId);
        return Array.isArray(st.customOrder) && st.customOrder.length > 0;
    }

    function ensurePlaylistLoaded(playlistId: string, tracks): void {
        if (!playlistId) return;
        if (root.playlistStates[playlistId] !== undefined) {
            root._loadedPlaylists[playlistId] = true;
            if (root.isMixEnabled(playlistId) && Array.isArray(tracks) && tracks.length > 0)
                root.analysis.analyzePlaylist(playlistId, tracks);
            return;
        }
        if (root._loadedPlaylists[playlistId]) {
            if (root.isMixEnabled(playlistId) && Array.isArray(tracks) && tracks.length > 0)
                root.analysis.analyzePlaylist(playlistId, tracks);
            return;
        }
        root._loadedPlaylists[playlistId] = true;
        const prior = root.playlistStates[playlistId];
        root.backend.request({ op: "loadPlaylistMix", playlistId: playlistId }, res => {
            if (!res.ok || !res.data) {
                delete root._loadedPlaylists[playlistId];
                return;
            }
            if (root.playlistStates[playlistId] !== prior) return;
            const next = Object.assign({}, root.playlistStates);
            next[playlistId] = res.data;
            root.playlistStates = next;
            root.stateVersion++;
            root.playlistStateChanged(playlistId);
            if (res.data.mixEnabled && Array.isArray(tracks) && tracks.length > 0)
                root.analysis.analyzePlaylist(playlistId, tracks);
        });
    }

    function _commitState(playlistId: string, nextState, cb): void {
        if (!playlistId) return;
        const map = Object.assign({}, root.playlistStates);
        const previous = map[playlistId];
        map[playlistId] = nextState;
        root.playlistStates = map;
        root.stateVersion++;
        root.playlistStateChanged(playlistId);
        root.backend.request({ op: "savePlaylistMix", playlistId: playlistId, state: nextState }, res => {
            if (!res.ok && root.playlistStates[playlistId] === nextState) {
                const rollback = Object.assign({}, root.playlistStates);
                rollback[playlistId] = previous;
                root.playlistStates = rollback;
                root.stateVersion++;
                root.playlistStateChanged(playlistId);
            }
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
            root.analysis.analyzePlaylist(playlistId, tracks);
        }
        // The set that is playing right now starts mixing from where it is.
        if (enabled && !root.playback.active && MusicPlayer.hasTrack && MusicPlayer.queue.count >= 2
                && String(MusicPlayer.current?.sourceId || "") === playlistId) {
            MusicPlayer.startMix(playlistId, Math.max(0, MusicPlayer.currentIndex), MusicPlayer.positionMs, !MusicPlayer.isPlaying);
        }
        if (!enabled && root.playback.active && root.playback.activePlaylistId === playlistId) {
            MusicPlayer.leaveMix();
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
            MusicStore.toast(Translation.tr("Need at least 3 songs to organize the set"), "auto_awesome", "info", "", null);
            return false;
        }
        const curTracks = root.orderedTracks(playlistId, rawTracks);
        if (curTracks.filter(t => Number(root.analysis.analysisMap[t.videoId]?.bpm) > 0).length < 3) {
            MusicStore.toast(Translation.tr("Analyzing songs… wait a moment for BPM detection"), "hourglass_top", "info", "", null);
            root.analysis.analyzePlaylist(playlistId, rawTracks);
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
        if (root.reorderPreviewOpen) root.backend.request({ op: "cancelReorder" }, null);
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

        cur.transitions = plan.transitions;
        root._commitState(playlistId, cur, null);

        const st = plan.stats || {};
        const cut = Math.round(Number(st.costReductionPct || 0));
        const parts = [Translation.tr("Set order saved")];
        if (cut > 0) parts.push(Translation.tr("−%1% jumps").arg(cut));
        const summary = parts.join(" · ");
        MusicStore.toast(summary, "auto_awesome", "success", Translation.tr("Undo"), () => root.undoReorder(playlistId));
    }

    function requestOrder(playlistId, tracks, goal, fromCurrent, cb, onError): void {
        const state = root.playlistStates[playlistId];
        const isBoolGoal = (typeof goal === "string" && goal.length > 0 && ["smooth", "rise", "wave", "harmonic", "cooldown"].indexOf(goal) >= 0);
        const effGoal = isBoolGoal ? goal : "smooth";
        const effFromCurrent = isBoolGoal ? Boolean(fromCurrent) : Boolean(goal);
        const anchor = effFromCurrent ? String(MusicPlayer.current?.videoId || "") : (typeof goal === "string" && !isBoolGoal ? goal : "");
        const multiStart = typeof fromCurrent === "boolean" && !isBoolGoal ? fromCurrent : !effFromCurrent;
        root.backend.request({
            op: "previewSmartReorder", playlistId: playlistId,
            tracks: tracks.map(t => ({ videoId: t.videoId })),
            existingTransitions: state?.transitions || [],
            anchorVideoId: anchor, multiStart: multiStart, goal: effGoal
        }, res => {
            if (res.error === "superseded") {
                if (typeof onError === "function") onError("superseded");
                return;
            }
            if (state !== root.playlistStates[playlistId]) {
                if (typeof onError === "function") onError("stale");
                return;
            }
            if (!res.ok || !res.data?.videoIds) {
                const msg = String(res?.error || "error");
                if (typeof onError === "function") onError(msg);
                else MusicStore.toast(Translation.tr("Could not reorder playlist"), "error", "error", "", null);
                return;
            }
            if (typeof cb === "function") cb(res.data);
        });
    }

    function autoRemix(playlistId: string, rawTracks, arcMode: string): void {
        if (!playlistId || !Array.isArray(rawTracks) || rawTracks.length < 2) return;
        const map = { club: "rise", wave: "wave", harmonic: "harmonic", chill: "cooldown" };
        const goal = map[arcMode] || arcMode || "smooth";
        root.requestOrder(playlistId, rawTracks, goal, false, plan => {
            if (plan.analyzedCount < 2) {
                root.analysis.analyzePlaylist(playlistId, rawTracks);
                return;
            }
            root.commitSmartReorder(playlistId, rawTracks, plan);
        });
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
        MusicStore.toast(Translation.tr("Previous state restored"), "undo", "info", "", null);
    }

    function moveTrack(playlistId: string, rawTracks, fromIdx: int, toIdx: int): void {
        const list = Array.from(rawTracks || []);
        if (!playlistId || list.length < 2) return;
        const from = Math.max(0, Math.min(list.length - 1, fromIdx));
        const to = Math.max(0, Math.min(list.length - 1, toIdx));
        if (from === to) return;

        const ordered = root.orderedTracks(playlistId, list);
        const ids = ordered.map(t => String(t?.videoId || "")).filter(Boolean);
        if (ids.length < 2 || from >= ids.length || to >= ids.length) return;

        const cur = Object.assign({}, root.stateOf(playlistId));
        const snaps = Object.assign({}, root._undoSnapshots);
        snaps[playlistId] = {
            prevCustomOrder: Array.isArray(cur.customOrder) ? cur.customOrder.slice() : [],
            prevTransitions: Array.isArray(cur.transitions) ? cur.transitions.slice() : []
        };
        root._undoSnapshots = snaps;

        if (!Array.isArray(cur.originalOrder) || cur.originalOrder.length === 0) {
            cur.originalOrder = list.map(t => String(t?.videoId || "")).filter(Boolean);
        }
        const [moved] = ids.splice(from, 1);
        ids.splice(to, 0, moved);
        cur.mixEnabled = true;
        cur.customOrder = ids;
        root._commitState(playlistId, cur, null);
        MusicStore.toast(Translation.tr("Song moved in the set"), "swap_vert", "success", Translation.tr("Undo"), () => root.undoReorder(playlistId));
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
            Translation.tr("Original order is back"),
            "undo",
            "info",
            Translation.tr("Undo"),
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

    function saveTransition(playlistId: string, tr, cb): void {
        const fid = tr ? String(tr.from_track_id || tr.fromVideoId || "") : "";
        const tid = tr ? String(tr.to_track_id || tr.toVideoId || "") : "";
        if (!playlistId || !fid || !tid) {
            if (cb) cb({ ok: false, error: "invalid_transition" });
            return;
        }
        const cur = Object.assign({}, root.stateOf(playlistId));
        cur.transitions = MixLogic.upsertTransition(cur.transitions, tr);
        root._commitState(playlistId, cur, cb);
    }

    function setNoTransition(playlistId: string, fromId: string, toId: string): void {
        if (!playlistId || !fromId || !toId) return;
        const a = root.analysis.analysisOf(fromId);
        const durA = Number(a?.duration || 180);
        const endSec = Math.max(0, Number(a?.lastActiveSec || (durA - 0.5)));
        const macro = root.backend.catalog?.patches?.no_transition || {};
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
        root.saveTransition(playlistId, tr, null);
        MusicStore.toast(Translation.tr("Marked as hard cut"), "content_cut", "info", "", null);
    }

    function setNoMix(playlistId: string, fromId: string, toId: string): void {
        if (!playlistId || !fromId || !toId) return;
        const a = root.analysis.analysisOf(fromId);
        const durA = Number(a?.duration || 180);
        const macro = root.backend.catalog?.patches?.no_mix || {};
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
        root.saveTransition(playlistId, tr, null);
        MusicStore.toast(Translation.tr("No mix here: both songs play in full"), "link_off", "info", "", null);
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
        MusicStore.toast(Translation.tr("Transition reset to Auto"), "auto_fix_high", "info", "", null);
    }

    function copyTransition(playlistId: string, fromId: string, toId: string): void {
        const existing = root.transitionFor(playlistId, fromId, toId);
        const a = root.analysis.analysisOf(fromId);
        const b = root.analysis.analysisOf(toId);
        const src = existing || MixLogic.defaultTransitionObj(fromId, toId, a, b, root.backend.catalog?.patches?.club_overlap);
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
            Translation.tr("%1 transition copied").arg(MusicStyle.mixStyleName(MixLogic.transitionDisplay(src))),
            "content_copy",
            "info",
            "",
            null
        );
    }

    function pasteTransition(playlistId: string, fromId: string, toId: string): void {
        if (!root.clipboardTransition || !playlistId || !fromId || !toId) return;
        const existing = root.transitionFor(playlistId, fromId, toId);
        const a = root.analysis.analysisOf(fromId);
        const b = root.analysis.analysisOf(toId);
        const base = existing || MixLogic.defaultTransitionObj(fromId, toId, a, b, root.backend.catalog?.patches?.club_overlap);
        const clampedBars = MixLogic.clampBars(root.clipboardTransition.bars, a?.bpm, b?.bpm);
        const next = Object.assign({}, MixLogic.deepClone(base), MixLogic.deepClone(root.clipboardTransition), {
            schema_version: 2,
            from_track_id: fromId,
            to_track_id: toId,
            fromVideoId: fromId,
            toVideoId: toId,
            bars: clampedBars
        });
        root.saveTransition(playlistId, next, null);
        MusicStore.toast(
            Translation.tr("%1 transition pasted").arg(MusicStyle.mixStyleName(MixLogic.transitionDisplay(next))),
            "content_paste",
            "success",
            "",
            null
        );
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
        root.backend.request({ op: "importPlaylistMix", playlistId: playlistId, sourcePath: sourcePath }, res => {
            if (res.ok && res.data?.state) {
                const map = Object.assign({}, root.playlistStates);
                map[playlistId] = res.data.state;
                root.playlistStates = map;
                root.stateVersion++;
                root.playlistStateChanged(playlistId);
                MusicStore.toast(Translation.tr("Project opened"), "upload_file", "success", Translation.tr("Undo"), () => root.undoReorder(playlistId));
            } else {
                MusicStore.toast(Translation.tr("This file is not an ii Music project"), "error", "error", Translation.tr("Choose another"), () => root.files.importMix(playlistId));
            }
        });
    }

    function openEditor(playlistId: string, fromTrack, toTrack): void {
        if (!root.available) {
            root.notifyUnavailable();
            return;
        }
        if (!playlistId || !fromTrack?.videoId || !toTrack?.videoId) return;
        const fromId = String(fromTrack.videoId);
        const toId = String(toTrack.videoId);
        const existing = root.transitionFor(playlistId, fromId, toId);
        root.editor.open({
            playlistId: playlistId,
            fromTrack: root._plainTrack(fromTrack),
            toTrack: root._plainTrack(toTrack),
            transition: existing ? Object.assign({}, existing) : null
        });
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


    function shutdown(): void {
        root.editor.close();
        root.files.shutdown();
        root.backend.shutdown();
    }
}
