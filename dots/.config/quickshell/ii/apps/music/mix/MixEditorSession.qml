pragma ComponentBehavior: Bound
import QtQml
import "../MusicMixLogic.js" as MixLogic

QtObject {
    id: root
    required property var backend
    required property var playlists
    required property var preview
    required property var analysis

    property var session: null
    readonly property bool opened: session !== null
    readonly property string playlistId: session?.playlistId || ""
    readonly property var fromTrack: session?.fromTrack || null
    readonly property var toTrack: session?.toTrack || null
    property bool loading: false
    property bool saving: false
    property string loadError: ""
    property var analysisA: null
    property var analysisB: null
    property var draft: null
    property var autoInfo: ({})
    property int revision: 0
    property int bpmRequestA: 0
    property int bpmRequestB: 0
    readonly property var catalog: backend.catalog
    signal refreshed(bool wave, bool slots)

    // Undo / Redo history stacks (encapsulated inside editor session)
    property var undoStack: []
    property var redoStack: []
    readonly property bool canUndo: undoStack.length > 0
    readonly property bool canRedo: redoStack.length > 0
    readonly property real baseBpmA: Number(analysisA?.bpm || 120)
    readonly property real baseBpmB: Number(analysisB?.bpm || 120)
    readonly property real speedA: Number(draft?.speed_override_a ?? draft?.speedA ?? 1.0)
    readonly property real speedB: Number(draft?.speed_override_b ?? draft?.speedB ?? 1.0)
    readonly property real bpmA: baseBpmA * speedA
    readonly property real bpmB: baseBpmB * speedB
    readonly property real durA: Math.max(1.0, Number(analysisA?.duration || 180))
    readonly property real durB: Math.max(1.0, Number(analysisB?.duration || 180))

    function open(request): void {
        root.close();
        root.loading = true;
        root.session = request;
        root.load(false);
    }

    function close(): void {
        ++root.revision;
        ++root.bpmRequestA;
        ++root.bpmRequestB;
        root.preview.stop();
        root.session = null;
        root.loading = root.saving = false;
        root.loadError = "";
        root.analysisA = root.analysisB = root.draft = null;
        root.autoInfo = {};
        root.undoStack = [];
        root.redoStack = [];
    }

    function load(reset): void {
        if (!root.opened || root.saving) return;
        const ticket = ++root.revision;
        const a = root.fromTrack;
        const b = root.toTrack;
        root.backend.request({
            op: "getTransitionData", fromVideoId: a.videoId, toVideoId: b.videoId,
            fromLocal: a.localPath || "", toLocal: b.localPath || "",
            transition: reset ? null : root.session.transition,
            points: 96
        }, res => {
            if (ticket !== root.revision) return;
            root.loading = false;
            if (!res.ok || !res.data?.transition || !root.catalog?.patches) {
                root.loadError = res.error || "invalid_transition_data";
                return;
            }
            if (reset) root.pushUndoSnapshot();
            root.loadError = "";
            root.analysisA = res.data.analysisA;
            root.analysisB = res.data.analysisB;
            root.autoInfo = res.data.autoInfo || {};
            root.replaceDraft(res.data.transition, true, true);
        });
    }

    function replaceDraft(next, wave, slots): void {
        ++root.revision;
        root.draft = root._syncAliases(next);
        root.preview.update(root.draft);
        root.refreshed(wave, slots);
    }

    function patch(changes, recordUndo, waveChanged): void {
        if (!root.draft || root.saving) return;
        if (recordUndo !== false) root.pushUndoSnapshot();
        // A manual cue, loop or length must survive the next Auto recalculation.
        const manual = root.draft.mode === "auto" ? { mode: "custom", preset_name: "custom" } : {};
        root.replaceDraft(Object.assign({}, root.draft, manual, changes), !!waveChanged, false);
    }

    function applyPreset(name: string): void {
        if (!root.draft || root.saving) return;
        if (name === "auto") { root.load(true); return; }
        const patch = root.catalog.patches[name];
        if (!patch) return;
        root.pushUndoSnapshot();
        // Macro patches deliberately omit track IDs, cue points and speed overrides.
        root.replaceDraft(Object.assign({}, root.draft, MixLogic.deepClone(patch)), true, true);
    }

    function applySubpreset(kind: string, name: string): void {
        if (!root.draft || root.saving) return;
        const banks = { volume: root.catalog.volume_subpresets,
                        eq: root.catalog.equalizers, filter: root.catalog.filter_subpresets };
        const keys = { volume: ["vol_a", "vol_b"],
                       eq: ["a_low", "a_mid", "a_high", "b_low", "b_mid", "b_high"],
                       filter: ["filter_a", "filter_b"] };
        if (!banks[kind]) return;
        const changes = { mode: "custom", preset_name: "custom" };
        changes[kind + "_preset"] = name;
        if (name !== "custom") {
            const preset = banks[kind][name];
            if (!preset) return;
            const curves = Object.assign({}, root.draft.curves);
            for (const key of keys[kind]) curves[key] = MixLogic.deepClone(preset[key]);
            if (kind === "volume") curves.vol_interp = preset.interp || "smooth";
            if (kind === "filter" && name === "noise_out_end" && root.draft.fx_a?.type === "none") {
                changes.fx_a = { type: name, subdivision: 0.75 };
                curves.fx_a = MixLogic.defaultFxCurve(name, true);
            }
            changes.curves = curves;
        }
        root.patch(changes, true, false);
    }

    function applyFxType(isDeckA: bool, fxType: string, slot: int): void {
        if (!root.draft || root.saving) return;
        const useSlot2 = (slot === 2);
        const key = (isDeckA ? "fx_a" : "fx_b") + (useSlot2 ? "_2" : "");
        const prevType = String((root.draft[key] && root.draft[key].type) || "none");
        const curMeta = {
            type: fxType,
            subdivision: MixLogic.fxDefaultSubdiv(fxType)
        };
        const curves = MixLogic.deepClone(root.draft.curves);
        if (fxType === "none") {
            curves[key] = [[0.0, 0.0], [1.0, 0.0]];
        } else if (prevType !== fxType) {
            curves[key] = MixLogic.defaultFxCurve(fxType, isDeckA);
        }
        const changes = { mode: "custom", preset_name: "custom", curves: curves };
        changes[key] = curMeta;
        root.patch(changes, true, false);
    }

    function overrideBpm(deck: string, bpm: real): void {
        const isA = deck === "A";
        const track = isA ? root.fromTrack : root.toTrack;
        if (!track || !root.draft) return;
        const ticket = isA ? ++root.bpmRequestA : ++root.bpmRequestB;
        root.analysis.overrideTrackBpm(track.videoId, track.localPath || "", bpm, res => {
            if (ticket !== (isA ? root.bpmRequestA : root.bpmRequestB) || !res.ok || !res.data?.analysis) return;
            if (isA) root.analysisA = res.data.analysis;
            else root.analysisB = res.data.analysis;
            root.preview.update(root.draft);
            root.refreshed(true, false);
        });
    }

    function save(cb): void {
        if (!root.draft || root.saving) return;
        const session = root.session;
        ++root.revision; // Ignore a pending auto reset while the draft is being saved.
        root.saving = true;
        root.playlists.saveTransition(root.playlistId, root.draft, res => {
            if (root.session !== session) return;
            root.saving = false;
            if (res.ok) root.close();
            if (cb) cb(res);
        });
    }

    function _syncAliases(tr): var {
        const out = Object.assign({}, tr);
        out.schema_version = 2;
        out.from_track_id = String(out.from_track_id || out.fromVideoId || root.fromTrack?.videoId || "");
        out.to_track_id = String(out.to_track_id || out.toVideoId || root.toTrack?.videoId || "");
        out.fromVideoId = out.from_track_id;
        out.toVideoId = out.to_track_id;
        out.bars = MixLogic.clampBars(out.bars, root.bpmA, root.bpmB);
        const bSecB = 60.0 / Math.max(40.0, root.baseBpmB * Number(out.speed_override_b ?? out.speedB ?? 1));
        const minIn = out.bars > 0 ? -Math.max(0.0, (out.bars * 4.0 - 1.0) * bSecB) : 0.0;
        const oSec = Math.max(0.0, Math.min(Math.max(0.0, root.durA - 0.5), Number(out.out_start_sec ?? out.outCueSec ?? 0)));
        const iSec = Math.max(minIn, Math.min(Math.max(0.0, root.durB - 0.5), Number(out.in_start_sec ?? out.inCueSec ?? 0)));
        out.out_start_sec = Math.round(oSec * 1000) / 1000;
        out.in_start_sec = Math.round(iSec * 1000) / 1000;
        out.outCueSec = out.out_start_sec;
        out.inCueSec = out.in_start_sec;
        out.preset_name = String(out.preset_name || out.presetName || "auto");
        out.presetName = out.preset_name;
        out.beatmatch_mode = String(out.beatmatch_mode || (out.beatmatch === false ? "off" : "ramp"));
        out.beatmatch = out.beatmatch_mode !== "off";
        out.speed_override_a = Math.round(Math.max(0.75, Math.min(1.30, Number(out.speed_override_a ?? out.speedA ?? 1.0))) * 1000) / 1000;
        out.speed_override_b = Math.round(Math.max(0.75, Math.min(1.30, Number(out.speed_override_b ?? out.speedB ?? 1.0))) * 1000) / 1000;
        out.speedA = out.speed_override_a;
        out.speedB = out.speed_override_b;
        out.loop_a_beats = Number(out.loop_a_beats || 0);
        out.loop_b_beats = Number(out.loop_b_beats || 0);
        const rawSoft = Number(out.soft_entry_beats ?? 0.0);
        out.soft_entry_beats = [0.0, 0.25, 0.5, 1.0, 2.0].indexOf(rawSoft) >= 0 ? rawSoft : 0.0;
        out.bypass = MixLogic.isNoMix(out);
        if (out.bypass) {
            out.mode = "bypass";
            out.preset_name = "no_mix";
            out.presetName = "no_mix";
            out.bars = 0;
            out.beatmatch_mode = "off";
            out.beatmatch = false;
            out.soft_entry_beats = 0.0;
        }
        if (!out.fx_a || typeof out.fx_a !== "object") out.fx_a = { type: typeof out.fx_a === "string" ? out.fx_a : "none", subdivision: MixLogic.fxDefaultSubdiv(out.fx_a) };
        if (!out.fx_b || typeof out.fx_b !== "object") out.fx_b = { type: typeof out.fx_b === "string" ? out.fx_b : "none", subdivision: MixLogic.fxDefaultSubdiv(out.fx_b) };
        if (!out.fx_a_2 || typeof out.fx_a_2 !== "object") out.fx_a_2 = { type: typeof out.fx_a_2 === "string" ? out.fx_a_2 : "none", subdivision: MixLogic.fxDefaultSubdiv(out.fx_a_2) };
        if (!out.fx_b_2 || typeof out.fx_b_2 !== "object") out.fx_b_2 = { type: typeof out.fx_b_2 === "string" ? out.fx_b_2 : "none", subdivision: MixLogic.fxDefaultSubdiv(out.fx_b_2) };
        if (!out.curves || typeof out.curves !== "object") {
            out.curves = MixLogic.deepClone(root.catalog.patches.club_overlap.curves);
        }
        if (!Array.isArray(out.curves.fx_a_2)) {
            out.curves.fx_a_2 = MixLogic.defaultFxCurve(out.fx_a_2.type, true);
        }
        if (!Array.isArray(out.curves.fx_b_2)) {
            out.curves.fx_b_2 = MixLogic.defaultFxCurve(out.fx_b_2.type, false);
        }
        return out;
    }

    function pushUndoSnapshot(): void {
        if (!root.draft || root.saving) return;
        const stack = root.undoStack.slice();
        stack.push(MixLogic.deepClone(root.draft));
        if (stack.length > 50) stack.shift();
        root.undoStack = stack;
        root.redoStack = [];
    }

    function undo(): void {
        if (root.undoStack.length === 0 || !root.draft || root.saving) return;
        const u = root.undoStack.slice();
        const prev = u.pop();
        const r = root.redoStack.slice();
        r.push(MixLogic.deepClone(root.draft));
        root.undoStack = u;
        root.redoStack = r;
        root.replaceDraft(prev, true, true);
    }

    function redo(): void {
        if (root.redoStack.length === 0 || !root.draft || root.saving) return;
        const r = root.redoStack.slice();
        const nxt = r.pop();
        const u = root.undoStack.slice();
        u.push(MixLogic.deepClone(root.draft));
        root.undoStack = u;
        root.redoStack = r;
        root.replaceDraft(nxt, true, true);
    }
}
