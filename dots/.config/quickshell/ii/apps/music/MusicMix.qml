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
            case "ready": root._sendTaste(); root.ensureLyricsOffsetsLoaded(); break;
            case "analysisReady":
            case "analysisError":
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
    readonly property string taste: MusicStore.mixTaste
    onTasteChanged: if (root.backend.daemonReady) root._sendTaste();
    function _sendTaste(): void {
        root.backend.request({ op: "mixStyle", value: root.taste }, null);
        root.analysis.forgetPlans();
    }
    // The user's choice in Preferences. Off, nothing of the mixer shows or runs.
    readonly property bool enabled: MusicStore.mixer
    onEnabledChanged: {
        if (root.enabled) {
            root.backend.recheck(null);
            return;
        }
        MusicPlayer.leaveMix();
        root.playback.cancelPrepare();
        root.editor.close();
        root.playback.djDeckOpen = false;
        root.reorderPreviewOpen = false;
        root.preview.stop();
        root.backend.turnOff();
    }
    readonly property bool editorOpen: editor.opened
    // Something of the mixer would be lost with this process (MusicSwap).
    readonly property bool busy: playback.active || playback.preparing || editor.opened
        || files.exportActive || files.choosingAudioFolder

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
        return root.enabled && Boolean(root.stateOf(playlistId).mixEnabled);
    }

    function isMixOff(playlistId: string): bool {
        return playlistId.length > 0 && Boolean(root.stateOf(playlistId).mixOff);
    }

    function hasCustomOrder(playlistId: string): bool {
        const st = root.stateOf(playlistId);
        return Array.isArray(st.customOrder) && st.customOrder.length > 0;
    }

    function playlistOrderIds(playlistId: string): var {
        const raw = root._rawTracks[playlistId];
        if (raw?.length) return root.orderedTracks(playlistId, raw).map(t => t.videoId);
        const st = root.stateOf(playlistId);
        return st.customOrder?.length ? st.customOrder : st.originalOrder;
    }

    // A previously saved order can span more than the first page of a query.
    function savedOrderSize(playlistId: string): int {
        const st = root.stateOf(playlistId);
        return Math.max(st.originalOrder?.length || 0, st.customOrder?.length || 0);
    }

    function ensurePlaylistLoaded(playlistId: string, tracks): void {
        if (!playlistId || !root.enabled) return;
        if (Array.isArray(tracks) && tracks.length > 0) {
            root._rawTracks[playlistId] = tracks.slice();
            root._arrangeSoon.restart();
        }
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
            const latest = root._rawTracks[playlistId] || tracks;
            if (res.data.mixEnabled && latest?.length) {
                root.analysis.analyzePlaylist(playlistId, latest);
                root._arrangeSoon.restart();
            }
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
        // Turned off here while everything else mixes: only this one is left alone.
        cur.mixOff = !enabled && playlistId !== "queue" && MusicStore.mixAlways;
        if (enabled && (!cur.originalOrder || cur.originalOrder.length === 0) && Array.isArray(tracks)) {
            cur.originalOrder = tracks.map(t => String(t?.videoId || "")).filter(Boolean);
        }
        root._commitState(playlistId, cur, null);
        if (enabled && Array.isArray(tracks) && tracks.length > 0) {
            if (playlistId !== "queue" && !root.playback.active) root._rawTracks[playlistId] = root._rawTracks[playlistId] || tracks.slice();
            root._arrangeSoon.restart();
            root.analysis.analyzePlaylist(playlistId, tracks);
        }
        // The set that is playing right now starts mixing from where it is.
        if (enabled && !root.playback.active && !root.playback.preparing && MusicPlayer.hasTrack && MusicPlayer.queue.count >= 2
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

    // ── Automatic order ──
    // Once the songs of a set are known, they are put so that each goes with the next. An order
    // made by hand always wins, and "Undo" keeps the set as it was.
    property var _rawTracks: ({})
    property var _arranged: ({})
    readonly property Timer _arrangeSoon: Timer { interval: 1500; onTriggered: root._arrangeSets() }
    readonly property Connections _arrangeWatch: Connections {
        target: root.analysis
        function onProgressVersionChanged(): void { root._arrangeSoon.restart(); }
        function onAnalysisVersionChanged(): void { root._arrangeSoon.restart(); }
    }
    function _arrangeSets(): void {
        if (!root.enabled || !MusicStore.mixOrder) return;
        for (const pid of Object.keys(root._rawTracks)) {
            const st = root.playlistStates[pid];
            const raw = root._rawTracks[pid];
            const progress = root.analysis.progressOf(pid);
            if (!st?.mixEnabled || st.orderByHand || (root.hasCustomOrder(pid) && !st.autoOrder) || raw.length < 3 || progress?.active) continue;
            if (root.playback.activePlaylistId === pid && root.playback.inTransition) {
                root._arrangeSoon.restart();
                continue;
            }
            const known = raw.filter(t => root.analysis.analysisMap[t.videoId]?.bpm > 0).length;
            const stamp = JSON.stringify(raw.map(t => [t.videoId, root.analysis.analysisMap[t.videoId]?.bpm,
                root.analysis.analysisMap[t.videoId]?.schemaVersion]));
            if (known < 3 || root._arranged[pid] === stamp) continue;
            root._arranged[pid] = stamp;
            // Freeze the played prefix. An analysis finishing during playback
            // must not move unplayed songs behind the current song.
            const ordered = root.orderedTracks(pid, raw);
            const playing = MusicPlayer.current?.sourceId === pid && !MusicPlayer.shuffled;
            const at = MusicPlayer.currentIndex;
            const index = !playing ? -1 : ordered[at]?.videoId === MusicPlayer.current.videoId
                ? at : ordered.findIndex(t => t.videoId === MusicPlayer.current.videoId);
            const prefix = index > 0 ? ordered.slice(0, index).map(t => t.videoId) : [];
            if (ordered.length - prefix.length < 3) continue;
            root.requestOrder(pid, ordered.slice(prefix.length), "smooth", index >= 0, plan => {
                if ((index >= 0 && MusicPlayer.current?.videoId !== ordered[index].videoId)
                        || (root.playback.activePlaylistId === pid && root.playback.inTransition)) {
                    delete root._arranged[pid];
                    root._arrangeSoon.restart();
                    return;
                }
                plan.videoIds = prefix.concat(plan.videoIds);
                const cur = Object.assign({}, root.stateOf(pid));
                if (!MusicStore.mixOrder || !cur.mixEnabled || cur.orderByHand || root._arranged[pid] !== stamp) return;
                const first = !cur.autoOrder;
                if (JSON.stringify(plan.videoIds) === JSON.stringify(root.orderedTracks(pid, raw).map(t => t.videoId))) return;
                if (!cur.originalOrder?.length) cur.originalOrder = raw.map(t => String(t.videoId));
                cur.customOrder = plan.videoIds.slice();
                cur.transitions = (cur.transitions || []).filter(t => t.mode !== "auto");
                cur.autoOrder = true;
                root._commitState(pid, cur, null);
                if (first) MusicStore.toast(Translation.tr("Songs arranged so they go together"), "auto_awesome", "success",
                    Translation.tr("Undo"), () => root.restoreOriginalOrder(pid));
            }, () => delete root._arranged[pid]);
            return;     // one at a time; the next pass takes the others
        }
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
        root._rememberOrder(playlistId, cur);

        if (!Array.isArray(cur.originalOrder) || cur.originalOrder.length === 0) {
            cur.originalOrder = (rawTracks || []).map(t => String(t?.videoId || "")).filter(Boolean);
        }
        cur.mixEnabled = true;
        cur.customOrder = plan.videoIds.slice();
        cur.orderByHand = true;
        cur.autoOrder = false;

        // An edited seam can become non-adjacent. Keep it for undo or a later drag.
        const saved = (cur.transitions || []).filter(t => t.mode !== "auto");
        cur.transitions = (plan.transitions || []).slice();
        for (const tr of saved)
            cur.transitions = MixLogic.upsertTransition(cur.transitions, tr);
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

    function _rememberOrder(playlistId: string, cur): void {
        const snaps = Object.assign({}, root._undoSnapshots);
        snaps[playlistId] = {
            prevCustomOrder: (cur.customOrder || []).slice(),
            prevTransitions: (cur.transitions || []).slice(),
            autoOrder: Boolean(cur.autoOrder),
            orderByHand: Boolean(cur.orderByHand)
        };
        root._undoSnapshots = snaps;
    }

    function undoReorder(playlistId: string): void {
        const snap = root._undoSnapshots[playlistId];
        if (!snap) return;
        const cur = Object.assign({}, root.stateOf(playlistId));
        cur.customOrder = snap.prevCustomOrder || [];
        cur.autoOrder = snap.autoOrder;
        cur.orderByHand = snap.orderByHand;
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
        root._rememberOrder(playlistId, cur);

        if (!Array.isArray(cur.originalOrder) || cur.originalOrder.length === 0) {
            cur.originalOrder = list.map(t => String(t?.videoId || "")).filter(Boolean);
        }
        const [moved] = ids.splice(from, 1);
        ids.splice(to, 0, moved);
        cur.mixEnabled = true;
        cur.orderByHand = true;
        cur.autoOrder = false;
        cur.customOrder = ids;
        root._commitState(playlistId, cur, null);
        MusicStore.toast(Translation.tr("Song moved in the set"), "swap_vert", "success", Translation.tr("Undo"), () => root.undoReorder(playlistId));
    }

    function restoreOriginalOrder(playlistId: string): void {
        if (!playlistId) return;
        const cur = Object.assign({}, root.stateOf(playlistId));
        if (!Array.isArray(cur.customOrder) || cur.customOrder.length === 0) return;
        root._rememberOrder(playlistId, cur);
        cur.customOrder = [];
        cur.orderByHand = true;
        cur.autoOrder = false;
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

    // The same, with what the mixer will do by itself where nothing was set by hand.
    function shownTransition(playlistId: string, fromId: string, toId: string): var {
        const saved = root.transitionFor(playlistId, fromId, toId);
        if (saved && saved.mode !== "auto") return saved;
        const plan = fromId && toId ? root.analysis.planOf(fromId, toId) : null;
        if (!plan) return saved;
        return {
            mode: "auto", preset_name: "auto", resolved_preset: plan.preset, bars: plan.bars,
            key_shift_b: plan.keyShift, keyDistance: plan.keyDistance, synced: plan.synced, curves: plan.curves,
            from_track_id: fromId, to_track_id: toId
        };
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
            Translation.tr("%1 transition copied").arg(MixNames.transition(MixLogic.transitionDisplay(src))),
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
            Translation.tr("%1 transition pasted").arg(MixNames.transition(MixLogic.transitionDisplay(next))),
            "content_paste",
            "success",
            "",
            null
        );
    }

    function importFromPath(playlistId: string, sourcePath: string): void {
        if (!playlistId || !sourcePath) return;
        const cur = root.stateOf(playlistId);
        root._rememberOrder(playlistId, cur);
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
