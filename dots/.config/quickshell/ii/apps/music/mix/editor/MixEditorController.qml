pragma ComponentBehavior: Bound
import QtQml
import qs.music
import "../../MusicMixLogic.js" as MixLogic

// Headless state and command controller for the transition editor.
// Holds view state (tool, zoom, selection, popovers) and wraps MixEditorSession.
QtObject {
    id: root

    property var session: MusicMix.editor

    // View & interaction state
    property string tool: "waves"            // waves | volume | eq | filter | fx
    property string eqBand: "low"            // low | mid | high
    property int fxSlotA: 0                  // 0 | 1
    property int fxSlotB: 0                  // 0 | 1
    property string curveTarget: "both"      // A | B | both
    property string snapId: "1/4"            // 1bar | 1/2 | 1/4 | 1/8 | 1/16 | 1/32 | free
    property string segmentMode: "smooth"    // smooth | linear | step
    property int rangeStartBar: 1
    property int rangeEndBar: 8
    property bool alternatePhase: true
    property real zoom: 1.0                  // 1.0 .. 16.0
    property real scrollFrac: 0.0            // 0.0 .. (1 - 1/zoom)
    property var hoveredNode: null           // { deck: "A"|"B", index: int } | null
    property var grabbedNode: null           // { deck: "A"|"B", index: int } | null
    property bool helpOpen: false
    property bool expanded: false
    property string bpmCardDeck: ""          // "" | "A" | "B"
    property bool confirmDiscardOpen: false
    property int draftVersion: 0
    property string _initialDraftJson: ""
    property bool dirty: false

    // Session pass-throughs
    readonly property bool opened: Boolean(root.session?.opened)
    readonly property bool loading: Boolean(root.session?.loading)
    readonly property bool saving: Boolean(root.session?.saving)
    readonly property string loadError: String(root.session?.loadError || "")
    readonly property var draft: root.session?.draft || null
    readonly property var analysisA: root.session?.analysisA || null
    readonly property var analysisB: root.session?.analysisB || null
    readonly property var fromTrack: root.session?.fromTrack || null
    readonly property var toTrack: root.session?.toTrack || null
    readonly property var autoInfo: root.session?.autoInfo || ({})
    readonly property var catalog: root.session?.catalog || null
    readonly property bool canUndo: Boolean(root.session?.canUndo)
    readonly property bool canRedo: Boolean(root.session?.canRedo)

    readonly property real baseBpmA: Number(root.session?.baseBpmA || 120)
    readonly property real baseBpmB: Number(root.session?.baseBpmB || 120)
    readonly property real speedA: Number(root.session?.speedA || 1.0)
    readonly property real speedB: Number(root.session?.speedB || 1.0)
    readonly property real bpmA: Number(root.session?.bpmA || 120)
    readonly property real bpmB: Number(root.session?.bpmB || 120)
    readonly property real durA: Math.max(1.0, Number(root.session?.durA || 180))
    readonly property real durB: Math.max(1.0, Number(root.session?.durB || 180))

    // Draft projections
    readonly property int bars: Number(root.draft?.bars ?? 8)
    readonly property real outCueSec: Number(root.draft?.out_start_sec ?? root.draft?.outCueSec ?? 0)
    readonly property real inCueSec: Number(root.draft?.in_start_sec ?? root.draft?.inCueSec ?? 0)
    readonly property string beatmatchMode: String(root.draft?.beatmatch_mode || (root.draft?.beatmatch === false ? "off" : "ramp"))
    readonly property real loopABeats: Number(root.draft?.loop_a_beats || 0)
    readonly property real loopBBeats: Number(root.draft?.loop_b_beats || 0)
    readonly property real softEntryBeats: Number(root.draft?.soft_entry_beats || 0)
    readonly property string presetName: String(root.draft?.preset_name || root.draft?.presetName || "auto")
    readonly property string volumePreset: String(root.draft?.volume_preset || "custom")
    readonly property string eqPreset: String(root.draft?.eq_preset || "custom")
    readonly property string filterPreset: String(root.draft?.filter_preset || "custom")
    readonly property bool isNoMix: MixLogic.isNoMix(root.draft)
    readonly property bool isHardCut: !root.isNoMix && (root.bars === 0 || root.draft?.mode === "none" || root.presetName === "no_transition")
    readonly property bool isFullRange: root.bars <= 0 || (root.rangeStartBar <= 1 && root.rangeEndBar >= root.bars)

    // Preview pass-throughs
    readonly property bool previewPlaying: Boolean(MusicMix.preview.playing)
    readonly property bool previewBusy: Boolean(MusicMix.preview.busy)
    readonly property string previewPhase: String(MusicMix.preview.phase || "preroll")
    readonly property real previewTimeline: Number(MusicMix.preview.timeline || 0)
    readonly property real previewPrerollSec: Number(MusicMix.preview.prerollSec || 0)
    readonly property real previewPostrollSec: Number(MusicMix.preview.postrollSec || 0)

    // Timing & alignment
    readonly property real beatSecA: 60.0 / Math.max(40.0, root.bpmA)
    readonly property real beatSecB: 60.0 / Math.max(40.0, root.bpmB)
    readonly property real windowSecA: Math.max(0.5, (root.bars > 0 ? root.bars : 2) * 4.0 * root.beatSecA)
    // How much of B plays during the mix: its own bars, counted in half or double time when
    // that is how the engine matches it, or the length of the mix when the two are not synced.
    readonly property var tempoMatch: MixLogic.effectiveBpmMatch(root.bpmA * root.speedA, root.bpmB * root.speedB)
    readonly property bool tempoSynced: root.beatmatchMode !== "off" && root.bars > 0
        && Math.max(tempoMatch.a, tempoMatch.b) / Math.min(tempoMatch.a, tempoMatch.b) - 1 <= 0.15
    readonly property real windowSecB: root.tempoSynced
        ? Math.max(0.5, root.bars * 240.0 * root.speedB / root.tempoMatch.b)
        : root.windowSecA * root.speedB / root.speedA
    readonly property int alignmentErrorMs: root._computeAlignmentErrorMs()
    readonly property bool beatsAligned: Math.abs(root.alignmentErrorMs) <= 12
    readonly property var harmony: MixLogic.harmonyInfo(root.analysisA?.camelot || root.fromTrack?.camelot || "", root.analysisB?.camelot || root.toTrack?.camelot || "")
    readonly property var bpmDiff: MixLogic.bpmDiffInfo(root.bpmA, root.bpmB)

    // Kicks: where they land in each song, on the timeline of the mix, and how far apart.
    readonly property var _kicksA: MixLogic.kickTimes(root.analysisA)
    readonly property var _kicksB: MixLogic.kickTimes(root.analysisB)
    readonly property var kickPlacesA: root.bars > 0 ? MixLogic.kickPlaces(root._kicksA, root.outCueSec, root.windowSecA, root.loopABeats * root.beatSecA, -1, 1) : []
    readonly property var kickPlacesB: root.bars > 0 ? MixLogic.kickPlaces(root._kicksB, root.inCueSec, root.windowSecB, root.loopBBeats * root.beatSecB, 0, 2) : []
    readonly property var kickOffset: MixLogic.kickOffset(root.kickPlacesA, root.kickPlacesB, root.windowSecA, root.beatSecA)
    readonly property bool kicksTogether: Boolean(root.kickOffset) && Math.abs(root.kickOffset.ms) <= 12 && root.kickOffset.steady
    readonly property bool canAlignKicks: Boolean(root.kickOffset) && !root.kicksTogether && root.kickOffset.steady
    function alignKicks(): void {
        if (root.canAlignKicks) root.setCue(false, root.inCueSec + root.kickOffset.ms / 1000 * root.windowSecB / root.windowSecA, true, true);
    }

    readonly property bool _targetA: root.curveTarget === "A" || root.curveTarget === "both"
    readonly property bool _targetB: root.curveTarget === "B" || root.curveTarget === "both"

    signal curvesChanged()
    signal waveChanged()
    signal slotsChanged()
    signal viewChanged()
    signal closeRequested()

    readonly property Connections _sessionConn: Connections {
        target: root.session
        function onRefreshed(wave, slots): void {
            if (root._initialDraftJson === "" && root.draft) {
                root._initialDraftJson = root._draftSignature(root.draft);
                root.dirty = false;
                root.rangeStartBar = 1;
                root.rangeEndBar = Math.max(1, root.bars || 1);
            } else {
                root.dirty = root.draft ? (root._draftSignature(root.draft) !== root._initialDraftJson) : false;
            }
            root._clampRange();
            root._syncSegmentModeFromDraft();
            ++root.draftVersion;
            if (wave) root.waveChanged();
            if (slots) root.slotsChanged();
            root.curvesChanged();
        }
        function onOpenedChanged(): void {
            if (!root.opened) {
                root._initialDraftJson = "";
                root.dirty = false;
                root.helpOpen = false;
                root.bpmCardDeck = "";
                root.confirmDiscardOpen = false;
                root.expanded = false;
                root.hoveredNode = null;
                root.grabbedNode = null;
                root.zoom = 1.0;
                root.scrollFrac = 0.0;
            }
        }
    }

    function _draftSignature(d): string {
        if (!d) return "";
        try { return JSON.stringify(d); } catch (_) { return ""; }
    }

    function _clampRange(): void {
        const maxB = Math.max(1, root.bars || 1);
        const s = Math.max(1, Math.min(maxB, root.rangeStartBar));
        const e = Math.max(s, Math.min(maxB, root.rangeEndBar));
        if (s !== root.rangeStartBar) root.rangeStartBar = s;
        if (e !== root.rangeEndBar) root.rangeEndBar = e;
    }

    function _syncSegmentModeFromDraft(): void {
        // What the curve being edited is made of; one of several kinds keeps the last choice.
        const key = root.activeCurveKey(root.curveTarget !== "B");
        const pts = root.curvePointsFor(key);
        const kinds = new Set(pts.slice(0, -1).map(p => String(p[2] || root.curveInterpFor(key)).replace("cosine", "smooth")));
        const m = kinds.size === 1 ? [...kinds][0] : "";
        if (m === "linear" || m === "step" || m === "smooth") root.segmentMode = m;
    }

    function _computeAlignmentErrorMs(): int {
        const beats = root.analysisA?.beats;
        if (!Array.isArray(beats) || beats.length === 0) return 0;
        let best = 1e9;
        for (let i = 0; i < beats.length; i++) {
            const d = Number(beats[i]) - root.outCueSec;
            if (Math.abs(d) < Math.abs(best)) best = d;
        }
        return Math.abs(best) > 2 ? 0 : Math.round(best * 1000);
    }

    function markClean(): void {
        root._initialDraftJson = root._draftSignature(root.draft);
        root.dirty = false;
    }

    // View controls
    function setTool(id: string): void {
        if (["waves", "volume", "eq", "filter", "fx"].indexOf(id) < 0) return;
        if (root.tool === id) return;
        root.tool = id;
        root._syncSegmentModeFromDraft();
        root.hoveredNode = null;
        root.grabbedNode = null;
        root.viewChanged();
        root.curvesChanged();
    }

    function setEqBand(band: string): void {
        if (["low", "mid", "high"].indexOf(band) < 0) return;
        if (root.eqBand === band) return;
        root.eqBand = band;
        root.hoveredNode = null;
        root.curvesChanged();
    }

    function setFxSlot(deck: string, slot: int): void {
        const s = slot === 1 ? 1 : 0;
        if (deck === "A") root.fxSlotA = s;
        else if (deck === "B") root.fxSlotB = s;
        else { root.fxSlotA = s; root.fxSlotB = s; }
        root.hoveredNode = null;
        root.curvesChanged();
    }

    function activeFxSlot(isDeckA: bool): int {
        return isDeckA ? root.fxSlotA : root.fxSlotB;
    }

    function fxMeta(isDeckA: bool, slot: int): var {
        const key = (isDeckA ? "fx_a" : "fx_b") + (slot === 1 ? "_2" : "");
        const m = root.draft?.[key];
        return (m && typeof m === "object") ? m : { type: "none", subdivision: 0.75 };
    }

    function setCurveTarget(target: string): void {
        if (["A", "B", "both"].indexOf(target) < 0) return;
        if (root.curveTarget === target) return;
        root.curveTarget = target;
        root.hoveredNode = null;
        root.curvesChanged();
    }

    function setSnapId(id: string): void {
        for (let i = 0; i < MixLogic.SNAP_OPTIONS.length; i++) {
            if (MixLogic.SNAP_OPTIONS[i].id === id) {
                root.snapId = id;
                root.viewChanged();
                return;
            }
        }
    }

    function snapBeats(): real {
        for (let i = 0; i < MixLogic.SNAP_OPTIONS.length; i++) {
            if (MixLogic.SNAP_OPTIONS[i].id === root.snapId) return MixLogic.SNAP_OPTIONS[i].beats;
        }
        return 1.0;
    }

    function setRange(startBar: int, endBar: int): void {
        const maxB = Math.max(1, root.bars || 1);
        const s = Math.max(1, Math.min(maxB, Math.min(startBar, endBar)));
        const e = Math.max(s, Math.min(maxB, Math.max(startBar, endBar)));
        if (s === root.rangeStartBar && e === root.rangeEndBar) return;
        root.rangeStartBar = s;
        root.rangeEndBar = e;
        root.viewChanged();
    }

    function resetRange(): void {
        root.rangeStartBar = 1;
        root.rangeEndBar = Math.max(1, root.bars || 1);
        root.viewChanged();
    }

    function setAlternatePhase(on: bool): void {
        if (root.alternatePhase === on) return;
        root.alternatePhase = on;
        root.viewChanged();
    }

    // Zoom & scroll (anchored at normalized viewport x in 0..1)
    function setZoom(nextZoom: real, anchorFrac: real): void {
        const oldZ = root.zoom;
        const z = Math.max(1.0, Math.min(16.0, Number(nextZoom) || 1.0));
        if (Math.abs(z - oldZ) < 0.001) return;
        const af = Math.max(0.0, Math.min(1.0, anchorFrac === undefined ? 0.5 : anchorFrac));
        const contentPos = root.scrollFrac + af / oldZ;
        const maxScroll = Math.max(0.0, 1.0 - 1.0 / z);
        root.zoom = Math.round(z * 100) / 100;
        root.scrollFrac = Math.max(0.0, Math.min(maxScroll, contentPos - af / root.zoom));
        root.viewChanged();
    }

    function zoomBy(factor: real, anchorFrac: real): void {
        root.setZoom(root.zoom * factor, anchorFrac);
    }

    function setScroll(frac: real): void {
        const maxScroll = Math.max(0.0, 1.0 - 1.0 / root.zoom);
        const f = Math.max(0.0, Math.min(maxScroll, Number(frac) || 0.0));
        if (Math.abs(f - root.scrollFrac) < 0.0001) return;
        root.scrollFrac = f;
        root.viewChanged();
    }

    function resetZoom(): void {
        root.zoom = 1.0;
        root.scrollFrac = 0.0;
        root.viewChanged();
    }

    // Overlays
    function setExpanded(on: bool): void { root.expanded = Boolean(on); root.viewChanged(); }
    function toggleExpanded(): void { root.setExpanded(!root.expanded); }
    function setHelpOpen(on: bool): void { root.helpOpen = Boolean(on); root.viewChanged(); }
    function toggleHelp(): void { root.setHelpOpen(!root.helpOpen); }
    function openBpmCard(deck: string): void {
        root.bpmCardDeck = (root.bpmCardDeck === deck) ? "" : (deck === "A" || deck === "B" ? deck : "");
        root.viewChanged();
    }
    function closeBpmCard(): void { if (root.bpmCardDeck !== "") { root.bpmCardDeck = ""; root.viewChanged(); } }

    // Transition parameters
    function setBars(n: int): void {
        if (!root.draft) return;
        const clamped = MixLogic.clampBars(n, root.bpmA, root.bpmB);
        const wasOff = root.isHardCut || root.isNoMix;
        if (clamped === root.bars && !wasOff) return;
        const patch = { bars: clamped };
        if (clamped === 0) {
            patch.mode = "none";
            patch.preset_name = "no_transition";
            patch.presetName = "no_transition";
        } else if (wasOff) {
            // A hard cut has no curves worth keeping: start again from a plain fade.
            Object.assign(patch, MixLogic.deepClone(root.catalog?.patches?.fade || {}), { bars: clamped });
            patch.mode = "custom";
            patch.preset_name = "custom";
            patch.presetName = "custom";
            patch.bypass = false;
            // A was playing to its end: step back so the whole overlap has sound.
            const durA = Number(root.analysisA?.duration || root.fromTrack?.durationSeconds || 0);
            if (durA > 0) {
                const latest = Math.max(0, durA - clamped * 4.0 * root.beatSecA);
                if (root.outCueSec > latest) {
                    patch.out_start_sec = root.snapCue(latest, true, false);
                    patch.outCueSec = patch.out_start_sec;
                }
            }
        }
        root.session.patch(patch, true, true);
        root.rangeStartBar = 1;
        root.rangeEndBar = Math.max(1, clamped);
    }

    function setBeatmatchMode(mode: string): void {
        if (!root.draft) return;
        root.session.patch({ beatmatch_mode: mode, beatmatch: mode !== "off" }, true, true);
    }

    function setLoop(isDeckA: bool, beats: real): void {
        if (!root.draft) return;
        const changes = {};
        changes[isDeckA ? "loop_a_beats" : "loop_b_beats"] = Number(beats) || 0;
        root.session.patch(changes, true, true);
    }

    function setSoftEntry(beats: real): void {
        if (!root.draft) return;
        root.session.patch({ soft_entry_beats: Number(beats) || 0 }, true, false);
    }

    function setSpeed(isDeckA: bool, speed: real): void {
        if (!root.draft) return;
        const s = Math.round(Math.max(0.75, Math.min(1.30, Number(speed) || 1.0)) * 1000) / 1000;
        const changes = isDeckA
            ? { speed_override_a: s, speedA: s }
            : { speed_override_b: s, speedB: s };
        root.session.patch(changes, true, true);
    }

    function nudgeSpeed(isDeckA: bool, delta: real): void {
        root.setSpeed(isDeckA, (isDeckA ? root.speedA : root.speedB) + delta);
    }

    function overrideBpm(deck: string, bpm: real): void {
        root.session.overrideBpm(deck, bpm);
    }

    function snapCue(rawSec: real, isDeckA: bool, freeDrag: bool): real {
        const analysis = isDeckA ? root.analysisA : root.analysisB;
        const dur = isDeckA ? root.durA : root.durB;
        const minIn = (!isDeckA && root.bars > 0) ? -Math.max(0.0, (root.bars * 4.0 - 1.0) * root.beatSecB) : 0.0;
        let sec = Math.max(isDeckA ? 0.0 : minIn, Math.min(Math.max(0.0, dur - 0.5), Number(rawSec) || 0));
        if (freeDrag || root.snapId === "free") return Math.round(sec * 1000) / 1000;
        const sb = root.snapBeats();
        const bSec = isDeckA ? root.beatSecA : root.beatSecB;
        const step = sb > 0 ? sb * bSec : bSec;
        const beats = analysis?.beats;
        if (Array.isArray(beats) && beats.length > 0 && sec >= 0) {
            let best = sec;
            let bestDist = step * 0.45;
            for (let i = 0; i < beats.length; i++) {
                const bt = Number(beats[i]);
                const d = Math.abs(bt - sec);
                if (d < bestDist) { bestDist = d; best = bt; }
            }
            return Math.round(best * 1000) / 1000;
        }
        return Math.round(Math.round(sec / step) * step * 1000) / 1000;
    }

    function setCue(isDeckA: bool, sec: real, freeDrag: bool, recordUndo: bool): void {
        if (!root.draft) return;
        const next = root.snapCue(sec, isDeckA, Boolean(freeDrag));
        const key = isDeckA ? "out_start_sec" : "in_start_sec";
        const alias = isDeckA ? "outCueSec" : "inCueSec";
        const changes = {};
        changes[key] = next;
        changes[alias] = next;
        root.session.patch(changes, recordUndo !== false, true);
    }

    function nudgeCue(isDeckA: bool, dir: int, fineQuarterBeat: bool): void {
        if (!root.draft) return;
        const bSec = isDeckA ? root.beatSecA : root.beatSecB;
        const step = fineQuarterBeat ? (bSec * 0.25) : (bSec * 4.0);
        const cur = isDeckA ? root.outCueSec : root.inCueSec;
        root.setCue(isDeckA, cur + (dir >= 0 ? step : -step), true, true);
    }

    // Presets & FX
    function applyPreset(presetId: string): void {
        root.session.applyPreset(presetId);
    }

    function resetToAuto(): void {
        root.session.applyPreset("auto");
    }

    function applySubpreset(kind: string, subId: string): void {
        root.session.applySubpreset(kind, subId);
    }

    function applyFxType(isDeckA: bool, fxType: string, slot: int): void {
        root.session.applyFxType(isDeckA, fxType, (slot === 1 ? 2 : 1));
    }

    function removeFxSlot(isDeckA: bool, slot: int): void {
        root.applyFxType(isDeckA, "none", slot);
        if (isDeckA && root.fxSlotA === 1 && slot === 1) root.fxSlotA = 0;
        if (!isDeckA && root.fxSlotB === 1 && slot === 1) root.fxSlotB = 0;
    }

    // Curve helpers
    function activeCurveKey(isDeckA: bool): string {
        if (root.tool === "eq") return (isDeckA ? "a_" : "b_") + root.eqBand;
        if (root.tool === "filter") return isDeckA ? "filter_a" : "filter_b";
        if (root.tool === "fx") {
            const slot = isDeckA ? root.fxSlotA : root.fxSlotB;
            return (isDeckA ? "fx_a" : "fx_b") + (slot === 1 ? "_2" : "");
        }
        return isDeckA ? "vol_a" : "vol_b";
    }

    function curvePointsFor(key: string): var {
        const pts = root.draft?.curves?.[key];
        if (Array.isArray(pts) && pts.length >= 2) return pts;
        if (key.indexOf("fx_") === 0) return [[0.0, 0.0], [1.0, 0.0]];
        if (key.indexOf("vol_") === 0) return [[0.0, 1.0], [1.0, 1.0]];
        return [[0.0, 0.5], [1.0, 0.5]];
    }

    function activeCurvePoints(isDeckA: bool): var {
        return root.curvePointsFor(root.activeCurveKey(isDeckA));
    }

    // Nodes that don't say how they go on: the engine reads vol_interp for the volume only.
    function curveInterpFor(key: string): string {
        return key.indexOf("vol_") === 0 ? String(root.draft?.curves?.vol_interp || "smooth") : "smooth";
    }

    function activeCurveDefaultInterp(): string {
        return root.curveInterpFor(root.activeCurveKey(true));
    }

    function snapStepT(): real {
        const totalBeats = Math.max(1.0, (root.bars || 4) * 4.0);
        const sb = root.snapBeats();
        return sb > 0 ? (sb / totalBeats) : 0.0;
    }

    function snapT(rawT: real): real {
        const t = Math.max(0.0, Math.min(1.0, Number(rawT) || 0));
        const step = root.snapStepT();
        if (step <= 0) return Math.round(t * 10000) / 10000;
        return Math.max(0.0, Math.min(1.0, Math.round(Math.round(t / step) * step * 10000) / 10000));
    }

    function _commitCurvePoints(isDeckA: bool, pts, recordUndo: bool): void {
        if (!root.draft) return;
        const curves = Object.assign({}, root.draft.curves);
        curves[root.activeCurveKey(isDeckA)] = pts;
        const changes = { mode: "custom", preset_name: "custom", presetName: "custom", curves: curves };
        if (root.tool === "volume") changes.volume_preset = "custom";
        else if (root.tool === "eq") changes.eq_preset = "custom";
        else if (root.tool === "filter") changes.filter_preset = "custom";
        root.session.patch(changes, recordUndo, false);
    }

    function insertPoint(isDeckA: bool, rawT: real, rawY: real): int {
        if (!root.draft || root.bars <= 0) return -1;
        const pts = MixLogic.deepClone(root.activeCurvePoints(isDeckA));
        const t = root.snapT(rawT);
        const y = Math.round(Math.max(0.0, Math.min(1.0, Number(rawY))) * 1000) / 1000;
        pts.push([t, y, root.segmentMode]);
        const sorted = MixLogic.sortCurveStable(pts, root.tool === "fx" ? 0.0 : 0.5);
        root._commitCurvePoints(isDeckA, sorted, true);
        for (let i = 0; i < sorted.length; i++) {
            if (Math.abs(sorted[i][0] - t) < 1e-4 && Math.abs(sorted[i][1] - y) < 1e-3) return i;
        }
        return -1;
    }

    // Two nodes may share a moment, which makes a cut straight up or down: a node stops at its
    // neighbour, and without a grid it is pulled there from `magnet` away.
    function movePoint(isDeckA: bool, idx: int, rawT: real, rawY: real, recordUndo: bool, freeDrag: bool, magnet: real): void {
        if (!root.draft) return;
        const pts = MixLogic.deepClone(root.activeCurvePoints(isDeckA));
        if (idx < 0 || idx >= pts.length) return;
        let t = (idx === 0) ? 0.0 : ((idx === pts.length - 1) ? 1.0 : (freeDrag ? Math.max(0.001, Math.min(0.999, Number(rawT))) : root.snapT(rawT)));
        let y = Math.max(0.0, Math.min(1.0, Number(rawY)));
        if (!freeDrag && (root.tool === "eq" || root.tool === "filter") && Math.abs(y - 0.5) < 0.04) y = 0.5;
        if (idx > 0 && idx < pts.length - 1) {
            const before = Number(pts[idx - 1][0]), after = Number(pts[idx + 1][0]);
            if (!freeDrag && root.snapStepT() <= 0 && magnet > 0) {
                if (t - before < magnet && t - before <= after - t) t = before;
                else if (after - t < magnet) t = after;
            }
            t = Math.max(before, Math.min(after, t));
        }
        pts[idx][0] = Math.round(t * 10000) / 10000;
        pts[idx][1] = Math.round(y * 1000) / 1000;
        root._commitCurvePoints(isDeckA, pts, recordUndo);
    }

    function deletePoint(isDeckA: bool, idx: int): bool {
        if (!root.draft) return false;
        const pts = MixLogic.deepClone(root.activeCurvePoints(isDeckA));
        if (pts.length <= 2 || idx <= 0 || idx >= pts.length - 1) return false;
        pts.splice(idx, 1);
        root._commitCurvePoints(isDeckA, pts, true);
        return true;
    }

    function setSegmentModeAll(newMode: string): void {
        if (!root.draft || ["smooth", "linear", "step"].indexOf(newMode) < 0) return;
        root.segmentMode = newMode;
        const curves = Object.assign({}, root.draft.curves);
        if (root.tool === "volume") curves.vol_interp = newMode;
        const apply = key => {
            const pts = MixLogic.deepClone(root.curvePointsFor(key));
            for (let i = 0; i < pts.length; i++) pts[i] = [pts[i][0], pts[i][1], newMode];
            curves[key] = pts;
        };
        if (root._targetA) apply(root.activeCurveKey(true));
        if (root._targetB) apply(root.activeCurveKey(false));
        root.session.patch({ mode: "custom", preset_name: "custom", presetName: "custom", curves: curves }, true, false);
    }

    function applyGenerator(genKind: string): void {
        if (!root.draft || root.bars <= 0) return;
        const kind = root.tool === "volume" ? "vol" : root.tool;
        const sb = root.snapBeats();
        const defI = root.activeCurveDefaultInterp();
        const r0 = root.rangeStartBar;
        const r1 = root.rangeEndBar;
        const run = isA => {
            const inv = !isA && root.alternatePhase;
            const cur = root.activeCurvePoints(isA);
            if (genKind === "gate") return MixLogic.generateGateChopper(root.bars, sb, isA, kind, r0, r1, cur, defI, inv);
            if (genKind === "wave") return MixLogic.generateWaveZigZag(root.bars, sb, kind, isA, r0, r1, cur, defI, inv);
            return MixLogic.generateVolumePump(root.bars, sb, isA, kind, r0, r1, cur, defI, inv);
        };
        const curves = Object.assign({}, root.draft.curves);
        if (root._targetA) curves[root.activeCurveKey(true)] = run(true);
        if (root._targetB) curves[root.activeCurveKey(false)] = run(false);
        root.session.patch({ mode: "custom", preset_name: "custom", presetName: "custom", curves: curves }, true, false);
    }

    function clearActiveCurve(): void {
        if (!root.draft) return;
        const kind = root.tool === "volume" ? "vol" : root.tool;
        const curves = Object.assign({}, root.draft.curves);
        if (root._targetA) curves[root.activeCurveKey(true)] = MixLogic.cleanCurvePoints(kind, true);
        if (root._targetB) curves[root.activeCurveKey(false)] = MixLogic.cleanCurvePoints(kind, false);
        root.session.patch({ mode: "custom", preset_name: "custom", presetName: "custom", curves: curves }, true, false);
    }

    function applyDjFilterValue(yVal: real, recordUndo: bool): void {
        if (!root.draft || root.tool !== "filter") return;
        const curves = Object.assign({}, root.draft.curves);
        if (root._targetA) curves.filter_a = MixLogic.applyDjFilterLevel(root.bars, yVal, root.rangeStartBar, root.rangeEndBar, root.curvePointsFor("filter_a"), root.activeCurveDefaultInterp());
        if (root._targetB) curves.filter_b = MixLogic.applyDjFilterLevel(root.bars, yVal, root.rangeStartBar, root.rangeEndBar, root.curvePointsFor("filter_b"), root.activeCurveDefaultInterp());
        root.session.patch({ mode: "custom", preset_name: "custom", presetName: "custom", filter_preset: "custom", curves: curves }, recordUndo, false);
    }

    function applyDjFilterSweep(sweepKind: string): void {
        if (!root.draft || root.tool !== "filter") return;
        const curves = Object.assign({}, root.draft.curves);
        if (root._targetA) curves.filter_a = MixLogic.generateDjFilterSweep(root.bars, sweepKind, true, root.rangeStartBar, root.rangeEndBar, root.curvePointsFor("filter_a"), root.activeCurveDefaultInterp());
        if (root._targetB) curves.filter_b = MixLogic.generateDjFilterSweep(root.bars, sweepKind, false, root.rangeStartBar, root.rangeEndBar, root.curvePointsFor("filter_b"), root.activeCurveDefaultInterp());
        root.session.patch({ mode: "custom", preset_name: "custom", presetName: "custom", filter_preset: "custom", curves: curves }, true, false);
    }

    // Preview, history & lifecycle
    function togglePreview(): void {
        if (root.previewPlaying) MusicMix.preview.stop();
        else MusicMix.previewDraft(null);
    }

    function stopPreview(): void {
        MusicMix.preview.stop();
    }

    function seekPreview(timelineT: real, immediate: bool): void {
        MusicMix.preview.seek(timelineT, Boolean(immediate));
    }

    function pushUndo(): void { root.session.pushUndoSnapshot(); }
    function undo(): void { root.session.undo(); }
    function redo(): void { root.session.redo(); }

    // The answer may come after the editor closed, when nothing here can be called any more.
    readonly property var life: ({ over: false })
    Component.onDestruction: life.over = true
    function save(cb): void {
        const life = root.life;
        root.session.save(res => {
            if (life.over) return;
            if (res?.ok) root.markClean();
            if (cb) cb(res);
        });
    }

    function requestClose(): void {
        if (root.dirty) {
            root.confirmDiscardOpen = true;
            return;
        }
        root.discardAndClose();
    }

    function discardAndClose(): void {
        root.confirmDiscardOpen = false;
        root.closeRequested();
        root.session.close();
    }

    function cancelDiscard(): void {
        root.confirmDiscardOpen = false;
    }

    function handleEscape(): void {
        if (root.confirmDiscardOpen) { root.confirmDiscardOpen = false; return; }
        if (root.bpmCardDeck !== "") { root.bpmCardDeck = ""; root.viewChanged(); return; }
        if (root.helpOpen) { root.helpOpen = false; root.viewChanged(); return; }
        if (root.expanded) { root.expanded = false; root.viewChanged(); return; }
        root.requestClose();
    }
}
