pragma ComponentBehavior: Bound
import QtQml
import qs.music
import qs.services

QtObject {
    id: root
    required property var backend
    required property var playlists
    required property var preview

    // ── Live Playback & Transition Telemetry ─────────────────────────────────
    property int playbackSession: 0
    property bool loadingTrack: false
    property bool active: false
    // The song playing is being fetched for the mixer; the normal player goes on meanwhile.
    property bool preparing: false
    property int _prepareTicket: 0
    property string activePlaylistId: ""
    property bool inTransition: false
    property real transitionProgress: 0.0
    property real incomingPositionMs: 0     // where the song a mix brings in is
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
    property bool npDeskOpen: false
    property bool djDeckOpen: false
    readonly property var neutralDeck: ({ eqLow: 1.0, eqMid: 1.0, eqHigh: 1.0, filter: 0.0, fxPad: "none", fxAmount: 1.0 })
    property var liveDecks: [neutralDeck, neutralDeck]   // the song playing, the next one
    property string liveTarget: "both"                   // "a", "b" or "both": what the knobs turn
    readonly property var liveShown: liveDecks[liveTarget === "b" ? 1 : 0]
    readonly property real liveEqLow: liveShown.eqLow
    readonly property real liveEqMid: liveShown.eqMid
    readonly property real liveEqHigh: liveShown.eqHigh
    readonly property real liveFilter: liveShown.filter  // -1.0 (LPF) .. 0 .. +1.0 (HPF)
    readonly property string liveFxPad: liveShown.fxPad
    readonly property real liveFxAmount: liveShown.fxAmount
    readonly property bool liveTouched: Math.abs(liveTempoScale - 1) >= 0.005 || liveDecks.some(d => d.fxPad !== "none"
        || Math.abs(d.filter) >= 0.01 || Math.abs(d.eqLow - 1) >= 0.01 || Math.abs(d.eqMid - 1) >= 0.01 || Math.abs(d.eqHigh - 1) >= 0.01)

    // A transition made by hand: it starts on the next bar and the crossfader takes it to the end.
    property bool byHand: false
    property bool handWaiting: false
    property real liveFader: 0.0
    // The songs changed places: a hand still on the crossfader has to let go first.
    signal handDone()
    property real liveTempoScale: 1.0            // 0.92 .. 1.08
    signal statusUpdated(real positionMs, real durationMs, int index, bool inTransition, real transitionProgress)
    signal trackChanged(int index, string videoId, real positionMs, real durationMs)
    signal playbackEnded()
    signal playbackError(string detail)

    // Where the engine's song is in the queue now: rows may have moved since it sent this.
    function _rowOf(msg): int {
        const queue = MusicPlayer.queue;
        const matches = i => {
            const row = queue.get(i);
            return msg.uid ? row.uid === msg.uid : row.videoId === msg.videoId;
        };
        const index = Number(msg.index ?? -1);
        if (index >= 0 && index < queue.count && matches(index)) return index;
        for (let i = 0; i < queue.count; i++) if (matches(i)) return i;
        return -1;
    }

    function prepare(track, cb): void {
        const ticket = ++root._prepareTicket;
        root.preparing = true;
        root.backend.request({ op: "prepare", videoId: String(track.videoId), localPath: track.localPath || track.path || "" }, res => {
            if (ticket !== root._prepareTicket) return;
            root.preparing = false;
            cb(res);
        });
    }
    function cancelPrepare(): void {
        ++root._prepareTicket;
        root.preparing = false;
    }

    function receive(msg): void {
        const ev = msg.event;
        if (msg.session != null && msg.session !== root.playbackSession) return;
        if (ev === "status") {
            if (!root.active) return;
            const idx = root._rowOf(msg);
            if (idx < 0) return;
            const posMs = Number(msg.position || 0) * 1000;
            const durMs = Number(msg.duration || 0) * 1000;
            root.inTransition = !!msg.inTransition;
            if (Number(msg.incomingPosition ?? -1) >= 0) root.incomingPositionMs = Number(msg.incomingPosition) * 1000;
            root.transitionProgress = Number(msg.transitionProgress || 0);
            if (msg.byHand) {
                root.byHand = true;
                root.handWaiting = false;
            } else if (root.byHand) {
                root._handOver();
            }
            if (typeof msg.playbackRate === "number" && msg.playbackRate > 0)
                root.playbackRate = msg.playbackRate;
            root.vuA = Number(msg.vuA || 0);
            root.vuB = Number(msg.vuB || 0);
            root.vuL = Number(msg.vuL || 0);
            root.vuR = Number(msg.vuR || 0);
            root.statusUpdated(posMs, durMs, idx, root.inTransition, root.transitionProgress);
            const nextStart = (typeof msg.nextMixStartSec === "number" && msg.nextMixStartSec >= 0)
                ? msg.nextMixStartSec * 1000 : -1;
            const nextDur = (typeof msg.nextMixDurationSec === "number" && msg.nextMixDurationSec > 0)
                ? msg.nextMixDurationSec * 1000 : 0;
            const nextBypass = Boolean(msg.nextMixBypass);
            if (nextStart < 0 || nextBypass) {
                root.nextMixStartMs = nextStart;
                root.nextMixBypass = nextBypass;
                root.nextMixDurationMs = nextDur;
            } else {
                root.nextMixBypass = nextBypass;
                root.nextMixDurationMs = nextDur;
                root.nextMixStartMs = nextStart;
            }
        } else if (ev === "transitionState") {
            root.inTransition = !!msg.active;
            root.transitionProgress = Number(msg.progress || 0);
            root.activeTransitionPreset = msg.active ? String(msg.presetName || "auto") : "";
            root.activeFromId = msg.active ? String(msg.fromVideoId || "") : "";
            root.activeToId = msg.active ? String(msg.toVideoId || "") : "";
            if (msg.active) {
                root.incomingPositionMs = 0;
                root.byHand = msg.presetName === "by_hand";
                root.handWaiting = false;
            } else {
                root._handOver();
            }
        } else if (ev === "liveState") {
            root.liveDecks = msg.decks;
            root.liveTempoScale = Number(msg.tempoScale);
        } else if (ev === "trackChanged") {
            const idx = root._rowOf(msg);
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
        } else if (ev === "error") {
            root.playbackError(String(msg.detail || msg.error || "mix_error"));
        }
    }

    function disconnectBackend(): void {
        root.loadingTrack = false;
        root._handOver();
        if (root.active) {
            root.active = false;
            root.inTransition = false;
            root.playbackError("mix_daemon_exited");
        }
    }

    function setRepeatOne(enabled: bool): void {
        if (root.active) root.backend.request({ op: "repeatOne", value: enabled }, null);
    }

    function _sendLive(patch): void {
        if (root.backend.daemonReady) root.backend.request(Object.assign({ op: "setLiveControl" }, patch), null);
    }

    function setLiveControl(patch): void {
        if (!patch || typeof patch !== "object") return;
        if (patch.resetAll) {
            root.liveDecks = [root.neutralDeck, root.neutralDeck];
            root.liveTempoScale = 1.0;
            root._sendLive(patch);
            return;
        }
        if (patch.tempoScale !== undefined) root.liveTempoScale = Math.max(0.92, Math.min(1.08, Number(patch.tempoScale)));
        const limits = { eqLow: [0, 1.45], eqMid: [0, 1.45], eqHigh: [0, 1.45], filter: [-1, 1], fxAmount: [0, 1] };
        const change = {};
        for (const key in limits)
            if (patch[key] !== undefined) change[key] = Math.max(limits[key][0], Math.min(limits[key][1], Number(patch[key])));
        if (patch.fxPad !== undefined) change.fxPad = String(patch.fxPad || "none");
        const target = root.liveTarget;
        root.liveDecks = root.liveDecks.map((d, i) => target === "both" || target === "ab"[i] ? Object.assign({}, d, change) : d);
        root._sendLive(Object.assign({}, patch, change, target === "both" ? {} : { deck: target }));
    }

    function setFader(value: real): void {
        if (!root.active || root.inTransition && !root.byHand) return;
        const next = Math.max(0, Math.min(1, value));
        if (!root.inTransition && !root.handWaiting) {
            if (next <= 0) return;
            root.handWaiting = true;
            root.backend.request({ op: "triggerMixNow", presetName: "by_hand" }, res => {
                if (res.ok && res.data?.ok) return;
                root.handWaiting = false;
                root.liveFader = 0;
                root.handDone();
                MusicStore.toast(Translation.tr("The next song is not ready to mix yet"), "info", "info", "", null);
            });
        }
        root.liveFader = next;
        root._sendLive({ fader: next });
    }

    function handBack(): void {
        root._handOver();
        root.backend.request({ op: "handBack" }, null);
    }

    function _handOver(): void {
        const was = root.byHand || root.handWaiting;
        root.byHand = root.handWaiting = false;
        root.liveFader = 0;
        if (was) root.handDone();
    }

    function resetLiveControls(): void {
        root.setLiveControl({ resetAll: true });
    }

    function triggerMixNow(presetOverride: string): void {
        if (!root.active) {
            MusicStore.toast(Translation.tr("Turn Mix on and play a playlist first"), "graphic_eq", "info", "", null);
            return;
        }
        root.backend.request({ op: "triggerMixNow", presetName: presetOverride || null }, res => {
            if (res.ok && res.data?.ok) {
                MusicStore.toast(
                    Translation.tr("Mixing on the next bar"),
                    "graphic_eq",
                    "success",
                    "",
                    null
                );
            } else {
                MusicStore.toast(Translation.tr("The next song is not ready to mix yet"), "info", "info", "", null);
            }
        });
    }
    // ── Dual-Deck Playback Bridge ────────────────────────────────────────────

    function playMixedCollection(playlistId: string, tracks, startIndex: int, startMs: real, paused: bool, cb): void {
        if (!root.backend.available) {
            root.backend.notifyUnavailable();
            if (cb) cb({ ok: false, error: "mixer_dependencies_missing" });
            return;
        }
        if (!Array.isArray(tracks) || tracks.length === 0) {
            if (cb) cb({ ok: false, error: "empty_tracks" });
            return;
        }
        const st = root.playlists.stateOf(playlistId);
        const payloadTracks = tracks.map(t => ({
            uid: String(t?.uid || ""),
            videoId: String(t?.videoId || ""),
            title: String(t?.title || ""),
            duration: Number(t?.duration || (Number(t?.durationMs || 0) / 1000) || 0),
            localPath: t?.localPath || t?.path || ""
        })).filter(t => t.videoId.length > 0);

        root.preview.stop();
        root.cancelPrepare();
        // What plays goes on until the new song is ready.
        const keep = root.active;
        const session = ++root.playbackSession;
        root.loadingTrack = true;
        root.active = true;
        root.activePlaylistId = playlistId;
        root.inTransition = false;
        root.nextMixStartMs = -1;
        root.nextMixDurationMs = 0;
        root.nextMixBypass = false;
        root.playbackRate = root.liveTempoScale;
        root.backend.request({ op: "volume", value: MusicStore.volume }, null);
        root.backend.request({ op: "muted", value: MusicStore.muted }, null);
        root.backend.request({ op: "normalize", value: MusicStore.normalize }, null);
        root._handOver();
        root.liveDecks.forEach((d, i) => root.backend.request(
            Object.assign({ op: "setLiveControl", tempoScale: root.liveTempoScale }, d, { deck: "ab"[i] }), null));
        root.backend.request({
            op: "playQueue", session: session, keep: keep,
            startSec: Math.max(0, startMs / 1000), paused: paused,
            repeatOne: MusicPlayer.repeatMode === "one" || MusicStore.sleepAtTrackEnd,
            playlistId: playlistId,
            tracks: payloadTracks,
            startIndex: Math.max(0, Math.min(payloadTracks.length - 1, startIndex)),
            transitions: st.transitions || []
        }, res => {
            if (session !== root.playbackSession) return;
            root.loadingTrack = false;
            if (!res.ok) {
                root.active = false;
                if (String(res.error || "").indexOf("mixer_dependencies_missing") === 0) {
                    root.backend.available = false;
                    root.backend.notifyUnavailable();
                }
            }
            if (cb) cb(res);
        });
    }

    function pausePlayback(): void {
        if (root.active || root.preview.playing) root.backend.request({ op: "pause" }, null);
    }

    function resumePlayback(): void {
        if (root.active) root.backend.request({ op: "resume" }, null);
    }

    function stopPlayback(): void {
        const playing = root.active;
        root.cancelPrepare();
        ++root.playbackSession;
        root.loadingTrack = false;
        root.active = false;
        root.activePlaylistId = "";
        root.inTransition = false;
        root.activeTransitionPreset = "";
        root.nextMixStartMs = -1;
        root.nextMixDurationMs = 0;
        root.nextMixBypass = false;
        root.preview.reset();
        root.playbackRate = 1.0;
        root.vuA = root.vuB = root.vuL = root.vuR = 0;
        if (root.backend.daemonReady || (playing && root.backend.daemon.running)) root.backend.request({ op: "stop" }, null);
    }

    function seekPlayback(ms: real, cb): void {
        if (root.active) root.backend.request({ op: "seek", value: Math.max(0, ms / 1000.0) }, cb || null);
        else if (cb) cb({ ok: false, error: "not_active" });
    }

    function syncQueue(tracks, currentIndex: int): void {
        if (!root.active || root.loadingTrack || !Array.isArray(tracks) || tracks.length === 0) return;
        const payloadTracks = tracks.map(t => ({
            uid: String(t?.uid || ""),
            videoId: String(t?.videoId || ""),
            title: String(t?.title || ""),
            duration: Number(t?.duration || (Number(t?.durationMs || 0) / 1000) || 0),
            localPath: String(t?.localPath || t?.path || "")
        })).filter(t => t.videoId.length > 0);
        if (payloadTracks.length === 0) return;
        const st = root.activePlaylistId ? root.playlists.stateOf(root.activePlaylistId) : null;
        root.backend.request({
            op: "updateQueue",
            tracks: payloadTracks,
            currentIndex: Math.max(0, Math.min(payloadTracks.length - 1, currentIndex)),
            transitions: st?.transitions || []
        }, null);
    }

    function setVolume(v: real): void {
        if (root.backend.daemonReady) root.backend.request({ op: "volume", value: Math.max(0, Math.min(1, v)) }, null);
    }

    function setMuted(m: bool): void {
        if (root.backend.daemonReady) root.backend.request({ op: "muted", value: Boolean(m) }, null);
    }
}
