pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.music
import "../MusicMixLogic.js" as MixLogic

// Phase 5 Visual Dual-Waveform Transition Editor (Spotify Mix 2026 Pro, Material 3 / Matugen).
// Strict 3-layer rendering architecture (zero 60 FPS background repaints, zero MultiEffect/OpacityMask):
//   Layer 1 (waveBgCanvas)     : Static 3-band RGB waveforms (25% dimmed outside window) + Beatgrid + Bar numbers
//   Layer 2 (curveLayerCanvas) : Lightweight automation curves (100% active / 25% inactive), Y=0.5 center dashed line & nodes
//   Layer 3 (playheadLine)     : Pure QML Rectangle moving smoothly by x at 60 FPS with zero Canvas repaints!
Item {
    id: root
    anchors.fill: parent
    focus: true

    readonly property var req: MusicMix.editorRequest
    readonly property string playlistId: String(req?.playlistId || "")
    readonly property var fromTrack: req?.fromTrack || null
    readonly property var toTrack: req?.toTrack || null

    property bool loading: true
    property string loadError: ""
    property var analysisA: null
    property var analysisB: null
    property var draft: null
    property var autoInfo: ({ resolvedPreset: "club_overlap", recommendedBars: 8 })
    property bool previewBusy: false
    property bool shiftHeld: false
    property bool isFullscreen: false
    property bool helpOpen: false
    property real waveZoom: 1.0
    readonly property var zoomLevels: [1.0, 1.5, 2.0, 3.0, 4.0]

    // Spotify Mix matte dark palette (single reserved accent = MusicStyle.colPrimary)
    readonly property color colBgCard: "#121212"
    readonly property color colSurface1: "#181818"
    readonly property color colSurface2: "#222222"
    readonly property color colSurfaceHover: "#2A2A2A"
    readonly property color colStageBg: "#0D0E10"
    readonly property color colHairline: Qt.rgba(1, 1, 1, 0.08)
    readonly property color colHairlineStrong: Qt.rgba(1, 1, 1, 0.14)
    readonly property color colTextPrimary: "#F4F5F7"
    readonly property color colTextMuted: "#9A9FA8"
    readonly property color colTextSubtle: "#6E737D"

    // "cue" | "vol" | "eq" | "filter" | "fx"
    property string canvasTool: "cue"
    // "low" | "mid" | "high" (active band when canvasTool === "eq")
    property string activeEqBand: "low"
    // Independent active FX slot (1 | 2) per deck when canvasTool === "fx", plus optional slot-2 row reveal
    property int activeFxSlotA: 1
    property int activeFxSlotB: 1
    property bool fxSlot2OpenA: false
    property bool fxSlot2OpenB: false
    readonly property bool hasFx2A: String(draft?.fx_a_2?.type || "none") !== "none"
    readonly property bool hasFx2B: String(draft?.fx_b_2?.type || "none") !== "none"
    // Target deck for pattern generators ("A" | "B" | "both"); defaults to last interacted deck ("A" initially)
    property string lastSelectedDeck: "A"
    property string curveTarget: "A"
    property bool curveTargetExplicit: false
    // Snap ID from MixLogic.SNAP_OPTIONS ("1bar" | "1/2" | "1/4" | "1/8" | "1/16" | "1/32" | "free")
    property string snapId: "1/4"
    // Segment interpolation for newly inserted / dragged segments ("smooth" | "linear" | "step")
    property string segmentMode: "smooth"
    // Range selector for quick pattern generators (Todo vs Bar X -> Y)
    property bool genRangeAll: true
    property int genStartBar: 1
    property int genEndBar: 8
    // 180-deg counter-phase alternation for Track B in curve generators (A sounds / B ducks <-> A ducks / B sounds)
    property bool alternatePhaseB: true
    // Vertical magnet guide line while dragging a node with Snap != Libre
    property real snapGuideT: -1.0
    property int snapGuideDeck: 0
    // Live Spanish helper hint (hovering controls overrides active tool hint)
    property string hoverHint: ""
    // "" | "A" | "B"
    property string editingBpmDeck: ""
    readonly property real minNodeGap: 0.0005

    // Undo / Redo history stacks (encapsulated inside editor session)
    property var undoStack: []
    property var redoStack: []
    readonly property bool canUndo: undoStack.length > 0
    readonly property bool canRedo: redoStack.length > 0

    // Hover highlight for curve nodes (does NOT touch waveBgCanvas!)
    property int hoveredDeck: 0   // 0 = none, 1 = A, 2 = B
    property int hoveredNode: -1

    readonly property real baseBpmA: Number(analysisA?.bpm || 120)
    readonly property real baseBpmB: Number(analysisB?.bpm || 120)
    readonly property real speedA: Number(draft?.speed_override_a ?? draft?.speedA ?? 1.0)
    readonly property real speedB: Number(draft?.speed_override_b ?? draft?.speedB ?? 1.0)
    readonly property real bpmA: baseBpmA * speedA
    readonly property real bpmB: baseBpmB * speedB
    readonly property real durA: Math.max(1.0, Number(analysisA?.duration || 180))
    readonly property real durB: Math.max(1.0, Number(analysisB?.duration || 180))
    readonly property int bars: Number(draft?.bars ?? 8)
    readonly property string beatmatchMode: String(draft?.beatmatch_mode || (draft?.beatmatch === false ? "off" : "ramp"))
    readonly property bool beatmatchOn: beatmatchMode !== "off"
    readonly property real beatSecA: 60.0 / Math.max(40.0, bpmA)
    readonly property real beatSecB: 60.0 / Math.max(40.0, bpmB)
    readonly property real barSecA: beatSecA * 4.0
    readonly property real barSecB: beatSecB * 4.0
    readonly property real transSecA: Math.max(0.0, bars * barSecA)
    readonly property real transSecB: Math.max(0.0, bars * barSecB)
    // Extended cue bounds: Deck A up to durA - 0.5s (tail silence if beyond EOF);
    // Deck B supports negative delay down to -(T_sec - 1 beat) so 0:00 can start inside the transition!
    readonly property real maxOutCueSec: Math.max(0.0, durA - 0.5)
    readonly property real minInCueSec: bars > 0 ? -Math.max(0.0, transSecB - beatSecB) : 0.0
    readonly property real maxInCueSec: Math.max(0.0, durB - 0.5)
    readonly property real outCueSec: Number(draft?.out_start_sec ?? draft?.outCueSec ?? 0)
    readonly property real inCueSec: Number(draft?.in_start_sec ?? draft?.inCueSec ?? 0)
    readonly property real softEntryBeats: Number(draft?.soft_entry_beats ?? 0.0)
    readonly property string modeStr: String(draft?.mode || "auto")
    readonly property bool isNoMix: MixLogic.isNoMix(root.draft)
    readonly property bool isCustom: modeStr === "custom" && !isNoMix
    readonly property bool isNoTransition: !isNoMix && (modeStr === "none" || bars === 0)
    readonly property string activePreset: String(draft?.preset_name || draft?.presetName || "auto")

    onBarsChanged: {
        const b = Math.max(1, root.bars);
        if (root.genStartBar > b) root.genStartBar = b;
        if (root.genEndBar > b) root.genEndBar = b;
        if (root.genEndBar < root.genStartBar) root.genEndBar = root.genStartBar;
    }

    // Project beat timestamps into normalized transition coordinates [0..1], accounting for Beat Loop repetition!
    function projectedWindowBeats(beatsArr, cueSec: real, winSec: real, loopBeats: real, isA: bool): var {
        if (!beatsArr || beatsArr.length === 0 || winSec <= 0.05 || root.bars <= 0) return [];
        const totalBeats = root.bars * 4.0;
        const loopFrac = (loopBeats > 0) ? (loopBeats / totalBeats) : 0.0;
        const loopSec = winSec * loopFrac;
        const startDt = (!isA && cueSec < 0.0) ? Math.min(winSec, -cueSec) : 0.0;
        let out = [];
        if (loopSec > 0.01 && startDt < winSec) {
            const capStart = cueSec + startDt;
            const capEnd = capStart + loopSec;
            let localOffsets = [];
            for (let i = 0; i < beatsArr.length; i++) {
                const bt = beatsArr[i];
                if (bt >= capStart - 0.008 && bt < capEnd - 0.004) {
                    localOffsets.push(Math.max(0.0, bt - capStart));
                }
            }
            const activeWin = winSec - startDt;
            const reps = Math.min(256, Math.ceil(activeWin / loopSec));
            for (let r = 0; r < reps; r++) {
                for (let m = 0; m < localOffsets.length; m++) {
                    const dt = startDt + r * loopSec + localOffsets[m];
                    if (dt <= winSec + 0.01) out.push({ nt: dt / winSec, srcTime: capStart + localOffsets[m] });
                }
            }
            return out;
        }
        for (let i = 0; i < beatsArr.length; i++) {
            const nt = (beatsArr[i] - cueSec) / winSec;
            if (nt >= -0.05 && nt <= 1.05) out.push({ nt: nt, srcTime: beatsArr[i] });
        }
        return out;
    }

    // Real-time kick/beat alignment error in ms between Deck A & Deck B inside the transition window
    readonly property real beatAlignErrorMs: {
        if (!root.analysisA || !root.analysisB || root.bars <= 0) return -1;
        const bA = root.analysisA.beats || [];
        const bB = root.analysisB.beats || [];
        if (bA.length === 0 || bB.length === 0) return -1;
        const winA = Math.max(0.5, root.transSecA);
        const winB = root.beatmatchOn ? Math.max(0.5, root.transSecB) : winA;
        const loopA = Number(root.draft?.loop_a_beats || 0);
        const loopB = Number(root.draft?.loop_b_beats || 0);
        const pA = root.projectedWindowBeats(bA, root.outCueSec, winA, loopA, true);
        const pB = root.projectedWindowBeats(bB, root.inCueSec, winB, loopB, false);
        let tA = [];
        for (let i = 0; i < pA.length; i++) if (pA[i].nt >= -0.02 && pA[i].nt <= 1.02) tA.push(pA[i].nt);
        let tB = [];
        for (let j = 0; j < pB.length; j++) if (pB[j].nt >= -0.02 && pB[j].nt <= 1.02) tB.push(pB[j].nt);
        if (tA.length === 0 || tB.length === 0) return -1;
        let errSum = 0.0;
        let cnt = 0;
        for (let k = 0; k < tA.length; k++) {
            let best = 1.0;
            for (let m = 0; m < tB.length; m++) {
                const d = Math.abs(tA[k] - tB[m]);
                if (d < best) best = d;
            }
            errSum += best * winA * 1000.0;
            cnt++;
        }
        return cnt > 0 ? Math.round(errSum / cnt) : -1;
    }

    readonly property string activeToolDescription: {
        if (root.hoverHint.length > 0) return root.hoverHint;
        if (root.canvasTool === "vol") return Translation.tr("Volumen: dibujá subidas, cortes o bloques rítmicos independientes en Pista A y Pista B.");
        if (root.canvasTool === "eq") return Translation.tr("EQ 3 Bandas (%1): línea central = neutro (0 dB), abajo corta hasta silencio (-∞ dB), arriba realza (+6 dB).").arg(root.activeEqBand.toUpperCase());
        if (root.canvasTool === "filter") return Translation.tr("Filtro Bipolar: línea central = sin filtro, abajo = pasa-bajos (LPF grave), arriba = pasa-altos (HPF agudo).");
        if (root.canvasTool === "fx") return Translation.tr("Efectos Send FX: la curva controla la cantidad de Reverb, Eco, Delay, Noise, Sube y Baja o FX DJ en cada pista.");
        return Translation.tr("Mover onda: arrastrá las ondas o usá < > para alinear bombos (Pista B admite retraso negativo; Pista A admite cola hasta el final).");
    }

    function formatCueTime(sec: real): string {
        const v = Number(sec || 0);
        if (v < -0.05) return "-" + MusicStyle.formatTime(Math.abs(v) * 1000);
        return MusicStyle.formatTime(Math.max(0, v) * 1000);
    }

    readonly property int camelotDist: MixLogic.camelotDistance(analysisA?.camelot, analysisB?.camelot)
    readonly property string harmonicBadge: MixLogic.harmonicCompatibilityLabel(analysisA?.camelot, analysisB?.camelot)

    readonly property real snapBeats: {
        for (let i = 0; i < MixLogic.SNAP_OPTIONS.length; i++) {
            if (MixLogic.SNAP_OPTIONS[i].id === root.snapId) return MixLogic.SNAP_OPTIONS[i].beats;
        }
        return 1.0;
    }

    // Existing curve palette + Matugen primary/tertiary hierarchy (never changes app theme!)
    readonly property color colVolCurve: "#5AC8FA"
    readonly property color colEqCurve: "#F5C242"
    readonly property color colFilterCurve: "#F279E8"
    readonly property color colFxSendCurve: MusicStyle.colPrimary
    readonly property color colFxSendCurve2: "#FF7A59"
    readonly property color colPlayhead: "#1ED760"
    function deckToolColor(isDeckA: bool): color {
        if (root.canvasTool === "vol") return root.colVolCurve;
        if (root.canvasTool === "eq") return root.colEqCurve;
        if (root.canvasTool === "filter") return root.colFilterCurve;
        if (root.canvasTool === "fx") {
            const slot = isDeckA ? root.activeFxSlotA : root.activeFxSlotB;
            const has2 = isDeckA ? root.hasFx2A : root.hasFx2B;
            return (slot === 2 && has2) ? root.colFxSendCurve2 : root.colFxSendCurve;
        }
        return MusicStyle.colPrimary;
    }
    readonly property color activeToolColor: canvasTool === "vol" ? colVolCurve
        : canvasTool === "eq" ? colEqCurve
        : canvasTool === "filter" ? colFilterCurve
        : canvasTool === "fx" ? deckToolColor(curveTarget !== "B")
        : MusicStyle.colPrimary

    // Live Bar X.Y / N counter for Loop Preview (strictly derived from continuous previewTimelineT)
    readonly property string liveBarCounter: {
        if (!MusicMix.previewPlaying) return "";
        if (root.isNoMix) return Translation.tr("Sin mix");
        const n = Math.max(1, root.bars);
        if (MusicMix.previewPhase === "preroll") {
            const rem = Math.max(0.0, -MusicMix.previewTimelineT * n);
            return "Pre -" + rem.toFixed(1) + " / " + n;
        }
        if (MusicMix.previewPhase === "transition") {
            const bFloat = Math.max(0.0, Math.min(n, MusicMix.previewTimelineT * n));
            const barNum = Math.min(n, Math.floor(bFloat) + 1);
            const beatNum = Math.min(4, Math.floor((bFloat - Math.floor(bFloat)) * 4) + 1);
            return "Bar " + barNum + "." + beatNum + " / " + n;
        }
        return "Post · B";
    }

    // Clean matte popup dropdown menu (Spotify-inspired dark surface, scrollable for long FX lists)
    component MixOptionMenu: Menu {
        id: optMenu
        property var options: []
        property var selectedId: ""
        signal picked(var optionId)

        padding: 6
        width: 304
        height: Math.min(implicitHeight, 380)
        background: Rectangle {
            implicitWidth: 304
            radius: 12
            color: "#1C1C1E"
            border.width: 1
            border.color: root.colHairlineStrong
        }
        Repeater {
            model: optMenu.options
            delegate: MenuItem {
                id: mi
                required property var modelData
                readonly property bool current: String(optMenu.selectedId) === String(modelData.id)
                implicitHeight: 32
                onTriggered: optMenu.picked(modelData.id)
                background: Rectangle {
                    radius: 8
                    color: mi.highlighted
                        ? "#2A2A2E"
                        : (mi.current ? Qt.rgba(1, 1, 1, 0.07) : "transparent")
                }
                contentItem: RowLayout {
                    spacing: 8
                    MusicIcon {
                        symbol: mi.current ? "check" : "radio_button_unchecked"
                        size: 14
                        opacity: mi.current ? 1.0 : 0.25
                        color: mi.current ? MusicStyle.colPrimary : root.colTextSubtle
                    }
                    MusicText {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: mi.modelData.label
                        color: mi.current ? "#FFFFFF" : "#D6DAE2"
                        font.pixelSize: 12
                        font.weight: mi.current ? Font.Bold : Font.Medium
                    }
                }
            }
        }
    }

    Component.onCompleted: {
        if (MusicSelection.dragging) MusicSelection.endDrag(false);
        loadData();
    }

    function markDeckInteracted(deck: string): void {
        const d = (deck === "B") ? "B" : "A";
        root.lastSelectedDeck = d;
        if (!root.curveTargetExplicit) root.curveTarget = d;
    }

    function selectCurveTarget(target: string): void {
        if (target !== "A" && target !== "B" && target !== "both") return;
        root.curveTarget = target;
        root.curveTargetExplicit = true;
        if (target === "A" || target === "B") root.lastSelectedDeck = target;
        root.repaintCurves();
    }

    function resetPointerInteraction(): void {
        root.hoveredDeck = 0;
        root.hoveredNode = -1;
        root.snapGuideT = -1.0;
        root.snapGuideDeck = 0;
        if (typeof deckAPointer !== "undefined") deckAPointer.cancelActiveDrag();
        if (typeof deckBPointer !== "undefined") deckBPointer.cancelActiveDrag();
    }

    function nudgeWaveCue(isDeckA: bool, direction: int, fineQuarterBeat: bool): void {
        // direction: -1 moves waveform left (later audio enters -> cue + step); +1 moves waveform right (cue - step)
        if (root.loading || !root.draft) return;
        root.markDeckInteracted(isDeckA ? "A" : "B");
        const bpm = Math.max(40.0, isDeckA ? root.bpmA : root.bpmB);
        const beatSec = 60.0 / bpm;
        const stepSec = beatSec * (fineQuarterBeat ? 0.25 : 1.0);
        const curCue = isDeckA ? root.outCueSec : root.inCueSec;
        const minCue = isDeckA ? 0.0 : root.minInCueSec;
        const maxCue = isDeckA ? root.maxOutCueSec : root.maxInCueSec;
        const nextCue = Math.round(Math.max(minCue, Math.min(maxCue, curCue - direction * stepSec)) * 1000) / 1000;
        if (isDeckA) root.applyDraftPatch({ out_start_sec: nextCue }, true, true);
        else root.applyDraftPatch({ in_start_sec: nextCue }, true, true);
    }

    // ── Targeted Repaint Helpers (Strictly Decoupled Layers!) ────────────────
    function repaintWaveBg(): void {
        waveBgCanvas.requestPaint();
        minimapCanvas.requestPaint();
        if (typeof beatAlignCanvas !== "undefined") beatAlignCanvas.requestPaint();
    }

    function repaintCurves(): void {
        curveLayerCanvas.requestPaint();
    }

    function _syncAliases(tr): var {
        const out = Object.assign({}, tr);
        out.schema_version = 2;
        out.from_track_id = String(out.from_track_id || out.fromVideoId || root.fromTrack?.videoId || "");
        out.to_track_id = String(out.to_track_id || out.toVideoId || root.toTrack?.videoId || "");
        out.fromVideoId = out.from_track_id;
        out.toVideoId = out.to_track_id;
        out.bars = MixLogic.clampBars(out.bars, root.bpmA, root.bpmB);
        const bSecB = 60.0 / Math.max(40.0, root.bpmB);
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
            out.curves = MixLogic.buildMacroPatch("club_overlap").curves;
        }
        if (!Array.isArray(out.curves.fx_a_2)) {
            out.curves.fx_a_2 = MixLogic.defaultFxCurve(out.fx_a_2.type, true);
        }
        if (!Array.isArray(out.curves.fx_b_2)) {
            out.curves.fx_b_2 = MixLogic.defaultFxCurve(out.fx_b_2.type, false);
        }
        return out;
    }

    function syncFxSlot2UiState(): void {
        const onA = String(root.draft?.fx_a_2?.type || "none") !== "none";
        const onB = String(root.draft?.fx_b_2?.type || "none") !== "none";
        root.fxSlot2OpenA = onA;
        root.fxSlot2OpenB = onB;
        if (!onA) root.activeFxSlotA = 1;
        if (!onB) root.activeFxSlotB = 1;
    }

    function pushUndoSnapshot(): void {
        if (!root.draft) return;
        const stack = root.undoStack.slice();
        stack.push(MixLogic.deepClone(root.draft));
        if (stack.length > 50) stack.shift();
        root.undoStack = stack;
        root.redoStack = [];
    }

    function undo(): void {
        if (root.undoStack.length === 0 || !root.draft) return;
        const u = root.undoStack.slice();
        const prev = u.pop();
        const r = root.redoStack.slice();
        r.push(MixLogic.deepClone(root.draft));
        root.undoStack = u;
        root.redoStack = r;
        root.draft = root._syncAliases(prev);
        root.syncFxSlot2UiState();
        root.repaintWaveBg();
        root.repaintCurves();
        if (MusicMix.previewPlaying) MusicMix.updatePreview(root.draft);
    }

    function redo(): void {
        if (root.redoStack.length === 0 || !root.draft) return;
        const r = root.redoStack.slice();
        const nxt = r.pop();
        const u = root.undoStack.slice();
        u.push(MixLogic.deepClone(root.draft));
        root.undoStack = u;
        root.redoStack = r;
        root.draft = root._syncAliases(nxt);
        root.syncFxSlot2UiState();
        root.repaintWaveBg();
        root.repaintCurves();
        if (MusicMix.previewPlaying) MusicMix.updatePreview(root.draft);
    }

    function loadData(): void {
        if (!fromTrack || !toTrack) {
            root.loading = false;
            root.loadError = Translation.tr("No se encontraron las pistas de esta transición");
            return;
        }
        root.loading = true;
        root.loadError = "";
        root.undoStack = [];
        root.redoStack = [];
        MusicMix.fetchTransitionData(fromTrack, toTrack, req?.transition || null, res => {
            if (!root) return;
            root.loading = false;
            if (!res || !res.ok || !res.data) {
                root.loadError = res?.error || Translation.tr("No se pudo analizar el audio de las pistas");
                return;
            }
            const d = res.data;
            root.analysisA = d.analysisA;
            root.analysisB = d.analysisB;
            root.autoInfo = d.autoInfo || { resolvedPreset: "club_overlap", recommendedBars: 8 };
            root.draft = root._syncAliases(d.transition);
            root.syncFxSlot2UiState();
            root.repaintWaveBg();
            root.repaintCurves();
        });
    }

    function resetToAuto(): void {
        if (!fromTrack || !toTrack) return;
        root.pushUndoSnapshot();
        MusicMix.fetchTransitionData(fromTrack, toTrack, null, res => {
            if (!root) return;
            if (res && res.ok && res.data && res.data.transition) {
                root.autoInfo = res.data.autoInfo || root.autoInfo;
                root.draft = root._syncAliases(res.data.transition);
                root.syncFxSlot2UiState();
                root.canvasTool = "cue";
                root.repaintWaveBg();
                root.repaintCurves();
                if (MusicMix.previewPlaying) MusicMix.updatePreview(root.draft);
                MusicStore.toast(Translation.tr("Transición restablecida a Auto"), "auto_awesome", "info", "", null);
            }
        });
    }

    function applyDraftPatch(patch, recordUndo, waveChanged): void {
        if (!root.draft) return;
        if (recordUndo !== false) root.pushUndoSnapshot();
        const next = root._syncAliases(Object.assign({}, root.draft, patch));
        root.draft = next;
        if (waveChanged) root.repaintWaveBg();
        root.repaintCurves();
        if (MusicMix.previewPlaying) MusicMix.updatePreview(next);
    }

    function applyMacroPreset(presetId: string): void {
        if (!root.draft) return;
        if (presetId === "auto") {
            root.resetToAuto();
            return;
        }
        root.pushUndoSnapshot();
        const macro = MixLogic.buildMacroPatch(presetId);
        // Preserve manual cues and speed overrides while applying macro curves & bars!
        const next = root._syncAliases(Object.assign({}, root.draft, macro, {
            out_start_sec: root.outCueSec,
            in_start_sec: root.inCueSec,
            speed_override_a: root.speedA,
            speed_override_b: root.speedB
        }));
        root.draft = next;
        root.syncFxSlot2UiState();
        root.canvasTool = "cue";
        root.repaintWaveBg();
        root.repaintCurves();
        if (MusicMix.previewPlaying) MusicMix.updatePreview(next);
    }

    function applyVolumeSubpreset(subId: string): void {
        if (!root.draft) return;
        if (subId === "custom") {
            root.resetPointerInteraction();
            root.canvasTool = "vol";
            root.applyDraftPatch({ mode: "custom", preset_name: "custom", volume_preset: "custom" }, true, false);
            return;
        }
        if (!MixLogic.VOLUME_SUBPRESETS[subId]) return;
        root.pushUndoSnapshot();
        const sp = MixLogic.VOLUME_SUBPRESETS[subId];
        const curves = MixLogic.deepClone(root.draft.curves);
        curves.vol_a = MixLogic.deepClone(sp.vol_a);
        curves.vol_b = MixLogic.deepClone(sp.vol_b);
        curves.vol_interp = sp.interp || "smooth";
        root.applyDraftPatch({
            mode: "custom", preset_name: "custom",
            volume_preset: subId, curves: curves
        }, false, false);
    }

    function applyEqSubpreset(subId: string): void {
        if (!root.draft) return;
        if (subId === "custom") {
            root.resetPointerInteraction();
            root.canvasTool = "eq";
            root.applyDraftPatch({ mode: "custom", preset_name: "custom", eq_preset: "custom" }, true, false);
            return;
        }
        if (!MixLogic.EQ_SUBPRESETS[subId]) return;
        root.pushUndoSnapshot();
        const sp = MixLogic.EQ_SUBPRESETS[subId];
        const curves = MixLogic.deepClone(root.draft.curves);
        curves.a_low = MixLogic.deepClone(sp.a_low);
        curves.a_mid = MixLogic.deepClone(sp.a_mid);
        curves.a_high = MixLogic.deepClone(sp.a_high);
        curves.b_low = MixLogic.deepClone(sp.b_low);
        curves.b_mid = MixLogic.deepClone(sp.b_mid);
        curves.b_high = MixLogic.deepClone(sp.b_high);
        root.applyDraftPatch({
            mode: "custom", preset_name: "custom",
            eq_preset: subId, curves: curves
        }, false, false);
    }

    function applyFilterSubpreset(subId: string): void {
        if (!root.draft || !MixLogic.FILTER_SUBPRESETS[subId]) return;
        root.pushUndoSnapshot();
        const sp = MixLogic.FILTER_SUBPRESETS[subId];
        const curves = MixLogic.deepClone(root.draft.curves);
        curves.filter_a = MixLogic.deepClone(sp.filter_a);
        curves.filter_b = MixLogic.deepClone(sp.filter_b);
        const patch = {
            mode: "custom", preset_name: "custom",
            filter_preset: subId, curves: curves
        };
        // Pair Noise out end filter pattern with noise_out_end FX bus on Pista A if none active!
        if (subId === "noise_out_end" && (!root.draft.fx_a || root.draft.fx_a.type === "none")) {
            patch.fx_a = { type: "noise_out_end", subdivision: 0.75 };
            curves.fx_a = MixLogic.defaultFxCurve("noise_out_end", true);
        }
        root.applyDraftPatch(patch, false, false);
    }

    function applyFxType(isDeckA: bool, fxType: string, slot: int): void {
        if (!root.draft) return;
        const useSlot2 = (slot === 2);
        root.pushUndoSnapshot();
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
        if (useSlot2) {
            if (isDeckA) {
                root.activeFxSlotA = (fxType === "none") ? 1 : 2;
                if (fxType === "none") root.fxSlot2OpenA = false;
            } else {
                root.activeFxSlotB = (fxType === "none") ? 1 : 2;
                if (fxType === "none") root.fxSlot2OpenB = false;
            }
        } else {
            if (isDeckA) root.activeFxSlotA = 1;
            else root.activeFxSlotB = 1;
        }
        const patch = { mode: "custom", preset_name: "custom", curves: curves };
        patch[key] = curMeta;
        root.applyDraftPatch(patch, false, false);
    }

    function removeFxSlot2(isDeckA: bool): void {
        if (!root.draft) return;
        const key = isDeckA ? "fx_a_2" : "fx_b_2";
        const prevType = String((root.draft[key] && root.draft[key].type) || "none");
        if (isDeckA) {
            root.fxSlot2OpenA = false;
            root.activeFxSlotA = 1;
        } else {
            root.fxSlot2OpenB = false;
            root.activeFxSlotB = 1;
        }
        root.resetPointerInteraction();
        if (prevType !== "none") {
            root.pushUndoSnapshot();
            const curves = MixLogic.deepClone(root.draft.curves);
            curves[key] = [[0.0, 0.0], [1.0, 0.0]];
            const patch = { mode: "custom", preset_name: "custom", curves: curves };
            patch[key] = { type: "none", subdivision: 0.75 };
            root.applyDraftPatch(patch, false, false);
        } else {
            root.repaintCurves();
        }
    }

    function applyQuickGenerator(genKind: string): void {
        if (!root.draft || root.canvasTool === "cue") return;
        const tool = root.canvasTool; // "vol" | "eq" | "filter" | "fx"
        const keyA = root.activeCurveKey(true);
        const keyB = root.activeCurveKey(false);
        if (!keyA || !keyB) return;

        root.pushUndoSnapshot();
        const curves = MixLogic.deepClone(root.draft.curves);
        const applyA = (root.curveTarget === "A" || root.curveTarget === "both");
        const applyB = (root.curveTarget === "B" || root.curveTarget === "both");
        const invB = root.alternatePhaseB && applyB;
        const rStart = root.genRangeAll ? 1 : Math.max(1, Math.min(Math.max(1, root.bars), root.genStartBar));
        const rEnd = root.genRangeAll ? Math.max(1, root.bars) : Math.max(rStart, Math.min(Math.max(1, root.bars), root.genEndBar));
        const defI = root.activeCurveDefaultInterp();

        if (genKind === "gate") {
            if (applyA) curves[keyA] = MixLogic.generateGateChopper(root.bars, root.snapBeats, true, tool, rStart, rEnd, curves[keyA], defI, false);
            if (applyB) curves[keyB] = MixLogic.generateGateChopper(root.bars, root.snapBeats, false, tool, rStart, rEnd, curves[keyB], defI, invB);
            root.segmentMode = "step";
        } else if (genKind === "pump") {
            if (applyA) curves[keyA] = MixLogic.generateVolumePump(root.bars, root.snapBeats, true, tool, rStart, rEnd, curves[keyA], defI, false);
            if (applyB) curves[keyB] = MixLogic.generateVolumePump(root.bars, root.snapBeats, false, tool, rStart, rEnd, curves[keyB], defI, invB);
            root.segmentMode = "step";
        } else {
            if (applyA) curves[keyA] = MixLogic.generateWaveZigZag(root.bars, root.snapBeats, tool, true, rStart, rEnd, curves[keyA], defI, false);
            if (applyB) curves[keyB] = MixLogic.generateWaveZigZag(root.bars, root.snapBeats, tool, false, rStart, rEnd, curves[keyB], defI, invB);
        }

        const patch = { mode: "custom", preset_name: "custom", curves: curves };
        if (tool === "vol") patch.volume_preset = "custom";
        else if (tool === "eq") patch.eq_preset = "custom";
        else if (tool === "filter") patch.filter_preset = "custom";
        root.applyDraftPatch(patch, false, false);
    }

    function clearActiveCurve(): void {
        if (!root.draft || root.canvasTool === "cue") return;
        const tool = root.canvasTool;
        const keyA = root.activeCurveKey(true);
        const keyB = root.activeCurveKey(false);
        if (!keyA || !keyB) return;

        root.pushUndoSnapshot();
        const curves = MixLogic.deepClone(root.draft.curves);
        const applyA = (root.curveTarget === "A" || root.curveTarget === "both");
        const applyB = (root.curveTarget === "B" || root.curveTarget === "both");
        if (applyA) curves[keyA] = MixLogic.cleanCurvePoints(tool, true);
        if (applyB) curves[keyB] = MixLogic.cleanCurvePoints(tool, false);

        const patch = { mode: "custom", preset_name: "custom", curves: curves };
        if (tool === "vol") patch.volume_preset = "custom";
        else if (tool === "eq") patch.eq_preset = "custom";
        else if (tool === "filter") patch.filter_preset = "custom";
        root.resetPointerInteraction();
        root.applyDraftPatch(patch, false, false);
    }

    // ── Compact "Filtro DJ" Controls (BipolarSVFFilter: LPF ~200 Hz ↔ 0.50 Bypass ↔ HPF 7800 Hz) ──
    readonly property real djFilterCurrentY: {
        if (!root.draft?.curves) return 0.5;
        const b = Math.max(1, root.bars);
        const rStart = root.genRangeAll ? 1 : Math.max(1, Math.min(b, root.genStartBar));
        const rEnd = root.genRangeAll ? b : Math.max(rStart, Math.min(b, root.genEndBar));
        const tMid = ((rStart - 1) + rEnd) / (2.0 * b);
        const targetKey = (root.curveTarget === "B") ? "filter_b" : "filter_a";
        const pts = root.draft.curves[targetKey];
        if (!Array.isArray(pts) || pts.length === 0) return 0.5;
        return MixLogic.evalCurve(pts, tMid, "smooth", 0.5);
    }
    readonly property var djFilterInfo: MixLogic.djFilterReadout(root.djFilterCurrentY)

    function applyDjFilterValue(yVal: real, recordUndo: bool): void {
        if (!root.draft?.curves) return;
        const b = Math.max(1, root.bars);
        const rStart = root.genRangeAll ? 1 : Math.max(1, Math.min(b, root.genStartBar));
        const rEnd = root.genRangeAll ? b : Math.max(rStart, Math.min(b, root.genEndBar));
        const applyA = (root.curveTarget === "A" || root.curveTarget === "both");
        const applyB = (root.curveTarget === "B" || root.curveTarget === "both");
        if (recordUndo) root.pushUndoSnapshot();
        const curves = MixLogic.deepClone(root.draft.curves);
        if (applyA) curves.filter_a = MixLogic.applyDjFilterLevel(b, yVal, rStart, rEnd, curves.filter_a, "smooth");
        if (applyB) curves.filter_b = MixLogic.applyDjFilterLevel(b, yVal, rStart, rEnd, curves.filter_b, "smooth");
        const isNeutralFull = root.genRangeAll && Math.abs(yVal - 0.5) <= 0.022 && applyA && applyB;
        root.applyDraftPatch({
            mode: "custom",
            preset_name: "custom",
            filter_preset: isNeutralFull ? "none" : "custom",
            curves: curves
        }, false, false);
    }

    function applyDjFilterShortcut(sweepKind: string): void {
        if (!root.draft?.curves) return;
        const b = Math.max(1, root.bars);
        const rStart = root.genRangeAll ? 1 : Math.max(1, Math.min(b, root.genStartBar));
        const rEnd = root.genRangeAll ? b : Math.max(rStart, Math.min(b, root.genEndBar));
        const applyA = (root.curveTarget === "A" || root.curveTarget === "both");
        const applyB = (root.curveTarget === "B" || root.curveTarget === "both");
        root.pushUndoSnapshot();
        const curves = MixLogic.deepClone(root.draft.curves);
        if (applyA) curves.filter_a = MixLogic.generateDjFilterSweep(b, sweepKind, true, rStart, rEnd, curves.filter_a, "smooth");
        if (applyB) curves.filter_b = MixLogic.generateDjFilterSweep(b, sweepKind, false, rStart, rEnd, curves.filter_b, "smooth");
        root.resetPointerInteraction();
        root.applyDraftPatch({
            mode: "custom",
            preset_name: "custom",
            filter_preset: "custom",
            curves: curves
        }, false, false);
    }

    // ── Active Curve Accessors & Node Editing Helpers ────────────────────────
    function activeCurveKey(isDeckA: bool): string {
        const p = isDeckA ? "a" : "b";
        if (root.canvasTool === "vol") return "vol_" + p;
        if (root.canvasTool === "eq") return p + "_" + root.activeEqBand;
        if (root.canvasTool === "filter") return "filter_" + p;
        if (root.canvasTool === "fx") {
            const slot = isDeckA ? root.activeFxSlotA : root.activeFxSlotB;
            const has2 = isDeckA ? root.hasFx2A : root.hasFx2B;
            return (slot === 2 && has2) ? ("fx_" + p + "_2") : ("fx_" + p);
        }
        return "";
    }

    function activeCurvePoints(isDeckA: bool): var {
        const k = root.activeCurveKey(isDeckA);
        if (!k || !root.draft?.curves) return [];
        const pts = root.draft.curves[k];
        return Array.isArray(pts) ? pts : [];
    }

    function activeCurveDefaultInterp(): string {
        if (root.canvasTool === "vol") return String(root.draft?.curves?.vol_interp || root.segmentMode);
        return root.segmentMode;
    }

    // Exact beatgrid-coupled Snap stepT (Single Source of Truth matching waveBgCanvas!)
    function snapStepT(): real {
        const b = Math.max(1, root.bars);
        if (root.snapId === "1bar") return 1.0 / b;
        if (root.snapId === "1/2")  return 1.0 / (b * 2.0);
        if (root.snapId === "1/4")  return 1.0 / (b * 4.0);
        if (root.snapId === "1/8")  return 1.0 / (b * 8.0);
        if (root.snapId === "1/16") return 1.0 / (b * 16.0);
        if (root.snapId === "1/32") return 1.0 / (b * 32.0);
        return 0.0; // "free"
    }

    function snapT(rawT: real): real {
        const tc = Math.max(0.0, Math.min(1.0, rawT));
        const stepT = root.snapStepT();
        if (stepT <= 0.0 || root.bars <= 0) return Math.round(tc * 100000) / 100000;
        const slot = Math.round(tc / stepT);
        return Math.max(0.0, Math.min(1.0, Math.round(slot * stepT * 100000) / 100000));
    }

    function _commitCurvePoints(isDeckA: bool, pts, recordUndo: bool): void {
        const k = root.activeCurveKey(isDeckA);
        if (!k || !root.draft?.curves) return;
        if (recordUndo) root.pushUndoSnapshot();
        const curves = MixLogic.deepClone(root.draft.curves);
        curves[k] = pts;
        const patch = { mode: "custom", preset_name: "custom", curves: curves };
        if (root.canvasTool === "vol") patch.volume_preset = "custom";
        else if (root.canvasTool === "eq") patch.eq_preset = "custom";
        else if (root.canvasTool === "filter") patch.filter_preset = "custom";
        root.applyDraftPatch(patch, false, false);
    }

    function updateControlPoint(isDeckA: bool, idx: int, rawT: real, rawY: real, recordUndo: bool, freeY: bool): void {
        // Stable-index update: NEVER filter, sort, reorder, merge, or delete nodes during drag!
        const cur = MixLogic.deepClone(root.activeCurvePoints(isDeckA));
        if (idx < 0 || idx >= cur.length) return;
        const gap = root.minNodeGap;
        const stepT = root.snapStepT();
        let nt;
        if (idx === 0) {
            nt = 0.0;
            root.snapGuideT = -1.0;
            root.snapGuideDeck = 0;
        } else if (idx === cur.length - 1) {
            nt = 1.0;
            root.snapGuideT = -1.0;
            root.snapGuideDeck = 0;
        } else {
            const prevT = Number(cur[idx - 1][0]);
            const nextT = Number(cur[idx + 1][0]);
            if (stepT > 0.0) {
                // Exact beatgrid slot clamping: never stacks onto a neighbor slot or edge!
                const totalSlots = Math.round(1.0 / stepT);
                const minSlot = Math.max(1, Math.floor((prevT + 1e-6) / stepT) + 1);
                const maxSlot = Math.min(totalSlots - 1, Math.ceil((nextT - 1e-6) / stepT) - 1);
                if (minSlot <= maxSlot) {
                    const desiredSlot = Math.round(Math.max(0.0, Math.min(1.0, rawT)) / stepT);
                    const clampedSlot = Math.max(minSlot, Math.min(maxSlot, desiredSlot));
                    nt = Math.round(clampedSlot * stepT * 100000) / 100000;
                    root.snapGuideT = nt;
                    root.snapGuideDeck = isDeckA ? 1 : 2;
                } else {
                    nt = Number(cur[idx][0]);
                    root.snapGuideT = nt;
                    root.snapGuideDeck = isDeckA ? 1 : 2;
                }
            } else {
                // Libre: continuous with minGap = 0.0005 and clean edge clearance so interior nodes never hug t=0/1!
                const edgeGuard = Math.max(gap, 0.006 / Math.max(1.0, root.waveZoom));
                const lo = Math.max(prevT + gap, idx === 1 ? edgeGuard : 0.0);
                const hi = Math.min(nextT - gap, idx === cur.length - 2 ? (1.0 - edgeGuard) : 1.0);
                if (lo <= hi) {
                    nt = Math.max(lo, Math.min(hi, rawT));
                    nt = Math.round(nt * 100000) / 100000;
                    if (nt < lo) nt = Math.min(hi, Math.ceil(lo * 100000) / 100000);
                    if (nt > hi) nt = Math.max(lo, Math.floor(hi * 100000) / 100000);
                } else {
                    nt = Number(cur[idx][0]);
                }
                root.snapGuideT = -1.0;
                root.snapGuideDeck = 0;
            }
        }
        let ny = Math.max(0.0, Math.min(1.0, rawY));
        // Magnetic detent at Y = 0.5 center on EQ & Bipolar Filter (unless Shift held)
        if (!freeY && (root.canvasTool === "eq" || root.canvasTool === "filter") && Math.abs(ny - 0.5) < 0.022) ny = 0.5;
        ny = Math.round(ny * 1000) / 1000;
        const existingSeg = (Array.isArray(cur[idx]) && cur[idx].length >= 3 && cur[idx][2]) ? String(cur[idx][2]) : "";
        cur[idx] = existingSeg.length > 0 ? [nt, ny, existingSeg] : [nt, ny];
        root._commitCurvePoints(isDeckA, cur, Boolean(recordUndo));
    }

    function insertControlPoint(isDeckA: bool, rawT: real, rawY: real): int {
        const cur = MixLogic.deepClone(root.activeCurvePoints(isDeckA));
        if (cur.length < 2 || cur.length >= 1025) return -1;
        const gap = root.minNodeGap;
        const stepT = root.snapStepT();
        // Forbidden insertion dead zones near endpoints t=0.0 and t=1.0 (scaled by zoom!)
        const deadZoneT = Math.max(gap * 2.0, 0.015 / Math.max(1.0, root.waveZoom));
        if (rawT < deadZoneT || rawT > 1.0 - deadZoneT) return -1;

        let nt = root.snapT(rawT);
        if (nt <= deadZoneT * 0.5 || nt >= 1.0 - deadZoneT * 0.5) return -1;

        let insIdx = cur.length - 1;
        for (let i = 1; i < cur.length; i++) {
            if (nt < Number(cur[i][0])) { insIdx = i; break; }
        }
        const prevT = Number(cur[insIdx - 1][0]);
        const nextT = Number(cur[insIdx][0]);

        if (stepT > 0.0) {
            const totalSlots = Math.round(1.0 / stepT);
            const minSlot = Math.max(1, Math.floor((prevT + 1e-6) / stepT) + 1);
            const maxSlot = Math.min(totalSlots - 1, Math.ceil((nextT - 1e-6) / stepT) - 1);
            if (minSlot > maxSlot) return -1;
            const slot = Math.max(minSlot, Math.min(maxSlot, Math.round(rawT / stepT)));
            nt = Math.round(slot * stepT * 100000) / 100000;
            if (nt <= prevT + gap * 0.5 || nt >= nextT - gap * 0.5) return -1;
        } else {
            const lo = prevT + gap;
            const hi = nextT - gap;
            if (lo > hi) return -1;
            nt = Math.round(Math.max(lo, Math.min(hi, nt)) * 100000) / 100000;
            if (nt < lo || nt > hi) return -1;
        }

        let ny = Math.round(Math.max(0.0, Math.min(1.0, rawY)) * 1000) / 1000;
        if ((root.canvasTool === "eq" || root.canvasTool === "filter") && Math.abs(ny - 0.5) < 0.022) ny = 0.5;
        cur.splice(insIdx, 0, [nt, ny, root.segmentMode]);
        root._commitCurvePoints(isDeckA, cur, true);
        return insIdx;
    }

    function deleteControlPoint(isDeckA: bool, idx: int): bool {
        const cur = MixLogic.deepClone(root.activeCurvePoints(isDeckA));
        // Strictly block deleting endpoints t = 0.0 and t = 1.0!
        if (idx <= 0 || idx >= cur.length - 1) return false;
        cur.splice(idx, 1);
        root._commitCurvePoints(isDeckA, cur, true);
        return true;
    }

    function setSegmentModeAll(newMode: string): void {
        root.segmentMode = newMode;
        if (root.canvasTool === "cue" || !root.draft?.curves) return;
        root.pushUndoSnapshot();
        const curves = MixLogic.deepClone(root.draft.curves);
        const ka = root.activeCurveKey(true);
        const kb = root.activeCurveKey(false);
        const applyA = (root.curveTarget === "A" || root.curveTarget === "both");
        const applyB = (root.curveTarget === "B" || root.curveTarget === "both");
        if (applyA && Array.isArray(curves[ka])) curves[ka] = curves[ka].map(p => [p[0], p[1], newMode]);
        if (applyB && Array.isArray(curves[kb])) curves[kb] = curves[kb].map(p => [p[0], p[1], newMode]);
        if (root.canvasTool === "vol" && applyA && applyB) curves.vol_interp = newMode;
        root.applyDraftPatch({ mode: "custom", preset_name: "custom", curves: curves }, false, false);
    }

    function setSongBaseBpm(deck: string, newBpm: real): void {
        const isA = (deck === "A");
        const trk = isA ? root.fromTrack : root.toTrack;
        if (!trk?.videoId) return;
        const clamped = Math.round(Math.max(45, Math.min(220, newBpm)) * 10) / 10;
        MusicMix.overrideTrackBpm(String(trk.videoId), trk.localPath || trk.path || "", clamped, res => {
            if (!root) return;
            if (res && res.ok && res.data?.analysis) {
                if (isA) root.analysisA = res.data.analysis;
                else root.analysisB = res.data.analysis;
                root.repaintWaveBg();
                root.repaintCurves();
                if (MusicMix.previewPlaying && root.draft) MusicMix.updatePreview(root.draft);
            }
        });
    }

    function togglePreview(): void {
        if (root.loading || !root.draft || root.previewBusy) return;
        if (MusicMix.previewPlaying) {
            MusicMix.stopPreview();
            return;
        }
        root.previewBusy = true;
        MusicMix.startPreview(root.fromTrack, root.toTrack, root.draft, res => {
            if (!root) return;
            root.previewBusy = false;
            if (!res || !res.ok)
                MusicStore.toast(Translation.tr("No se pudo iniciar la vista previa"), "error", "error", "", null);
        });
    }

    function saveAndClose(): void {
        if (root.draft && root.playlistId) {
            MusicMix.saveTransition(root.playlistId, root.draft);
            MusicStore.toast(
                Translation.tr("Transición guardada (%1 · %2 bars)").arg(MixLogic.transitionLabel(root.draft)).arg(root.bars),
                "check_circle",
                "success",
                "",
                null
            );
        }
        MusicMix.closeEditor();
    }

    function snapCue(rawSec: real, analysis, freeDrag: bool, isDeckA: bool): real {
        const dur = Number(analysis?.duration || 180);
        const minC = isDeckA ? 0.0 : root.minInCueSec;
        const maxC = Math.max(0.0, dur - 0.5);
        const clamped = Math.max(minC, Math.min(maxC, rawSec));
        if (freeDrag || !analysis) return Math.round(clamped * 1000) / 1000;
        // Negative delayed-start region for Deck B: snap cleanly to bar / beat multiples!
        if (!isDeckA && clamped < 0.0) {
            const barS = Math.max(0.5, root.barSecB);
            const beatS = Math.max(0.15, root.beatSecB);
            const nearBar = Math.round(clamped / barS) * barS;
            if (Math.abs(nearBar - clamped) < 0.25 && nearBar >= minC && nearBar <= 0.0)
                return Math.round(nearBar * 1000) / 1000;
            const nearBeat = Math.round(clamped / beatS) * beatS;
            if (Math.abs(nearBeat - clamped) < 0.14 && nearBeat >= minC && nearBeat <= 0.0)
                return Math.round(nearBeat * 1000) / 1000;
            return Math.round(clamped * 1000) / 1000;
        }
        const downbeats = analysis.downbeats || [];
        const beats = analysis.beats || [];
        let best = clamped;
        let bestDist = 0.28;
        for (let i = 0; i < downbeats.length; i++) {
            const d = Math.abs(downbeats[i] - clamped);
            if (d < bestDist) { bestDist = d; best = downbeats[i]; }
        }
        if (bestDist >= 0.28) {
            bestDist = 0.18;
            for (let i = 0; i < beats.length; i++) {
                const d = Math.abs(beats[i] - clamped);
                if (d < bestDist) { bestDist = d; best = beats[i]; }
            }
        }
        return Math.round(Math.max(minC, Math.min(maxC, best)) * 1000) / 1000;
    }

    function labelInList(list, id): string {
        for (let i = 0; i < list.length; i++) {
            if (String(list[i].id) === String(id)) return list[i].label;
        }
        return list[0]?.label || String(id || "");
    }

    // Encapsulated Modal Shortcuts (ONLY instantiated & enabled while editor modal is open — never leaks!)
    Shortcut {
        sequence: "Space"
        autoRepeat: false
        enabled: root.visible && MusicMix.editorOpen
        onActivated: root.togglePreview()
    }
    Shortcut {
        sequence: "Ctrl+Z"
        autoRepeat: false
        enabled: root.visible && MusicMix.editorOpen
        onActivated: root.undo()
    }
    Shortcut {
        sequences: ["Ctrl+Y", "Ctrl+Shift+Z"]
        autoRepeat: false
        enabled: root.visible && MusicMix.editorOpen
        onActivated: root.redo()
    }
    Shortcut {
        sequences: ["F", "F11"]
        autoRepeat: false
        enabled: root.visible && MusicMix.editorOpen
        onActivated: root.isFullscreen = !root.isFullscreen
    }
    Shortcut {
        sequence: "Escape"
        autoRepeat: false
        enabled: root.visible && MusicMix.editorOpen
        onActivated: {
            if (root.helpOpen) root.helpOpen = false;
            else if (root.isFullscreen) root.isFullscreen = false;
            else MusicMix.closeEditor();
        }
    }
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Shift) root.shiftHeld = true;
    }
    Keys.onReleased: event => {
        if (event.key === Qt.Key_Shift) root.shiftHeld = false;
    }

    // Fullscreen modal event blocker behind the editor card (Bug 2: total event isolation)
    Rectangle {
        id: modalBackdrop
        anchors.fill: parent
        z: 0
        color: Qt.rgba(0, 0, 0, root.isFullscreen ? 0.92 : 0.72)
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            hoverEnabled: true
            preventStealing: true
            onPressed: mouse => { mouse.accepted = true; }
            onWheel: wheel => { wheel.accepted = true; }
            onClicked: mouse => {
                mouse.accepted = true;
                if (mouse.button === Qt.LeftButton && !root.isFullscreen) {
                    if (root.helpOpen) root.helpOpen = false;
                    else MusicMix.closeEditor();
                }
            }
        }
    }

    Rectangle {
        id: card
        z: 2
        anchors.centerIn: parent
        width: root.isFullscreen ? parent.width : Math.min(parent.width - 28, 1020)
        height: root.isFullscreen ? parent.height : Math.min(parent.height - 28, 840)
        radius: root.isFullscreen ? 0 : 18
        color: root.colBgCard
        border.width: root.isFullscreen ? 0 : 1
        border.color: root.colHairlineStrong
        clip: true

        Behavior on width { enabled: MusicStyle.animate; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Behavior on height { enabled: MusicStyle.animate; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Behavior on radius { enabled: MusicStyle.animate; NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

        // Card-level event sink below editor controls (z: 0 vs ColumnLayout z: 1) so no clicks/drags/wheels escape
        MouseArea {
            id: cardEventShield
            anchors.fill: parent
            z: 0
            acceptedButtons: Qt.AllButtons
            hoverEnabled: true
            preventStealing: true
            onPressed: mouse => {
                mouse.accepted = true;
                if (root.helpOpen) root.helpOpen = false;
                root.forceActiveFocus();
            }
            onWheel: wheel => { wheel.accepted = true; }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: root.isFullscreen ? 20 : 18
            z: 1
            spacing: 10

            // ── 1. Clean Top Header (Spotify Mix restraint: Cancel · Title + subtle harmony · ? · Undo/Redo · Auto · Fullscreen · Save) ─
            RowLayout {
                id: headerRow
                Layout.fillWidth: true
                spacing: 6

                AbstractButton {
                    id: cancelBtn
                    implicitHeight: 32
                    implicitWidth: Math.ceil(cancelLbl.implicitWidth) + 20
                    padding: 0; hoverEnabled: true
                    onClicked: MusicMix.closeEditor()
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    background: Rectangle {
                        radius: 16
                        color: cancelBtn.hovered ? Qt.rgba(1, 1, 1, 0.08) : "transparent"
                    }
                    contentItem: MusicText {
                        id: cancelLbl
                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                        text: Translation.tr("Cancelar")
                        color: cancelBtn.hovered ? root.colTextPrimary : root.colTextMuted
                        font.pixelSize: 13; font.weight: Font.Medium
                    }
                }

                Item { Layout.fillWidth: true }

                RowLayout {
                    spacing: 10
                    Layout.alignment: Qt.AlignVCenter
                    MusicText {
                        text: Translation.tr("Editar transición")
                        color: root.colTextPrimary
                        font.pixelSize: 15
                        font.weight: Font.DemiBold
                    }
                    // Subtle low-saturation harmonic indicator (zero loud pill)
                    Item {
                        id: harmonyIndicator
                        visible: Boolean(root.analysisA?.camelot && root.analysisB?.camelot)
                        implicitHeight: 22
                        implicitWidth: harmInlineRow.implicitWidth + 10
                        RowLayout {
                            id: harmInlineRow
                            anchors.centerIn: parent
                            spacing: 5
                            Rectangle {
                                Layout.preferredWidth: 6; Layout.preferredHeight: 6; radius: 3
                                color: root.camelotDist <= 1 ? "#6AD59A"
                                    : (root.camelotDist === 2 ? "#E0B85A" : "#E57A7A")
                            }
                            MusicText {
                                wrapMode: Text.NoWrap
                                text: root.harmonicBadge + " · " + (root.analysisA?.camelot || "") + " → " + (root.analysisB?.camelot || "")
                                color: root.colTextMuted
                                font.pixelSize: 11
                                font.weight: Font.Medium
                            }
                        }
                        MouseArea {
                            id: harmHover
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.NoButton
                            MusicToolTip {
                                requireOverlay: false
                                maxTextWidth: 320
                                text: Translation.tr("Compatibilidad armónica (Camelot): indica qué tan bien combinan los tonos de ambas canciones.")
                            }
                        }
                    }
                    // Ephemeral Shift fine-adjust indicator (only shown while holding Shift)
                    MusicText {
                        visible: root.shiftHeld
                        text: Translation.tr("· Ajuste fino")
                        color: MusicStyle.colPrimary
                        font.pixelSize: 11; font.weight: Font.Medium
                    }
                }

                Item { Layout.fillWidth: true }

                // ? Quick Guide Popover Button
                AbstractButton {
                    id: helpBtn
                    implicitWidth: 30; implicitHeight: 30; padding: 0; hoverEnabled: true
                    onClicked: root.helpOpen = !root.helpOpen
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    background: Rectangle {
                        radius: 15
                        color: root.helpOpen ? Qt.rgba(1, 1, 1, 0.16) : (helpBtn.hovered ? root.colSurfaceHover : root.colSurface2)
                        border.width: 1
                        border.color: root.helpOpen ? root.colHairlineStrong : root.colHairline
                    }
                    contentItem: MusicText {
                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                        text: "?"
                        color: root.helpOpen ? "#FFFFFF" : root.colTextPrimary
                        font.pixelSize: 13; font.weight: Font.Bold
                    }
                    MusicToolTip {
                        requireOverlay: false
                        text: Translation.tr("Guía rápida del editor")
                    }
                }

                AbstractButton {
                    id: undoBtn
                    implicitWidth: 30; implicitHeight: 30; padding: 0; hoverEnabled: true
                    enabled: root.canUndo
                    onClicked: root.undo()
                    HoverHandler { cursorShape: undoBtn.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
                    background: Rectangle {
                        radius: 15
                        color: undoBtn.enabled ? (undoBtn.hovered ? root.colSurfaceHover : root.colSurface2) : "transparent"
                        border.width: undoBtn.enabled ? 1 : 0; border.color: root.colHairline
                    }
                    contentItem: MusicIcon {
                        anchors.centerIn: parent; symbol: "undo"; size: 16
                        color: undoBtn.enabled ? root.colTextPrimary : root.colTextSubtle
                        opacity: undoBtn.enabled ? 1.0 : 0.45
                    }
                    MusicToolTip { requireOverlay: false; text: Translation.tr("Deshacer (Ctrl+Z)") }
                }

                AbstractButton {
                    id: redoBtn
                    implicitWidth: 30; implicitHeight: 30; padding: 0; hoverEnabled: true
                    enabled: root.canRedo
                    onClicked: root.redo()
                    HoverHandler { cursorShape: redoBtn.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
                    background: Rectangle {
                        radius: 15
                        color: redoBtn.enabled ? (redoBtn.hovered ? root.colSurfaceHover : root.colSurface2) : "transparent"
                        border.width: redoBtn.enabled ? 1 : 0; border.color: root.colHairline
                    }
                    contentItem: MusicIcon {
                        anchors.centerIn: parent; symbol: "redo"; size: 16
                        color: redoBtn.enabled ? root.colTextPrimary : root.colTextSubtle
                        opacity: redoBtn.enabled ? 1.0 : 0.45
                    }
                    MusicToolTip { requireOverlay: false; text: Translation.tr("Rehacer (Ctrl+Y)") }
                }

                AbstractButton {
                    id: autoResetBtn
                    implicitHeight: 30; implicitWidth: Math.ceil(autoResetRow.implicitWidth) + 20; padding: 0; hoverEnabled: true
                    enabled: !root.loading && root.draft !== null
                    onClicked: root.resetToAuto()
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    background: Rectangle {
                        radius: 15
                        color: autoResetBtn.hovered ? root.colSurfaceHover : root.colSurface2
                        border.width: 1; border.color: root.colHairline
                    }
                    contentItem: Row {
                        id: autoResetRow; anchors.centerIn: parent; spacing: 5
                        MusicIcon { anchors.verticalCenter: parent.verticalCenter; symbol: "auto_awesome"; size: 14; color: root.colTextMuted }
                        MusicText { anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("Auto"); color: root.colTextPrimary; font.pixelSize: 12; font.weight: Font.Medium }
                    }
                    MusicToolTip {
                        requireOverlay: false; maxTextWidth: 300
                        text: Translation.tr("Restablecer esta transición al cálculo automático óptimo")
                    }
                }

                // Fullscreen toggle button (F / F11)
                AbstractButton {
                    id: fullscreenBtn
                    implicitWidth: 30; implicitHeight: 30; padding: 0; hoverEnabled: true
                    onClicked: root.isFullscreen = !root.isFullscreen
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    background: Rectangle {
                        radius: 15
                        color: root.isFullscreen ? Qt.rgba(1, 1, 1, 0.16) : (fullscreenBtn.hovered ? root.colSurfaceHover : root.colSurface2)
                        border.width: 1; border.color: root.colHairline
                    }
                    contentItem: MusicIcon {
                        anchors.centerIn: parent
                        symbol: root.isFullscreen ? "fullscreen_exit" : "fullscreen"
                        size: 17
                        color: root.colTextPrimary
                    }
                    MusicToolTip {
                        requireOverlay: false
                        text: root.isFullscreen
                            ? Translation.tr("Volver a tamaño modal (F / Esc)")
                            : Translation.tr("Expandir a pantalla completa (F / F11)")
                    }
                }

                // Single reserved-accent primary action button
                AbstractButton {
                    id: saveBtn
                    implicitHeight: 32; implicitWidth: Math.ceil(saveRow.implicitWidth) + 28; padding: 0; hoverEnabled: true
                    enabled: !root.loading && root.draft !== null
                    onClicked: root.saveAndClose()
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    background: Rectangle {
                        radius: 16
                        color: saveBtn.enabled
                            ? (saveBtn.pressed ? Qt.darker(MusicStyle.colPrimary, 1.12) : (saveBtn.hovered ? Qt.lighter(MusicStyle.colPrimary, 1.07) : MusicStyle.colPrimary))
                            : root.colSurface2
                    }
                    contentItem: Row {
                        id: saveRow; anchors.centerIn: parent; spacing: 5
                        MusicIcon { anchors.verticalCenter: parent.verticalCenter; symbol: "check"; size: 15; color: MusicStyle.colOnPrimary }
                        MusicText { anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("Guardar"); color: MusicStyle.colOnPrimary; font.pixelSize: 12; font.weight: Font.Bold }
                    }
                }
            }

            // ── 2. Song A Strip (clean matte row, subtle typography, zero loud badges) ─
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: colTrackA.implicitHeight + 14
                radius: 10
                color: root.colSurface1
                border.width: 1
                border.color: root.colHairline
                clip: true

                ColumnLayout {
                    id: colTrackA
                    anchors.left: parent.left; anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: 12; anchors.rightMargin: 12
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        MusicCover {
                            size: 36; radius: 6
                            url: root.fromTrack?.coverUrl || root.fromTrack?.thumbnail || ""
                        }
                        ColumnLayout {
                            Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 1
                            RowLayout {
                                spacing: 6
                                MusicText {
                                    text: "A"
                                    color: root.colTextSubtle
                                    font.pixelSize: 10; font.weight: Font.Bold
                                }
                                MusicText {
                                    Layout.fillWidth: true; elide: Text.ElideRight
                                    text: root.fromTrack?.title || ""
                                    color: root.colTextPrimary; font.pixelSize: 13; font.weight: Font.DemiBold
                                }
                            }
                            MusicText {
                                Layout.fillWidth: true; elide: Text.ElideRight
                                text: MusicStore.subtitle(root.fromTrack) || Translation.tr("Canción saliente")
                                color: root.colTextMuted; font.pixelSize: 11
                            }
                        }

                        // Clickable BPM + ↓/↑ Speed indicator (quiet matte control)
                        AbstractButton {
                            id: bpmBtnA
                            implicitHeight: 26; implicitWidth: Math.ceil(bpmRowA.implicitWidth) + 20; Layout.preferredWidth: implicitWidth; Layout.preferredHeight: implicitHeight; padding: 0; hoverEnabled: true
                            onClicked: root.editingBpmDeck = (root.editingBpmDeck === "A" ? "" : "A")
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            background: Rectangle {
                                radius: 7
                                color: root.editingBpmDeck === "A" ? "#F4F5F7" : (bpmBtnA.hovered ? root.colSurfaceHover : root.colSurface2)
                                border.width: 1; border.color: root.colHairline
                            }
                            contentItem: RowLayout {
                                id: bpmRowA; anchors.centerIn: parent; spacing: 4
                                MusicText {
                                    wrapMode: Text.NoWrap
                                    readonly property string dirArrow: root.speedA > 1.005 ? " ↑" : (root.speedA < 0.995 ? " ↓" : "")
                                    text: root.analysisA ? ((Math.round(root.bpmA * 10) / 10) + " BPM" + dirArrow) : "… BPM"
                                    color: root.editingBpmDeck === "A" ? "#121212" : root.colTextPrimary
                                    font.pixelSize: 11; font.weight: Font.DemiBold
                                    font.features: MusicStyle.tabular
                                }
                                MusicIcon { symbol: "edit"; size: 11; color: root.editingBpmDeck === "A" ? "#121212" : root.colTextSubtle }
                            }
                            MusicToolTip { requireOverlay: false; text: Translation.tr("Ajustar BPM detectado o velocidad de Pista A") }
                        }

                        Rectangle {
                            visible: Boolean(root.analysisA?.camelot)
                            Layout.preferredHeight: 26; implicitWidth: Math.max(32, Math.ceil(camATxt.implicitWidth) + 16); Layout.preferredWidth: implicitWidth; radius: 7
                            color: "transparent"
                            border.width: 1; border.color: root.colHairline
                            MusicText {
                                id: camATxt; anchors.centerIn: parent; wrapMode: Text.NoWrap
                                text: root.analysisA?.camelot || ""
                                color: root.colTextMuted; font.pixelSize: 11; font.weight: Font.Medium
                            }
                        }

                        RowLayout {
                            spacing: 2
                            MusicIconButton {
                                kind: "text-neutral"; size: 24; iconPx: 15; symbol: "chevron_left"
                                label: Translation.tr("-1 compás salida")
                                onClicked: root.applyDraftPatch({ out_start_sec: root.snapCue(root.outCueSec - root.barSecA, root.analysisA, false, true) }, true, true)
                            }
                            MusicText {
                                text: root.formatCueTime(root.outCueSec)
                                color: root.colTextMuted; font.pixelSize: 11; font.weight: Font.Medium
                                font.features: MusicStyle.tabular
                            }
                            MusicIconButton {
                                kind: "text-neutral"; size: 24; iconPx: 15; symbol: "chevron_right"
                                label: Translation.tr("+1 compás salida")
                                onClicked: root.applyDraftPatch({ out_start_sec: root.snapCue(root.outCueSec + root.barSecA, root.analysisA, false, true) }, true, true)
                            }
                        }
                    }

                    // Inline BPM & Speed Drawer A
                    Rectangle {
                        Layout.fillWidth: true
                        visible: root.editingBpmDeck === "A" && root.analysisA !== null
                        implicitHeight: 36; radius: 8; color: root.colSurface2
                        border.width: 1; border.color: root.colHairline
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 5
                            MusicText { text: Translation.tr("BPM:"); color: root.colTextMuted; font.pixelSize: 11; font.weight: Font.Medium }
                            MusicButton { kind: "tonal"; size: 24; label: "-1"; onClicked: root.setSongBaseBpm("A", root.baseBpmA - 1) }
                            MusicButton { kind: "tonal"; size: 24; label: "+1"; onClicked: root.setSongBaseBpm("A", root.baseBpmA + 1) }
                            MusicButton { kind: "tonal"; size: 24; label: "×1.5"; onClicked: root.setSongBaseBpm("A", root.baseBpmA * 1.5) }
                            MusicButton { kind: "tonal"; size: 24; label: "÷1.5"; onClicked: root.setSongBaseBpm("A", root.baseBpmA / 1.5) }
                            MusicButton { kind: "tonal"; size: 24; label: "×2"; onClicked: root.setSongBaseBpm("A", root.baseBpmA * 2.0) }
                            MusicButton { kind: "tonal"; size: 24; label: "÷2"; onClicked: root.setSongBaseBpm("A", root.baseBpmA * 0.5) }
                            Rectangle { Layout.preferredWidth: 1; Layout.preferredHeight: 18; color: Qt.rgba(1,1,1,0.12) }
                            MusicText { text: Translation.tr("Vel:"); color: MusicStyle.colSubtext; font.pixelSize: 11; font.weight: Font.Bold }
                            Slider {
                                Layout.fillWidth: true; from: 0.80; to: 1.25; value: root.speedA
                                onMoved: root.applyDraftPatch({ speed_override_a: Math.round(value * 1000) / 1000 }, false, true)
                            }
                            MusicButton { kind: "tonal"; size: 24; label: Math.round(root.speedA * 100) + "%"; onClicked: root.applyDraftPatch({ speed_override_a: 1.0 }, true, true) }
                        }
                    }
                }
            }

            // ── 3. Panoramic Minimap (Real Cached Waveforms A & B + Live Zoom/Scroll Viewport Window) ─
            Rectangle {
                id: minimapBox
                Layout.fillWidth: true
                visible: !root.loading && root.loadError.length === 0
                implicitHeight: 44
                radius: 8
                color: root.colStageBg
                border.width: 1
                border.color: root.colHairline
                clip: true

                Canvas {
                    id: minimapCanvas
                    anchors.fill: parent
                    onWidthChanged: requestPaint()
                    onHeightChanged: requestPaint()

                    onPaint: {
                        const ctx = getContext("2d");
                        ctx.clearRect(0, 0, width, height);
                        if (!root.analysisA || !root.analysisB || !root.draft) return;

                        const w = width;
                        const h = height;
                        const hh = h * 0.5;
                        const visT0 = waveFrame.xToT(0.0);
                        const visT1 = waveFrame.xToT(waveFrame.viewportW);

                        function drawMiniTrack(analysis, y0, trackH, cueSec, winSec, loopBeats, overlapCol, viewStrokeCol) {
                            const wf = (analysis.waveform && analysis.waveform.length > 0)
                                ? analysis.waveform
                                : (analysis.energyCurve || []);
                            const wfLo = analysis.waveformLow;
                            const wfMi = analysis.waveformMid;
                            const wfHi = analysis.waveformHigh;
                            const hasBands = wfLo && wfMi && wfHi && wfLo.length === wf.length;
                            const n = wf.length;
                            const dur = Math.max(1.0, Number(analysis.duration || 180));
                            const maxAmp = trackH * 0.42;
                            const cy = y0 + trackH * 0.5;

                            if (n > 0) {
                                const colW = 1.6;
                                const cols = Math.max(24, Math.floor(w / colW));
                                const samplesPerCol = n / cols;
                                for (let i = 0; i < cols; i++) {
                                    const s0 = Math.floor(i * samplesPerCol);
                                    const s1 = Math.max(s0 + 1, Math.min(n, Math.floor((i + 1) * samplesPerCol)));
                                    let pk = 0.0;
                                    let pkLo = 0.0;
                                    let pkMi = 0.0;
                                    let pkHi = 0.0;
                                    const stride = Math.max(1, Math.floor((s1 - s0) / 16));
                                    for (let s = s0; s < s1; s += stride) {
                                        const v = Number(wf[s] || 0);
                                        if (v > pk) pk = v;
                                        if (hasBands) {
                                            const vlo = Number(wfLo[s] || 0);
                                            const vmi = Number(wfMi[s] || 0);
                                            const vhi = Number(wfHi[s] || 0);
                                            if (vlo > pkLo) pkLo = vlo;
                                            if (vmi > pkMi) pkMi = vmi;
                                            if (vhi > pkHi) pkHi = vhi;
                                        }
                                    }
                                    const x = i * colW;
                                    const totalA = Math.max(0.05, pk) * maxAmp;
                                    if (hasBands) {
                                        const loA = Math.max(totalA, pkLo * maxAmp);
                                        const miA = Math.min(loA, Math.max(0.03, pkMi * maxAmp * 0.78));
                                        const hiA = Math.min(miA, Math.max(0.02, pkHi * maxAmp * 0.46));
                                        ctx.fillStyle = "rgba(68, 122, 240, 0.62)";
                                        ctx.fillRect(x, cy - loA, 1.25, loA * 2.0);
                                        ctx.fillStyle = "rgba(226, 146, 60, 0.72)";
                                        ctx.fillRect(x, cy - miA, 1.25, miA * 2.0);
                                        ctx.fillStyle = "rgba(255, 244, 224, 0.65)";
                                        ctx.fillRect(x, cy - hiA, 1.25, hiA * 2.0);
                                    } else {
                                        ctx.fillStyle = "rgba(205, 215, 232, 0.55)";
                                        ctx.fillRect(x, cy - totalA, 1.25, totalA * 2.0);
                                    }
                                }
                            }

                            // 1. Transition overlap range [cueSec .. cueSec + winSec] (clamped cleanly for negative in_start_sec & EOF tail!)
                            const effStart = Math.max(0.0, Math.min(dur, cueSec));
                            const effEnd = Math.max(effStart, Math.min(dur, cueSec + winSec));
                            const ox0 = Math.max(0, Math.min(w - 3, (effStart / dur) * w));
                            const ox1 = Math.max(ox0 + 3, Math.min(w, (effEnd / dur) * w));
                            ctx.fillStyle = overlapCol;
                            ctx.fillRect(ox0, y0 + 1, ox1 - ox0, trackH - 2);

                            // 1b. Captured Beat Loop slice marker inside minimap overview
                            if (root.bars > 0 && loopBeats > 0) {
                                const lSec = winSec * (loopBeats / (root.bars * 4.0));
                                const c0 = Math.max(0.0, Math.min(dur, Math.max(0.0, cueSec)));
                                const c1 = Math.max(c0, Math.min(dur, c0 + lSec));
                                const lx0 = Math.max(0, Math.min(w - 2, (c0 / dur) * w));
                                const lx1 = Math.max(lx0 + 2, Math.min(w, (c1 / dur) * w));
                                ctx.fillStyle = viewStrokeCol;
                                ctx.globalAlpha = 0.42;
                                ctx.fillRect(lx0, y0 + 1, lx1 - lx0, trackH - 2);
                                ctx.globalAlpha = 1.0;
                            }

                            // 2. Visible viewport selection window (reacts live to Zoom 1x..4x and horizontal scroll!)
                            const vSec0 = Math.max(0, Math.min(dur, cueSec + visT0 * winSec));
                            const vSec1 = Math.max(vSec0, Math.min(dur, cueSec + visT1 * winSec));
                            const vx0 = Math.max(0.5, Math.min(w - 5.5, (vSec0 / dur) * w));
                            const vx1 = Math.max(vx0 + 5.0, Math.min(w - 0.5, (vSec1 / dur) * w));
                            ctx.fillStyle = "rgba(255, 255, 255, 0.14)";
                            ctx.fillRect(vx0, y0 + 1, vx1 - vx0, trackH - 2);
                            ctx.strokeStyle = viewStrokeCol;
                            ctx.lineWidth = 1.4;
                            ctx.strokeRect(vx0, y0 + 1.2, Math.max(4, vx1 - vx0), trackH - 2.4);
                        }

                        const winA = Math.max(0.5, root.bars > 0 ? root.transSecA : root.barSecA);
                        const winB = root.beatmatchOn ? Math.max(0.5, root.bars > 0 ? root.transSecB : root.barSecB) : winA;
                        drawMiniTrack(root.analysisA, 0, hh, root.outCueSec, winA, Number(root.draft?.loop_a_beats || 0), "rgba(90, 200, 250, 0.28)", "#7BD5FF");
                        drawMiniTrack(root.analysisB, hh, hh, root.inCueSec, winB, Number(root.draft?.loop_b_beats || 0), "rgba(30, 215, 96, 0.24)", "#63E69A");

                        ctx.strokeStyle = "rgba(255,255,255,0.16)";
                        ctx.lineWidth = 1;
                        ctx.beginPath(); ctx.moveTo(0, hh); ctx.lineTo(w, hh); ctx.stroke();
                    }
                }

                // Direct click/drag in minimap jumps Cue Out (top half) or Cue In (bottom half)
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.AllButtons
                    hoverEnabled: true
                    preventStealing: true
                    cursorShape: Qt.PointingHandCursor
                    property bool editingA: true
                    onPressed: mouse => {
                        mouse.accepted = true;
                        if (mouse.button !== Qt.LeftButton || !root.draft) return;
                        root.pushUndoSnapshot();
                        editingA = mouse.y < height * 0.5;
                        root.markDeckInteracted(editingA ? "A" : "B");
                        jumpToX(mouse.x);
                    }
                    onPositionChanged: mouse => { if (pressed && (mouse.buttons & Qt.LeftButton)) jumpToX(mouse.x); }
                    onWheel: wheel => { wheel.accepted = true; }
                    function jumpToX(mx: real): void {
                        const frac = Math.max(0.0, Math.min(1.0, mx / Math.max(1, width)));
                        if (editingA) {
                            const sec = root.snapCue(frac * root.durA, root.analysisA, root.shiftHeld, true);
                            root.applyDraftPatch({ out_start_sec: sec }, false, true);
                        } else {
                            const sec = root.snapCue(frac * root.durB, root.analysisB, root.shiftHeld, false);
                            root.applyDraftPatch({ in_start_sec: sec }, false, true);
                        }
                    }
                }
            }

            // ── 4. STRICT 3-REGION INTERACTIVE WAVEFORM & CURVE STAGE (SINGLE SOURCE OF TRUTH!) ─
            Rectangle {
                id: waveFrame
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: 268
                radius: 12
                color: root.colStageBg
                border.width: 1
                border.color: root.colHairline
                clip: true

                // ── SINGLE SOURCE OF TRUTH: Horizontal Scale, Virtual Width, Internal Margins & Scroll ──
                property real scrollX: 0.0
                readonly property real innerMarginX: 16.0
                readonly property real viewportW: Math.max(120.0, width)
                readonly property real baseZoneW: Math.max(120.0, (viewportW - innerMarginX * 2.0) * 0.64)
                readonly property real sidePadX: Math.max(innerMarginX, (viewportW - baseZoneW) * 0.5)
                readonly property real transSpanW: baseZoneW * root.waveZoom
                readonly property real virtualW: transSpanW + sidePadX * 2.0
                readonly property real maxScrollX: Math.max(0.0, virtualW - viewportW)

                function tToX(t: real): real {
                    return sidePadX + t * transSpanW - scrollX;
                }
                function xToT(vx: real): real {
                    return (vx + scrollX - sidePadX) / Math.max(1.0, transSpanW);
                }
                function setZoomAnchored(targetZoom: real, anchorViewportX: real): void {
                    const clamped = Math.max(1.0, Math.min(4.0, Math.round((Number(targetZoom) || 1.0) * 100) / 100));
                    const anchorX = Math.max(0.0, Math.min(viewportW, anchorViewportX));
                    const anchorT = xToT(anchorX);
                    root.waveZoom = clamped;
                    const newTransW = baseZoneW * clamped;
                    const newVirtualW = newTransW + sidePadX * 2.0;
                    const newMaxScroll = Math.max(0.0, newVirtualW - viewportW);
                    const desiredScroll = sidePadX + anchorT * newTransW - anchorX;
                    scrollX = Math.max(0.0, Math.min(newMaxScroll, desiredScroll));
                    root.repaintWaveBg();
                    root.repaintCurves();
                }
                function stepZoomAnchored(deltaSteps: int, anchorViewportX: real): void {
                    const lvls = root.zoomLevels;
                    let idx = 0;
                    let bestD = 999.0;
                    for (let i = 0; i < lvls.length; i++) {
                        const d = Math.abs(lvls[i] - root.waveZoom);
                        if (d < bestD) { bestD = d; idx = i; }
                    }
                    const nextIdx = Math.max(0, Math.min(lvls.length - 1, idx + deltaSteps));
                    setZoomAnchored(lvls[nextIdx], anchorViewportX);
                }
                function panScroll(deltaPx: real): void {
                    if (maxScrollX <= 0.5) { scrollX = 0.0; return; }
                    const next = Math.max(0.0, Math.min(maxScrollX, scrollX + deltaPx));
                    if (Math.abs(next - scrollX) > 0.1) {
                        scrollX = next;
                        root.repaintWaveBg();
                        root.repaintCurves();
                    }
                }

                // ── STRICT 3 VERTICAL REGIONS (Mathematically impossible for nodes to fall under Play!) ──
                readonly property real padTop: root.canvasTool === "filter" ? 114 : (root.canvasTool !== "cue" ? 76 : 40)
                readonly property real padBot: 48
                readonly property real stageTop: padTop
                readonly property real stageH: Math.max(140, height - padTop - padBot)
                readonly property real centerBandH: 44
                readonly property real deckH: Math.max(48, Math.floor((stageH - centerBandH) * 0.5))

                readonly property real regionATop: stageTop
                readonly property real regionABottom: regionATop + deckH
                readonly property real centerTop: regionABottom
                readonly property real centerBottom: centerTop + centerBandH
                readonly property real regionBTop: centerBottom
                readonly property real regionBBottom: regionBTop + deckH

                // Inner curve bounds inside each deck region (strict >=10 px clearance from center band!)
                readonly property real curveATop: regionATop + 16
                readonly property real curveABottom: regionABottom - 10
                readonly property real curveBTop: regionBTop + 10
                readonly property real curveBBottom: regionBBottom - 10

                // Shared Playhead X coordinate (strictly continuous C0 across pre-roll -> t=0.0 -> t=1.0 -> post-roll)
                readonly property real playheadX: tToX(MusicMix.previewTimelineT)

                onWidthChanged: {
                    if (scrollX > maxScrollX) scrollX = maxScrollX;
                    root.repaintWaveBg();
                    root.repaintCurves();
                }
                onHeightChanged: { root.repaintWaveBg(); root.repaintCurves(); }
                onPadTopChanged: { root.repaintWaveBg(); root.repaintCurves(); }

                // Stage-level event shield so unhandled regions inside waveFrame never leak events
                MouseArea {
                    anchors.fill: parent
                    z: 0
                    acceptedButtons: Qt.AllButtons
                    hoverEnabled: true
                    preventStealing: true
                    onPressed: mouse => { mouse.accepted = true; root.forceActiveFocus(); }
                    onWheel: wheel => {
                        wheel.accepted = true;
                        if (wheel.modifiers & Qt.ControlModifier) {
                            const dir = wheel.angleDelta.y > 0 ? 1 : (wheel.angleDelta.y < 0 ? -1 : 0);
                            if (dir !== 0) waveFrame.stepZoomAnchored(dir, wheel.x);
                        } else if (waveFrame.maxScrollX > 0.5) {
                            const delta = Math.abs(wheel.angleDelta.x) > Math.abs(wheel.angleDelta.y)
                                ? -wheel.angleDelta.x * 0.65
                                : -wheel.angleDelta.y * 0.65;
                            waveFrame.panScroll(delta);
                        }
                    }
                }

                // Loading / error overlay
                ColumnLayout {
                    anchors.centerIn: parent
                    visible: root.loading || root.loadError.length > 0
                    spacing: MusicStyle.gapSmall
                    z: 20
                    MusicIcon {
                        Layout.alignment: Qt.AlignHCenter
                        symbol: root.loadError.length > 0 ? "error_outline" : "graphic_eq"
                        size: 32
                        color: root.loadError.length > 0 ? MusicStyle.colError : MusicStyle.colPrimary
                    }
                    MusicText {
                        Layout.alignment: Qt.AlignHCenter
                        text: root.loadError.length > 0 ? root.loadError : Translation.tr("Analizando ondas RGB a 150 fps y frases musicales…")
                        color: MusicStyle.colOnSurface
                        font.pixelSize: MusicStyle.textBodySize
                    }
                }

                // ── LAYER 1: STATIC 3-BAND RGB WAVEFORMS + BEATGRID + BAR NUMBERS (CLIPPED PER DECK!) ──
                Canvas {
                    id: waveBgCanvas
                    anchors.fill: parent
                    z: 1
                    visible: !root.loading && root.loadError.length === 0

                    onPaint: {
                        const ctx = getContext("2d");
                        ctx.clearRect(0, 0, width, height);
                        if (!root.analysisA || !root.analysisB || !root.draft) return;

                        const w = width;
                        const zx = waveFrame.tToX(0.0);
                        const zw = waveFrame.transSpanW;
                        const rATop = waveFrame.regionATop;
                        const rBTop = waveFrame.regionBTop;
                        const dH = waveFrame.deckH;
                        const topCenter = rATop + 12 + (dH - 16) * 0.5;
                        const botCenter = rBTop + dH * 0.5;

                        const bars = Math.max(1, root.bars);
                        const transA = Math.max(0.5, root.bars > 0 ? root.transSecA : root.barSecA);
                        const transB = root.beatmatchOn ? Math.max(0.5, root.bars > 0 ? root.transSecB : root.barSecB) : transA;
                        const pxPerSecA = zw / transA;
                        const pxPerSecB = zw / transB;

                        function drawDeckBackdropAndGrid(yTop, hDeck, isA) {
                            ctx.save();
                            ctx.beginPath();
                            ctx.rect(0, yTop, w, hDeck);
                            ctx.clip();

                            // Subtle deck background tint differentiating Track A vs Track B
                            ctx.fillStyle = isA ? "rgba(90, 200, 250, 0.025)" : "rgba(30, 215, 96, 0.022)";
                            ctx.fillRect(0, yTop, w, hDeck);

                            // Transition box backdrop (synced to Single Source of Truth tToX)
                            ctx.fillStyle = "rgba(38, 41, 48, 0.78)";
                            ctx.fillRect(zx, yTop, zw, hDeck);
                            ctx.strokeStyle = (root.lastSelectedDeck === (isA ? "A" : "B"))
                                ? "rgba(255, 255, 255, 0.24)"
                                : "rgba(255, 255, 255, 0.14)";
                            ctx.lineWidth = 1.1;
                            ctx.strokeRect(zx + 0.5, yTop + 0.5, zw - 1, hDeck - 1);

                            // Vertical Beatgrid + Bar numbers
                            if (root.bars > 0) {
                                const totalBeats = bars * 4;
                                ctx.font = "bold 9px sans-serif";
                                for (let b = 0; b <= totalBeats; b++) {
                                    const bx = waveFrame.tToX(b / totalBeats);
                                    if (bx < -4 || bx > w + 4) continue;
                                    const isBar = (b % 4 === 0);
                                    ctx.strokeStyle = isBar ? "rgba(255, 255, 255, 0.24)" : "rgba(255, 255, 255, 0.07)";
                                    ctx.lineWidth = isBar ? 1.25 : 0.85;
                                    ctx.beginPath();
                                    ctx.moveTo(bx, yTop);
                                    ctx.lineTo(bx, yTop + hDeck);
                                    ctx.stroke();

                                    if (isA && isBar && b < totalBeats) {
                                        const barIdx = (b / 4) + 1;
                                        const barPx = zw / bars;
                                        if (barPx >= 20 || (barIdx % 2 === 1)) {
                                            ctx.fillStyle = "rgba(255, 255, 255, 0.52)";
                                            ctx.fillText(String(barIdx), bx + 3, yTop + 10);
                                        }
                                    }
                                }
                            }
                            ctx.restore();
                        }

                        function drawColorWave(analysis, cueSec, winSec, pxPerSec, centerY, maxAmp, clipY, clipH, loopBeats, isA) {
                            const wf = analysis.waveform;
                            if (!wf || wf.length === 0) return;
                            const wfLo = analysis.waveformLow;
                            const wfMi = analysis.waveformMid;
                            const wfHi = analysis.waveformHigh;
                            const hasBands = wfLo && wfMi && wfHi && wfLo.length === wf.length;
                            const wfFps = Number(analysis.waveformFps || 150.0);
                            const dur = Math.max(0.5, Number(analysis.duration || 180));
                            const totalBeats = bars * 4.0;
                            const loopFrac = (root.bars > 0 && loopBeats > 0) ? (loopBeats / totalBeats) : 0.0;
                            const loopSec = winSec * loopFrac;
                            const loopPx = zw * loopFrac;
                            const startDt = (!isA && cueSec < 0.0) ? Math.min(winSec, -cueSec) : 0.0;
                            const startPx = zx + startDt * pxPerSec;
                            const capStartSec = cueSec + startDt;
                            const stepPx = 1.5;

                            function sampleBandAt(arr, t0, spanSec, maxT) {
                                const nArr = arr.length;
                                const f0 = t0 * wfFps;
                                if (f0 < 0 || f0 >= nArr) return 0.0;
                                const tEnd = Math.min(maxT, t0 + spanSec);
                                const f1 = Math.max(f0, tEnd * wfFps);
                                if (f1 - f0 < 1.0) {
                                    const i0 = Math.floor(f0);
                                    const i1 = Math.min(nArr - 1, i0 + 1);
                                    const fr = f0 - i0;
                                    return arr[i0] * (1.0 - fr) + arr[i1] * fr;
                                }
                                const s0 = Math.max(0, Math.floor(f0));
                                const s1 = Math.min(nArr, Math.ceil(f1));
                                let pk = 0.0;
                                for (let s = s0; s < s1; s++) {
                                    const v = arr[s];
                                    if (v > pk) pk = v;
                                }
                                return pk;
                            }

                            ctx.save();
                            ctx.beginPath();
                            ctx.rect(0, clipY, w, clipH);
                            ctx.clip();

                            // Visual Beat Loop source slice highlight + rhythmic repeat tiles synced to Zoom & Scroll!
                            if (loopSec > 0.01 && loopPx > 1.5 && root.bars > 0 && startPx < zx + zw - 1) {
                                const srcX0 = startPx;
                                const srcX1 = Math.min(zx + zw, srcX0 + loopPx);
                                const srcW = Math.max(2.0, srcX1 - srcX0);

                                // Alternating subtle shading across repeated tiles so each N-beat clone reads cleanly
                                let repIdx = 1;
                                for (let tx = srcX0 + loopPx; tx < zx + zw - 0.5; tx += loopPx, repIdx++) {
                                    const tw = Math.min(loopPx, (zx + zw) - tx);
                                    if (tx + tw < 0 || tx > w) continue;
                                    if (repIdx % 2 === 1) {
                                        ctx.fillStyle = isA ? "rgba(90, 200, 250, 0.045)" : "rgba(30, 215, 96, 0.042)";
                                        ctx.fillRect(tx, clipY + 2, tw, clipH - 4);
                                    }
                                }

                                // Dashed repeat dividers at every loop boundary inside the transition box
                                if (loopPx >= 5.0) {
                                    ctx.save();
                                    ctx.setLineDash([3, 3]);
                                    ctx.strokeStyle = isA ? "rgba(90, 200, 250, 0.42)" : "rgba(30, 215, 96, 0.42)";
                                    ctx.lineWidth = 1.0;
                                    for (let rx = srcX0 + loopPx; rx < zx + zw - 1; rx += loopPx) {
                                        if (rx < -4 || rx > w + 4) continue;
                                        ctx.beginPath();
                                        ctx.moveTo(rx, clipY + 2);
                                        ctx.lineTo(rx, clipY + clipH - 2);
                                        ctx.stroke();
                                    }
                                    ctx.restore();
                                }

                                // Highlighted 1st captured slice (Spotify Mix capture frame + top/bottom rail caps)
                                ctx.fillStyle = isA ? "rgba(90, 200, 250, 0.19)" : "rgba(30, 215, 96, 0.18)";
                                ctx.fillRect(srcX0, clipY + 1, srcW, clipH - 2);
                                ctx.strokeStyle = isA ? "rgba(90, 200, 250, 0.92)" : "rgba(30, 215, 96, 0.92)";
                                ctx.lineWidth = 1.8;
                                ctx.strokeRect(srcX0 + 0.9, clipY + 1.5, Math.max(1.5, srcW - 1.8), clipH - 3.0);
                                ctx.fillStyle = isA ? "#5AC8FA" : "#1ED760";
                                ctx.fillRect(srcX0, clipY + 1, srcW, 2.5);
                                ctx.fillRect(srcX0, clipY + clipH - 3.5, srcW, 2.5);
                            }

                            const dtPerCol = stepPx / pxPerSec;
                            const barW = 1.25;
                            const activeWin = Math.max(0.0, winSec - startDt);
                            const remLoop = (loopSec > 0.01) ? (activeWin % loopSec) : 0.0;
                            const postBReleaseOffset = (loopSec > 0.01)
                                ? ((activeWin <= loopSec) ? activeWin : ((remLoop < 1e-3 || loopSec - remLoop < 1e-3) ? loopSec : remLoop))
                                : winSec;

                            for (let x = 1.5; x < w - 1.5; x += stepPx) {
                                const inside = (root.bars > 0 && x >= zx && x <= zx + zw);
                                const dt = (x - zx) / pxPerSec;
                                let t = cueSec + dt;
                                let maxSliceT = dur;
                                let isCapturedSlice = false;
                                let isLoopedCopy = false;

                                if (inside && loopSec > 0.01 && dt >= startDt) {
                                    const relDt = dt - startDt;
                                    isCapturedSlice = (relDt < loopSec);
                                    isLoopedCopy = !isCapturedSlice;
                                    const localDt = relDt % loopSec;
                                    t = capStartSec + localDt;
                                    maxSliceT = Math.min(dur, capStartSec + loopSec);
                                } else if (!inside && !isA && root.bars > 0 && loopSec > 0.01 && x > zx + zw) {
                                    // Deck B seamless Loop-In release: continues straight from end of captured N-beat slice!
                                    t = capStartSec + postBReleaseOffset + (dt - winSec);
                                }

                                if (t < 0 || t >= dur) continue;

                                const alpha = isCapturedSlice ? 1.0 : (isLoopedCopy ? 0.84 : (inside ? 0.94 : 0.24));
                                const ampVal = sampleBandAt(wf, t, dtPerCol, maxSliceT);
                                const totalA = Math.max(0.04, ampVal) * maxAmp;

                                if (hasBands) {
                                    const vLo = sampleBandAt(wfLo, t, dtPerCol, maxSliceT);
                                    const vMi = sampleBandAt(wfMi, t, dtPerCol, maxSliceT);
                                    const vHi = sampleBandAt(wfHi, t, dtPerCol, maxSliceT);
                                    const loA = Math.max(totalA, vLo * maxAmp * 1.02);
                                    const miA = Math.min(loA, Math.max(0.03, vMi * maxAmp * 0.78));
                                    const hiA = Math.min(miA, Math.max(0.02, vHi * maxAmp * 0.46));

                                    ctx.fillStyle = `rgba(54, 108, 235, ${alpha * 0.92})`;
                                    ctx.fillRect(x, centerY - loA, barW, loA * 2.0);

                                    ctx.fillStyle = `rgba(222, 138, 52, ${alpha})`;
                                    ctx.fillRect(x, centerY - miA, barW, miA * 2.0);

                                    ctx.fillStyle = `rgba(255, 242, 218, ${alpha})`;
                                    ctx.fillRect(x, centerY - hiA, barW, hiA * 2.0);
                                } else {
                                    ctx.fillStyle = `rgba(230, 234, 242, ${alpha * 0.85})`;
                                    ctx.fillRect(x, centerY - totalA, barW, totalA * 2.0);
                                }
                            }

                            // Extended cue visual boundary markers: Track A EOF silence or Track B delayed 0:00 start!
                            if (isA && loopSec <= 0.01 && cueSec + winSec > dur) {
                                const eofX = zx + (dur - cueSec) * pxPerSec;
                                if (eofX >= 0 && eofX <= w) {
                                    ctx.fillStyle = "rgba(10, 12, 16, 0.45)";
                                    ctx.fillRect(eofX, clipY, Math.max(0, zx + zw - eofX), clipH);
                                    ctx.strokeStyle = "rgba(255, 255, 255, 0.42)";
                                    ctx.lineWidth = 1.2;
                                    ctx.setLineDash([4, 3]);
                                    ctx.beginPath(); ctx.moveTo(eofX, clipY); ctx.lineTo(eofX, clipY + clipH); ctx.stroke();
                                    ctx.setLineDash([]);
                                    ctx.fillStyle = "rgba(255, 255, 255, 0.70)";
                                    ctx.font = "bold 9px sans-serif";
                                    ctx.fillText("FIN A", eofX + 4, clipY + 22);
                                }
                            }
                            if (!isA && cueSec < -0.02) {
                                const startX = zx + (-cueSec) * pxPerSec;
                                if (startX >= 0 && startX <= w) {
                                    ctx.fillStyle = "rgba(10, 12, 16, 0.45)";
                                    ctx.fillRect(Math.max(0, zx), clipY, Math.max(0, startX - Math.max(0, zx)), clipH);
                                    ctx.strokeStyle = "rgba(99, 230, 154, 0.65)";
                                    ctx.lineWidth = 1.3;
                                    ctx.setLineDash([4, 3]);
                                    ctx.beginPath(); ctx.moveTo(startX, clipY); ctx.lineTo(startX, clipY + clipH); ctx.stroke();
                                    ctx.setLineDash([]);
                                    ctx.fillStyle = "rgba(99, 230, 154, 0.85)";
                                    ctx.font = "bold 9px sans-serif";
                                    ctx.fillText("0:00 B", startX + 4, clipY + 12);
                                }
                            }

                            // Crisp LOOP badge anchored to the captured 1st slice
                            if (loopSec > 0.01 && root.bars > 0) {
                                const numReps = Math.max(1, Math.round(activeWin / loopSec));
                                const lbl = "LOOP " + root.labelInList(MixLogic.LOOP_BEATS_OPTIONS, loopBeats)
                                    + (numReps > 1 ? (" ×" + numReps) : "");
                                ctx.font = "bold 9px sans-serif";
                                const tw = ctx.measureText(lbl).width + 10;
                                const bx = Math.max(4, Math.min(w - tw - 4, startPx + 4));
                                const by = isA ? (clipY + 14) : (clipY + 5);
                                ctx.fillStyle = isA ? "rgba(12, 28, 40, 0.92)" : "rgba(10, 30, 19, 0.92)";
                                ctx.fillRect(bx, by, tw, 14);
                                ctx.strokeStyle = isA ? "#5AC8FA" : "#1ED760";
                                ctx.lineWidth = 1.1;
                                ctx.strokeRect(bx, by, tw, 14);
                                ctx.fillStyle = isA ? "#A6E8FF" : "#8FF7B5";
                                ctx.fillText(lbl, bx + 5, by + 10);
                            }

                            ctx.restore();
                        }

                        drawDeckBackdropAndGrid(rATop, dH, true);
                        drawDeckBackdropAndGrid(rBTop, dH, false);
                        drawColorWave(root.analysisA, root.outCueSec, transA, pxPerSecA, topCenter, Math.max(16, (dH - 22) * 0.44), rATop, dH, Number(root.draft.loop_a_beats || 0), true);
                        drawColorWave(root.analysisB, root.inCueSec, transB, pxPerSecB, botCenter, Math.max(16, (dH - 18) * 0.44), rBTop, dH, Number(root.draft.loop_b_beats || 0), false);
                    }
                }

                // ── LAYER 2: LIGHTWEIGHT INTERACTIVE CURVES + Y=0.5 DASHED LINE + SNAP MAGNET GUIDE + NODES ──
                Canvas {
                    id: curveLayerCanvas
                    anchors.fill: parent
                    z: 2
                    visible: !root.loading && root.loadError.length === 0 && root.bars > 0

                    onPaint: {
                        const ctx = getContext("2d");
                        ctx.clearRect(0, 0, width, height);
                        if (!root.draft?.curves) return;

                        const w = width;
                        const zx0 = waveFrame.tToX(0.0);
                        const zx1 = waveFrame.tToX(1.0);
                        const curves = root.draft.curves;
                        const tool = root.canvasTool;

                        function drawDeckCurves(isA, clipTop, clipH, yTop, yBot) {
                            ctx.save();
                            ctx.beginPath();
                            ctx.rect(0, clipTop, w, clipH);
                            ctx.clip();

                            // Subtle horizontal dashed line at Y = 0.5 neutral center when editing EQ or Filter
                            if (tool === "eq" || tool === "filter") {
                                ctx.save();
                                ctx.strokeStyle = "rgba(255, 255, 255, 0.34)";
                                ctx.lineWidth = 1;
                                ctx.setLineDash([4, 4]);
                                const midY = 0.5 * (yTop + yBot);
                                ctx.beginPath();
                                ctx.moveTo(Math.max(0, zx0), midY);
                                ctx.lineTo(Math.min(w, zx1), midY);
                                ctx.stroke();
                                ctx.restore();
                            }

                            // Subtle vertical magnet guide line on snapped grid line while dragging a node!
                            const deckNum = isA ? 1 : 2;
                            if (tool !== "cue" && root.snapGuideDeck === deckNum && root.snapGuideT >= 0.0 && root.snapStepT() > 0.0) {
                                const gx = waveFrame.tToX(root.snapGuideT);
                                if (gx >= 0 && gx <= w) {
                                    const guideCol = String(root.deckToolColor(isA));
                                    ctx.save();
                                    ctx.strokeStyle = guideCol;
                                    ctx.globalAlpha = 0.55;
                                    ctx.lineWidth = 1.4;
                                    ctx.setLineDash([4, 3]);
                                    ctx.beginPath();
                                    ctx.moveTo(gx, clipTop + 2);
                                    ctx.lineTo(gx, clipTop + clipH - 2);
                                    ctx.stroke();
                                    ctx.setLineDash([]);
                                    // Crisp magnet indicator diamond at top edge of deck region
                                    ctx.fillStyle = guideCol;
                                    ctx.globalAlpha = 0.92;
                                    ctx.beginPath();
                                    ctx.moveTo(gx, clipTop + 3);
                                    ctx.lineTo(gx + 4, clipTop + 7);
                                    ctx.lineTo(gx, clipTop + 11);
                                    ctx.lineTo(gx - 4, clipTop + 7);
                                    ctx.closePath();
                                    ctx.fill();
                                    ctx.restore();
                                }
                            }

                            // Exact segment-by-segment polyline tracer (100% mathematically passes through EVERY node center at all zooms!)
                            function traceSegmentPath(orderedPts, defInterp) {
                                const spanY = Math.max(1.0, yBot - yTop);
                                const isCanonFall = (defInterp === "cosine" && orderedPts.length === 3
                                    && Math.abs(orderedPts[0][0]) <= 1e-3 && Math.abs(orderedPts[1][0] - 0.5) <= 1e-3 && Math.abs(orderedPts[2][0] - 1.0) <= 1e-3
                                    && Math.abs(orderedPts[1][1] - 0.707) <= 0.005
                                    && Math.abs(orderedPts[0][1] - 1.0) <= 1e-3 && Math.abs(orderedPts[2][1]) <= 1e-3);
                                const isCanonRise = (defInterp === "cosine" && orderedPts.length === 3
                                    && Math.abs(orderedPts[0][0]) <= 1e-3 && Math.abs(orderedPts[1][0] - 0.5) <= 1e-3 && Math.abs(orderedPts[2][0] - 1.0) <= 1e-3
                                    && Math.abs(orderedPts[1][1] - 0.707) <= 0.005
                                    && Math.abs(orderedPts[0][1]) <= 1e-3 && Math.abs(orderedPts[2][1] - 1.0) <= 1e-3);

                                ctx.beginPath();
                                for (let i = 0; i < orderedPts.length - 1; i++) {
                                    const t0 = Number(orderedPts[i][0]);
                                    const y0 = Number(orderedPts[i][1]);
                                    const t1 = Number(orderedPts[i + 1][0]);
                                    const y1 = Number(orderedPts[i + 1][1]);
                                    const x0 = waveFrame.tToX(t0);
                                    const py0 = yBot - y0 * spanY;
                                    const x1 = waveFrame.tToX(t1);
                                    const py1 = yBot - y1 * spanY;
                                    const seg = (orderedPts[i].length >= 3 && orderedPts[i][2]) ? String(orderedPts[i][2]) : defInterp;

                                    if (i === 0) ctx.moveTo(x0, py0);

                                    if (t1 <= t0 + 1e-9) {
                                        ctx.lineTo(x1, py1);
                                        continue;
                                    }
                                    if (seg === "step") {
                                        // Exact square step: (x_i, y_i) -> (x_{i+1}, y_i) -> (x_{i+1}, y_{i+1})!
                                        ctx.lineTo(x1, py0);
                                        ctx.lineTo(x1, py1);
                                    } else if (seg === "linear") {
                                        ctx.lineTo(x1, py1);
                                    } else {
                                        const segSteps = Math.max(8, Math.min(48, Math.ceil(Math.abs(x1 - x0) / 5.0)));
                                        for (let s = 1; s <= segSteps; s++) {
                                            const u = s / segSteps;
                                            const ts = t0 + (t1 - t0) * u;
                                            let ys;
                                            if (isCanonFall) ys = Math.cos(Math.PI * 0.5 * ts);
                                            else if (isCanonRise) ys = Math.sin(Math.PI * 0.5 * ts);
                                            else if (seg === "cosine") ys = y0 + (y1 - y0) * (0.5 * (1.0 - Math.cos(Math.PI * u)));
                                            else ys = y0 + (y1 - y0) * (u * u * (3.0 - 2.0 * u));
                                            const px = (s === segSteps) ? x1 : waveFrame.tToX(ts);
                                            const py = (s === segSteps) ? py1 : (yBot - Math.max(0.0, Math.min(1.0, ys)) * spanY);
                                            ctx.lineTo(px, py);
                                        }
                                    }
                                }
                            }

                            function drawCurvePolyline(pts, defInterp, colStr, alpha, lineW, withGlow) {
                                if (!Array.isArray(pts) || pts.length < 2) return;
                                const ordered = MixLogic.sortCurveStable(pts, 0.5);
                                ctx.save();
                                ctx.lineJoin = "round";
                                ctx.lineCap = "round";
                                if (withGlow) {
                                    ctx.globalAlpha = 0.22;
                                    ctx.strokeStyle = colStr;
                                    ctx.lineWidth = lineW + 3.5;
                                    traceSegmentPath(ordered, defInterp);
                                    ctx.stroke();
                                }
                                ctx.globalAlpha = alpha;
                                ctx.strokeStyle = colStr;
                                ctx.lineWidth = lineW;
                                traceSegmentPath(ordered, defInterp);
                                ctx.stroke();
                                ctx.restore();
                            }

                            const p = isA ? "a" : "b";
                            const fxMeta = isA ? root.draft.fx_a : root.draft.fx_b;
                            const fxMeta2 = isA ? root.draft.fx_a_2 : root.draft.fx_b_2;
                            const fx1On = String(fxMeta?.type || "none") !== "none";
                            const fx2On = String(fxMeta2?.type || "none") !== "none";
                            const activeFxSlot = isA ? root.activeFxSlotA : root.activeFxSlotB;
                            const editingFx2 = (tool === "fx" && fx2On && activeFxSlot === 2);
                            const volInterp = String(curves.vol_interp || "smooth");
                            const eqKey = p + "_" + root.activeEqBand;

                            const opVol = (tool === "cue") ? 0.85 : (tool === "vol" ? 1.0 : 0.20);
                            const opEq  = (tool === "cue") ? 0.78 : (tool === "eq" ? 1.0 : 0.20);
                            const opFlt = (tool === "cue") ? 0.78 : (tool === "filter" ? 1.0 : 0.20);
                            const opFx  = (tool === "cue") ? 0.75 : (tool === "fx" ? 1.0 : 0.20);

                            // Inactive curves first (clearly subdued so active curve pops!)
                            if (tool !== "fx") {
                                if (fx1On) drawCurvePolyline(curves["fx_" + p], "smooth", String(root.colFxSendCurve), opFx, 1.4, false);
                                if (fx2On) drawCurvePolyline(curves["fx_" + p + "_2"], "smooth", String(root.colFxSendCurve2), opFx, 1.4, false);
                            } else if (editingFx2 && fx1On) {
                                drawCurvePolyline(curves["fx_" + p], "smooth", String(root.colFxSendCurve), 0.36, 1.5, false);
                            } else if (!editingFx2 && fx2On) {
                                drawCurvePolyline(curves["fx_" + p + "_2"], "smooth", String(root.colFxSendCurve2), 0.36, 1.5, false);
                            }
                            if (tool !== "filter") {
                                drawCurvePolyline(curves["filter_" + p], "smooth", String(root.colFilterCurve), opFlt, 1.45, false);
                            }
                            if (tool !== "eq") {
                                drawCurvePolyline(curves[eqKey], "smooth", String(root.colEqCurve), opEq, 1.45, false);
                            }
                            if (tool !== "vol") {
                                drawCurvePolyline(curves["vol_" + p], volInterp, String(root.colVolCurve), opVol, 1.65, false);
                            }

                            // Subtle translucent C1 S-curve indicator for independent "Entrada suave" on Track B start
                            if (!isA && root.bars > 0 && !root.isNoMix && root.softEntryBeats > 0.0) {
                                const totalB = Math.max(1.0, root.bars * 4.0);
                                const softFrac = Math.min(1.0, root.softEntryBeats / totalB);
                                const winB = Math.max(0.5, root.beatmatchOn ? root.transSecB : root.transSecA);
                                const startT = root.inCueSec < -0.005 ? Math.min(0.95, -root.inCueSec / winB) : 0.0;
                                const endT = Math.min(1.0, startT + softFrac);
                                if (endT > startT + 1e-4) {
                                    const sx0 = waveFrame.tToX(startT);
                                    const sx1 = waveFrame.tToX(endT);
                                    const spanY = Math.max(1.0, yBot - yTop);
                                    const stepsS = Math.max(12, Math.min(36, Math.ceil((sx1 - sx0) / 3.0)));
                                    ctx.save();
                                    ctx.beginPath();
                                    ctx.moveTo(sx0, yBot);
                                    for (let si = 0; si <= stepsS; si++) {
                                        const u = si / stepsS;
                                        const sVal = 0.5 * (1.0 - Math.cos(Math.PI * u));
                                        const px = waveFrame.tToX(startT + (endT - startT) * u);
                                        const py = yBot - sVal * spanY;
                                        ctx.lineTo(px, py);
                                    }
                                    ctx.lineTo(sx1, yBot);
                                    ctx.closePath();
                                    ctx.fillStyle = "rgba(99, 230, 154, 0.14)";
                                    ctx.fill();

                                    ctx.beginPath();
                                    for (let si = 0; si <= stepsS; si++) {
                                        const u = si / stepsS;
                                        const sVal = 0.5 * (1.0 - Math.cos(Math.PI * u));
                                        const px = waveFrame.tToX(startT + (endT - startT) * u);
                                        const py = yBot - sVal * spanY;
                                        if (si === 0) ctx.moveTo(px, py);
                                        else ctx.lineTo(px, py);
                                    }
                                    ctx.strokeStyle = "rgba(99, 230, 154, 0.72)";
                                    ctx.lineWidth = 1.5;
                                    ctx.setLineDash([4, 3]);
                                    ctx.stroke();
                                    ctx.setLineDash([]);
                                    ctx.restore();
                                }
                            }

                            // Active curve at 100% opacity + glow + nodes ALWAYS on top!
                            if (tool !== "cue") {
                                const hCol = String(root.deckToolColor(isA));
                                const pts = root.activeCurvePoints(isA);
                                const defI = root.activeCurveDefaultInterp();
                                const isTarget = (root.curveTarget === "both") || (root.curveTarget === (isA ? "A" : "B"));

                                drawCurvePolyline(pts, defI, hCol, isTarget ? 1.0 : 0.82, isTarget ? 2.8 : 2.3, isTarget);

                                for (let i = 0; i < pts.length; i++) {
                                    const px = waveFrame.tToX(Number(pts[i][0]));
                                    if (px < -12 || px > w + 12) continue;
                                    const py = yBot - Number(pts[i][1]) * (yBot - yTop);
                                    const isHov = (root.hoveredDeck === deckNum && root.hoveredNode === i);
                                    const isEnd = (i === 0 || i === pts.length - 1);
                                    const r = isHov ? 7.8 : (isEnd ? 6.5 : 5.6);

                                    // Crisp dark backdrop halo for readability over bright waveforms
                                    ctx.beginPath();
                                    ctx.arc(px, py, r + 1.5, 0, Math.PI * 2);
                                    ctx.fillStyle = "rgba(16, 18, 22, 0.85)";
                                    ctx.fill();

                                    ctx.beginPath();
                                    ctx.arc(px, py, r, 0, Math.PI * 2);
                                    ctx.fillStyle = isHov ? hCol : "#141518";
                                    ctx.fill();
                                    ctx.lineWidth = isEnd ? 2.6 : 2.2;
                                    ctx.strokeStyle = isHov ? "#FFFFFF" : (isEnd ? "#F4F7FC" : hCol);
                                    ctx.stroke();

                                    // Subtle center dot on endpoints so extremes t=0 and t=1 stand out clearly
                                    if (isEnd && !isHov) {
                                        ctx.beginPath();
                                        ctx.arc(px, py, 2.2, 0, Math.PI * 2);
                                        ctx.fillStyle = hCol;
                                        ctx.fill();
                                    }
                                }
                            }

                            ctx.restore();
                        }

                        drawDeckCurves(true,  waveFrame.regionATop, waveFrame.deckH, waveFrame.curveATop, waveFrame.curveABottom);
                        drawDeckCurves(false, waveFrame.regionBTop, waveFrame.deckH, waveFrame.curveBTop, waveFrame.curveBBottom);
                    }
                }

                // ── LAYER 3: SYNCHRONIZED PLAYHEAD SEGMENTS (TRACK A & TRACK B — ZERO CANVAS REPAINTS!) ──
                Rectangle {
                    id: playheadLineA
                    z: 3
                    visible: !root.loading && MusicMix.previewPlaying && waveFrame.playheadX >= 0 && waveFrame.playheadX <= waveFrame.width
                    width: 2.5
                    y: waveFrame.regionATop
                    height: waveFrame.deckH
                    color: root.colPlayhead
                    x: waveFrame.playheadX - width * 0.5
                }
                Rectangle {
                    id: playheadLineB
                    z: 3
                    visible: !root.loading && MusicMix.previewPlaying && waveFrame.playheadX >= 0 && waveFrame.playheadX <= waveFrame.width
                    width: 2.5
                    y: waveFrame.regionBTop
                    height: waveFrame.deckH
                    color: root.colPlayhead
                    x: waveFrame.playheadX - width * 0.5
                }

                // Reusable isolated pointer handler per deck region (Bug 2 + Bug 3 + Bug 4 + Bug 5)
                component DeckRegionPointer: MouseArea {
                    id: dPtr
                    property bool isDeckA: true
                    property real yTopLocal: 10
                    property real yBotLocal: 80
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.AllButtons
                    preventStealing: true
                    cursorShape: root.canvasTool === "cue"
                        ? (pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor)
                        : ((root.hoveredDeck === (isDeckA ? 1 : 2) && root.hoveredNode >= 0) ? Qt.PointingHandCursor : Qt.CrossCursor)

                    property int grabbedNode: -1
                    property int grabbedCount: 0
                    property bool undoPushedForDrag: false
                    property real startX: 0
                    property real startCue: 0
                    property real pxPerSec: 20

                    function cancelActiveDrag(): void {
                        grabbedNode = -1;
                        grabbedCount = 0;
                        undoPushedForDrag = false;
                    }

                    function hitTestNode(mx: real, my: real): int {
                        const pts = root.activeCurvePoints(dPtr.isDeckA);
                        if (!pts || pts.length === 0) return -1;
                        const yT = dPtr.yTopLocal;
                        const yB = dPtr.yBotLocal;
                        const spanY = Math.max(1.0, yB - yT);
                        // 1. Absolute priority: endpoints t=0.0 and t=1.0 with generous 20px grab radius!
                        let bestEnd = -1;
                        let bestEndD = 20.0;
                        for (const ei of [0, pts.length - 1]) {
                            if (ei < 0 || ei >= pts.length) continue;
                            const px = waveFrame.tToX(Number(pts[ei][0]));
                            const py = yB - Number(pts[ei][1]) * spanY;
                            const d = Math.hypot(mx - px, my - py);
                            if (d < bestEndD) { bestEndD = d; bestEnd = ei; }
                        }
                        if (bestEnd >= 0) return bestEnd;
                        // 2. Interior nodes (15px comfortable grab radius)
                        let bestIdx = -1;
                        let bestD = 15.0;
                        for (let i = 1; i < pts.length - 1; i++) {
                            const px = waveFrame.tToX(Number(pts[i][0]));
                            const py = yB - Number(pts[i][1]) * spanY;
                            const d = Math.hypot(mx - px, my - py);
                            if (d < bestD) { bestD = d; bestIdx = i; }
                        }
                        return bestIdx;
                    }

                    onWheel: wheel => {
                        wheel.accepted = true;
                        if (root.loading || !root.draft) return;
                        if (wheel.modifiers & Qt.ControlModifier) {
                            const dir = wheel.angleDelta.y > 0 ? 1 : (wheel.angleDelta.y < 0 ? -1 : 0);
                            if (dir !== 0) waveFrame.stepZoomAnchored(dir, wheel.x);
                            return;
                        }
                        if (waveFrame.maxScrollX > 0.5) {
                            const delta = Math.abs(wheel.angleDelta.x) > Math.abs(wheel.angleDelta.y)
                                ? -wheel.angleDelta.x * 0.65
                                : -wheel.angleDelta.y * 0.65;
                            waveFrame.panScroll(delta);
                        }
                    }

                    onPressed: mouse => {
                        mouse.accepted = true;
                        if (root.loading || !root.draft) return;
                        root.forceActiveFocus();
                        root.markDeckInteracted(dPtr.isDeckA ? "A" : "B");
                        undoPushedForDrag = false;

                        // MODE A: "Mover onda" -> ONLY slide this deck's waveform!
                        if (root.canvasTool === "cue") {
                            if (mouse.button !== Qt.LeftButton) return;
                            cancelActiveDrag();
                            startX = mouse.x;
                            startCue = dPtr.isDeckA ? root.outCueSec : root.inCueSec;
                            const transSec = Math.max(0.5, (dPtr.isDeckA || !root.beatmatchOn)
                                ? (root.bars > 0 ? root.transSecA : root.barSecA)
                                : (root.bars > 0 ? root.transSecB : root.barSecB));
                            pxPerSec = Math.max(4.0, waveFrame.transSpanW / transSec);
                            return;
                        }

                        // MODE B: "Curva *" -> ONLY edit this deck's active curve nodes!
                        if (root.bars <= 0) return;
                        const pts = root.activeCurvePoints(dPtr.isDeckA);
                        const hitIdx = hitTestNode(mouse.x, mouse.y);

                        // Explicit deletion via right-click on interior nodes only!
                        if (mouse.button === Qt.RightButton) {
                            if (hitIdx > 0 && hitIdx < pts.length - 1) {
                                root.deleteControlPoint(dPtr.isDeckA, hitIdx);
                                root.hoveredDeck = 0;
                                root.hoveredNode = -1;
                            }
                            cancelActiveDrag();
                            return;
                        }

                        if (mouse.button !== Qt.LeftButton) return;

                        if (hitIdx >= 0) {
                            grabbedNode = hitIdx;
                            grabbedCount = pts.length;
                            return;
                        }

                        // Edge dead zones near t=0.0 and t=1.0: NEVER create a duplicate node!
                        // Redirect directly to dragging endpoint 0 or endpoint last smoothly in Y!
                        const x0 = waveFrame.tToX(0.0);
                        const x1 = waveFrame.tToX(1.0);
                        const deadZonePx = Math.max(12.0, (0.015 / Math.max(1.0, root.waveZoom)) * waveFrame.transSpanW);
                        const spanY = Math.max(1.0, dPtr.yBotLocal - dPtr.yTopLocal);
                        const clickY = (dPtr.yBotLocal - mouse.y) / spanY;
                        const freeY = Boolean(mouse.modifiers & Qt.ShiftModifier) || root.shiftHeld;

                        if (pts.length >= 2 && Math.abs(mouse.x - x0) <= Math.max(20.0, deadZonePx)) {
                            grabbedNode = 0;
                            grabbedCount = pts.length;
                            root.updateControlPoint(dPtr.isDeckA, 0, 0.0, clickY, true, freeY);
                            undoPushedForDrag = true;
                            return;
                        }
                        if (pts.length >= 2 && Math.abs(mouse.x - x1) <= Math.max(20.0, deadZonePx)) {
                            const lastIdx = pts.length - 1;
                            grabbedNode = lastIdx;
                            grabbedCount = pts.length;
                            root.updateControlPoint(dPtr.isDeckA, lastIdx, 1.0, clickY, true, freeY);
                            undoPushedForDrag = true;
                            return;
                        }

                        // Click near active curve strictly outside edge dead zones -> insert interior node!
                        if (mouse.x > x0 + deadZonePx && mouse.x < x1 - deadZonePx) {
                            const nt = waveFrame.xToT(mouse.x);
                            const curveY = MixLogic.evalCurve(pts, nt, root.activeCurveDefaultInterp(), 0.5);
                            const linePy = dPtr.yBotLocal - curveY * spanY;
                            if (Math.abs(mouse.y - linePy) <= 16.0) {
                                const ins = root.insertControlPoint(dPtr.isDeckA, nt, clickY);
                                if (ins >= 0) {
                                    grabbedNode = ins;
                                    grabbedCount = root.activeCurvePoints(dPtr.isDeckA).length;
                                    undoPushedForDrag = true;
                                }
                            }
                        }
                    }

                    onDoubleClicked: mouse => {
                        mouse.accepted = true;
                        if (root.loading || !root.draft || root.canvasTool === "cue" || root.bars <= 0) return;
                        if (mouse.button !== Qt.LeftButton) return;
                        const pts = root.activeCurvePoints(dPtr.isDeckA);
                        const hitIdx = hitTestNode(mouse.x, mouse.y);
                        if (hitIdx > 0 && hitIdx < pts.length - 1) {
                            root.deleteControlPoint(dPtr.isDeckA, hitIdx);
                            root.hoveredDeck = 0;
                            root.hoveredNode = -1;
                            cancelActiveDrag();
                        }
                    }

                    onPositionChanged: mouse => {
                        if (root.loading || !root.draft) return;
                        const deckNum = dPtr.isDeckA ? 1 : 2;

                        if (!pressed) {
                            if (root.canvasTool !== "cue" && root.bars > 0) {
                                const h = hitTestNode(mouse.x, mouse.y);
                                const nd = h >= 0 ? deckNum : 0;
                                if (nd !== root.hoveredDeck || h !== root.hoveredNode) {
                                    root.hoveredDeck = nd;
                                    root.hoveredNode = h;
                                    root.repaintCurves();
                                }
                            } else if (root.hoveredDeck === deckNum && root.hoveredNode !== -1) {
                                root.hoveredDeck = 0;
                                root.hoveredNode = -1;
                                root.repaintCurves();
                            }
                            return;
                        }

                        if (root.canvasTool === "cue") {
                            if (!(mouse.buttons & Qt.LeftButton)) return;
                            if (!undoPushedForDrag) { root.pushUndoSnapshot(); undoPushedForDrag = true; }
                            const dx = mouse.x - startX;
                            const rawCue = startCue - (dx / pxPerSec);
                            const free = Boolean(mouse.modifiers & Qt.ShiftModifier) || root.shiftHeld;
                            const snapped = root.snapCue(rawCue, dPtr.isDeckA ? root.analysisA : root.analysisB, free, dPtr.isDeckA);
                            if (dPtr.isDeckA) root.applyDraftPatch({ out_start_sec: snapped }, false, true);
                            else root.applyDraftPatch({ in_start_sec: snapped }, false, true);
                            return;
                        }

                        if (grabbedNode >= 0) {
                            const curPts = root.activeCurvePoints(dPtr.isDeckA);
                            if (grabbedNode >= curPts.length || (grabbedCount > 0 && curPts.length !== grabbedCount)) {
                                cancelActiveDrag();
                                return;
                            }
                            const spanY = Math.max(1.0, dPtr.yBotLocal - dPtr.yTopLocal);
                            const nx = waveFrame.xToT(mouse.x);
                            const ny = (dPtr.yBotLocal - mouse.y) / spanY;
                            const freeY = Boolean(mouse.modifiers & Qt.ShiftModifier) || root.shiftHeld;
                            root.updateControlPoint(dPtr.isDeckA, grabbedNode, nx, ny, !undoPushedForDrag, freeY);
                            undoPushedForDrag = true;
                            if (root.hoveredDeck !== deckNum || root.hoveredNode !== grabbedNode) {
                                root.hoveredDeck = deckNum;
                                root.hoveredNode = grabbedNode;
                            }
                        }
                    }

                    onReleased: mouse => {
                        mouse.accepted = true;
                        cancelActiveDrag();
                        if (root.snapGuideT >= 0.0 || root.snapGuideDeck !== 0) {
                            root.snapGuideT = -1.0;
                            root.snapGuideDeck = 0;
                            root.repaintCurves();
                        }
                        if (!containsMouse && root.hoveredDeck === (dPtr.isDeckA ? 1 : 2)) {
                            root.hoveredDeck = 0;
                            root.hoveredNode = -1;
                            root.repaintCurves();
                        }
                    }

                    onCanceled: {
                        cancelActiveDrag();
                        if (root.snapGuideT >= 0.0 || root.snapGuideDeck !== 0) {
                            root.snapGuideT = -1.0;
                            root.snapGuideDeck = 0;
                            root.repaintCurves();
                        }
                        if (root.hoveredDeck === (dPtr.isDeckA ? 1 : 2)) {
                            root.hoveredDeck = 0;
                            root.hoveredNode = -1;
                            root.repaintCurves();
                        }
                    }

                    onExited: {
                        if (!pressed && root.hoveredDeck === (dPtr.isDeckA ? 1 : 2) && root.hoveredNode !== -1) {
                            root.hoveredDeck = 0;
                            root.hoveredNode = -1;
                            root.repaintCurves();
                        }
                    }
                }

                // Reusable lateral nudge pill (< / >) for "Mover onda" mode (1 beat normal, 1/4 beat with Shift)
                component WaveNudgeButton: Rectangle {
                    id: nudgeBtn
                    property bool isDeckA: true
                    property int direction: -1   // -1 = wave left (+step cue), +1 = wave right (-step cue)
                    readonly property bool deckActive: root.lastSelectedDeck === (isDeckA ? "A" : "B")
                    width: 26
                    height: 38
                    radius: 13
                    color: nudgeMa.pressed
                        ? MusicStyle.colPrimary
                        : (nudgeMa.containsMouse
                            ? Qt.rgba(MusicStyle.colPrimary.r, MusicStyle.colPrimary.g, MusicStyle.colPrimary.b, 0.28)
                            : Qt.rgba(0.09, 0.10, 0.13, 0.86))
                    border.width: 1
                    border.color: nudgeMa.containsMouse
                        ? MusicStyle.colPrimary
                        : (deckActive ? Qt.rgba(MusicStyle.colPrimary.r, MusicStyle.colPrimary.g, MusicStyle.colPrimary.b, 0.45) : Qt.rgba(1, 1, 1, 0.18))

                    MusicIcon {
                        anchors.centerIn: parent
                        symbol: nudgeBtn.direction < 0 ? "chevron_left" : "chevron_right"
                        size: 18
                        color: nudgeMa.pressed ? MusicStyle.colOnPrimary : "#F2F4F8"
                    }

                    MouseArea {
                        id: nudgeMa
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.AllButtons
                        preventStealing: true
                        cursorShape: Qt.PointingHandCursor
                        onPressed: mouse => { mouse.accepted = true; }
                        onWheel: wheel => { wheel.accepted = true; }
                        onClicked: mouse => {
                            mouse.accepted = true;
                            if (mouse.button !== Qt.LeftButton) return;
                            const fine = Boolean(mouse.modifiers & Qt.ShiftModifier) || root.shiftHeld;
                            root.nudgeWaveCue(nudgeBtn.isDeckA, nudgeBtn.direction, fine);
                        }
                    }
                }

                // ── REGION 1: TOP TRACK A INTERACTIVE SURFACE ──
                Item {
                    id: deckARegion
                    x: 0
                    y: waveFrame.regionATop
                    width: waveFrame.width
                    height: waveFrame.deckH
                    z: 4
                    clip: true

                    DeckRegionPointer {
                        id: deckAPointer
                        isDeckA: true
                        yTopLocal: waveFrame.curveATop - waveFrame.regionATop
                        yBotLocal: waveFrame.curveABottom - waveFrame.regionATop
                    }

                    WaveNudgeButton {
                        visible: !root.loading && root.loadError.length === 0 && root.canvasTool === "cue"
                        isDeckA: true
                        direction: -1
                        anchors.left: parent.left
                        anchors.leftMargin: 6
                        anchors.verticalCenter: parent.verticalCenter
                        z: 6
                    }
                    WaveNudgeButton {
                        visible: !root.loading && root.loadError.length === 0 && root.canvasTool === "cue"
                        isDeckA: true
                        direction: 1
                        anchors.right: parent.right
                        anchors.rightMargin: 6
                        anchors.verticalCenter: parent.verticalCenter
                        z: 6
                    }
                }

                // ── REGION 2: DEDICATED ~44px CENTRAL BAND (Play/Stop & Central References ONLY!) ──
                Rectangle {
                    id: centerControlBand
                    x: 0
                    y: waveFrame.centerTop
                    width: waveFrame.width
                    height: waveFrame.centerBandH
                    z: 5
                    color: Qt.rgba(0.08, 0.09, 0.11, 0.96)

                    // Top & bottom subtle borders separating Region 1, Region 2, and Region 3 unmistakably
                    Rectangle { anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right; height: 1; color: Qt.rgba(1, 1, 1, 0.13) }
                    Rectangle { anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right; height: 1; color: Qt.rgba(1, 1, 1, 0.13) }

                    // Center band event blocker (never allows curve clicks/drags inside central region)
                    MouseArea {
                        anchors.fill: parent
                        z: 0
                        acceptedButtons: Qt.AllButtons
                        hoverEnabled: true
                        preventStealing: true
                        onPressed: mouse => { mouse.accepted = true; root.forceActiveFocus(); }
                        onWheel: wheel => {
                            wheel.accepted = true;
                            if (wheel.modifiers & Qt.ControlModifier) {
                                const dir = wheel.angleDelta.y > 0 ? 1 : (wheel.angleDelta.y < 0 ? -1 : 0);
                                if (dir !== 0) waveFrame.stepZoomAnchored(dir, wheel.x);
                            } else if (waveFrame.maxScrollX > 0.5) {
                                const delta = Math.abs(wheel.angleDelta.x) > Math.abs(wheel.angleDelta.y)
                                    ? -wheel.angleDelta.x * 0.65
                                    : -wheel.angleDelta.y * 0.65;
                                waveFrame.panScroll(delta);
                            }
                        }
                    }

                    // Visual Beat Alignment Meter in "Mover onda" mode (Deck A ticks top vs Deck B ticks bottom; never obstructs Play!)
                    Canvas {
                        id: beatAlignCanvas
                        anchors.fill: parent
                        z: 1
                        visible: !root.loading && root.loadError.length === 0 && root.canvasTool === "cue" && root.bars > 0
                        onWidthChanged: requestPaint()
                        onHeightChanged: requestPaint()
                        onVisibleChanged: if (visible) requestPaint()

                        onPaint: {
                            const ctx = getContext("2d");
                            ctx.clearRect(0, 0, width, height);
                            if (!root.analysisA || !root.analysisB || root.bars <= 0) return;

                            const w = width;
                            const h = height;
                            const cx = w * 0.5;
                            const playSafeHalf = MusicMix.previewPlaying ? 102 : 42;
                            const leftSafe = 112;
                            const rightSafe = w - 168;
                            const winA = Math.max(0.5, root.transSecA);
                            const winB = root.beatmatchOn ? Math.max(0.5, root.transSecB) : winA;

                            function inSafeLane(x) {
                                return x >= leftSafe && x <= rightSafe && Math.abs(x - cx) > playSafeHalf;
                            }

                            const bA = root.analysisA.beats || [];
                            const bB = root.analysisB.beats || [];
                            const dbA = root.analysisA.downbeats || [];
                            const dbB = root.analysisB.downbeats || [];
                            const projA = root.projectedWindowBeats(bA, root.outCueSec, winA, Number(root.draft?.loop_a_beats || 0), true);
                            const projB = root.projectedWindowBeats(bB, root.inCueSec, winB, Number(root.draft?.loop_b_beats || 0), false);
                            let xsA = [];
                            let xsB = [];

                            for (let i = 0; i < projA.length; i++) {
                                const nt = projA[i].nt;
                                const x = waveFrame.tToX(nt);
                                if (!inSafeLane(x)) continue;
                                const isDb = dbA.some(d => Math.abs(d - projA[i].srcTime) < 0.08);
                                xsA.push({ x: x, isDb: isDb });
                                ctx.strokeStyle = isDb ? "#7BD5FF" : "rgba(90, 200, 250, 0.58)";
                                ctx.lineWidth = isDb ? 2.0 : 1.2;
                                ctx.beginPath();
                                ctx.moveTo(x, 2);
                                ctx.lineTo(x, isDb ? 13 : 9);
                                ctx.stroke();
                            }

                            for (let j = 0; j < projB.length; j++) {
                                const nt = projB[j].nt;
                                const x = waveFrame.tToX(nt);
                                if (!inSafeLane(x)) continue;
                                const isDb = dbB.some(d => Math.abs(d - projB[j].srcTime) < 0.08);
                                xsB.push({ x: x, isDb: isDb });
                                ctx.strokeStyle = isDb ? "#63E69A" : "rgba(30, 215, 96, 0.58)";
                                ctx.lineWidth = isDb ? 2.0 : 1.2;
                                ctx.beginPath();
                                ctx.moveTo(x, h - 2);
                                ctx.lineTo(x, h - (isDb ? 13 : 9));
                                ctx.stroke();
                            }

                            // Highlight aligned beat pairs (within ~3.5 px -> kicks locked!)
                            for (let k = 0; k < xsA.length; k++) {
                                for (let m = 0; m < xsB.length; m++) {
                                    if (Math.abs(xsA[k].x - xsB[m].x) <= 4.0) {
                                        const mx = 0.5 * (xsA[k].x + xsB[m].x);
                                        ctx.strokeStyle = "rgba(30, 215, 96, 0.85)";
                                        ctx.lineWidth = 1.6;
                                        ctx.beginPath();
                                        ctx.moveTo(mx, 10);
                                        ctx.lineTo(mx, h - 10);
                                        ctx.stroke();
                                        ctx.fillStyle = "#1ED760";
                                        ctx.beginPath();
                                        ctx.arc(mx, h * 0.5, 2.4, 0, Math.PI * 2);
                                        ctx.fill();
                                        break;
                                    }
                                }
                            }
                        }
                    }

                    // Left central deck reference indicator (differentiates Pista A above / Pista B below without touching waves!)
                    Row {
                        visible: !root.loading && root.loadError.length === 0
                        anchors.left: parent.left
                        anchors.leftMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        z: 2
                        spacing: 6

                        Rectangle {
                            height: 24
                            implicitWidth: Math.ceil(refALbl.implicitWidth) + 20
                            width: implicitWidth
                            radius: 6
                            color: root.lastSelectedDeck === "A" ? "#2E3138" : Qt.rgba(1, 1, 1, 0.05)
                            border.width: 1
                            border.color: root.lastSelectedDeck === "A" ? Qt.rgba(1, 1, 1, 0.30) : Qt.rgba(1, 1, 1, 0.10)
                            MusicText {
                                id: refALbl
                                anchors.centerIn: parent
                                wrapMode: Text.NoWrap
                                text: "▲ A"
                                color: root.lastSelectedDeck === "A" ? "#FFFFFF" : root.colTextMuted
                                font.pixelSize: 10
                                font.weight: Font.Bold
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                preventStealing: true
                                onClicked: root.markDeckInteracted("A")
                            }
                        }

                        Rectangle {
                            height: 24
                            implicitWidth: Math.ceil(refBLbl.implicitWidth) + 20
                            width: implicitWidth
                            radius: 6
                            color: root.lastSelectedDeck === "B" ? "#2E3138" : Qt.rgba(1, 1, 1, 0.05)
                            border.width: 1
                            border.color: root.lastSelectedDeck === "B" ? Qt.rgba(1, 1, 1, 0.30) : Qt.rgba(1, 1, 1, 0.10)
                            MusicText {
                                id: refBLbl
                                anchors.centerIn: parent
                                wrapMode: Text.NoWrap
                                text: "▼ B"
                                color: root.lastSelectedDeck === "B" ? "#FFFFFF" : root.colTextMuted
                                font.pixelSize: 10
                                font.weight: Font.Bold
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                preventStealing: true
                                onClicked: root.markDeckInteracted("B")
                            }
                        }
                    }

                    // Centered Play/Stop Button + Live `Bar X.Y / N` Counter (strictly inside Region 2!)
                    Row {
                        visible: !root.loading && root.loadError.length === 0
                        anchors.centerIn: parent
                        z: 3
                        spacing: 8

                        AbstractButton {
                            id: centerPlayBtn
                            implicitWidth: 54; implicitHeight: 32; hoverEnabled: true
                            onClicked: root.togglePreview()
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            background: Rectangle {
                                radius: 16
                                color: centerPlayBtn.hovered ? "#2A2E37" : "#1B1E24"
                                border.width: 1.5
                                border.color: MusicMix.previewPlaying ? root.colPlayhead : "rgba(255,255,255,0.28)"
                            }
                            contentItem: MusicIcon {
                                anchors.centerIn: parent
                                symbol: MusicMix.previewPlaying ? "stop" : "play_arrow"
                                size: 20
                                color: MusicMix.previewPlaying ? root.colPlayhead : "#FFFFFF"
                            }
                        }

                        Rectangle {
                            visible: MusicMix.previewPlaying && root.liveBarCounter.length > 0
                            anchors.verticalCenter: parent.verticalCenter
                            height: 24; implicitWidth: Math.ceil(barCntTxt.implicitWidth) + 22; width: implicitWidth; radius: 12
                            color: Qt.rgba(0.08, 0.10, 0.12, 0.92)
                            border.width: 1; border.color: root.colPlayhead
                            MusicText {
                                id: barCntTxt; anchors.centerIn: parent; wrapMode: Text.NoWrap
                                text: root.liveBarCounter
                                color: root.colPlayhead
                                font.pixelSize: 10; font.weight: Font.Bold
                            }
                        }
                    }

                    // Right central alignment badge / temporal reference
                    Row {
                        visible: !root.loading && root.loadError.length === 0
                        anchors.right: parent.right
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        z: 2
                        spacing: 6

                        Rectangle {
                            visible: root.canvasTool === "cue" && root.bars > 0 && root.beatAlignErrorMs >= 0
                            readonly property bool locked: root.beatAlignErrorMs <= 28
                            height: 24
                            implicitWidth: Math.ceil(alignLbl.implicitWidth) + 22
                            width: implicitWidth
                            radius: 12
                            color: locked ? Qt.rgba(30/255, 215/255, 96/255, 0.22) : Qt.rgba(1, 1, 1, 0.07)
                            border.width: 1
                            border.color: locked ? "#1ED760" : Qt.rgba(1, 1, 1, 0.16)
                            MusicText {
                                id: alignLbl
                                anchors.centerIn: parent
                                wrapMode: Text.NoWrap
                                text: parent.locked
                                    ? Translation.tr("✓ Bombos alineados")
                                    : Translation.tr("Desfase %1 ms").arg(root.beatAlignErrorMs)
                                color: parent.locked ? "#63E69A" : "#C2CAD6"
                                font.pixelSize: 10
                                font.weight: Font.Bold
                            }
                        }

                        MusicText {
                            visible: root.canvasTool !== "cue" || root.bars <= 0 || root.beatAlignErrorMs < 0
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.canvasTool === "cue"
                                ? (root.shiftHeld ? Translation.tr("< > 1/4 beat (Shift)") : Translation.tr("< > 1 beat · Shift: 1/4"))
                                : (root.bars > 0
                                    ? (root.bars + (root.bars === 1 ? " bar" : " bars") + " · " + root.labelInList(MixLogic.SNAP_OPTIONS, root.snapId))
                                    : Translation.tr("Sin transición"))
                            color: root.shiftHeld ? MusicStyle.colPrimary : "#9BA3B0"
                            font.pixelSize: 10
                            font.weight: Font.Medium
                        }
                    }
                }

                // ── REGION 3: BOTTOM TRACK B INTERACTIVE SURFACE ──
                Item {
                    id: deckBRegion
                    x: 0
                    y: waveFrame.regionBTop
                    width: waveFrame.width
                    height: waveFrame.deckH
                    z: 4
                    clip: true

                    DeckRegionPointer {
                        id: deckBPointer
                        isDeckA: false
                        yTopLocal: waveFrame.curveBTop - waveFrame.regionBTop
                        yBotLocal: waveFrame.curveBBottom - waveFrame.regionBTop
                    }

                    WaveNudgeButton {
                        visible: !root.loading && root.loadError.length === 0 && root.canvasTool === "cue"
                        isDeckA: false
                        direction: -1
                        anchors.left: parent.left
                        anchors.leftMargin: 6
                        anchors.verticalCenter: parent.verticalCenter
                        z: 6
                    }
                    WaveNudgeButton {
                        visible: !root.loading && root.loadError.length === 0 && root.canvasTool === "cue"
                        isDeckA: false
                        direction: 1
                        anchors.right: parent.right
                        anchors.rightMargin: 6
                        anchors.verticalCenter: parent.verticalCenter
                        z: 6
                    }
                }

                // ── HORIZONTAL SCROLLBAR (Visible when Zoom > 1x; synced with Single Source of Truth) ──
                Item {
                    id: waveHScrollBar
                    visible: !root.loading && root.loadError.length === 0 && waveFrame.maxScrollX > 1.0
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    y: waveFrame.regionBBottom + 4
                    height: 10
                    z: 7

                    Rectangle {
                        anchors.fill: parent
                        anchors.topMargin: 2
                        anchors.bottomMargin: 2
                        radius: 3
                        color: Qt.rgba(1, 1, 1, 0.08)

                        Rectangle {
                            id: hScrollThumb
                            readonly property real thumbW: Math.max(36, parent.width * (waveFrame.viewportW / Math.max(1.0, waveFrame.virtualW)))
                            readonly property real trackSpan: Math.max(1.0, parent.width - thumbW)
                            x: (waveFrame.scrollX / Math.max(1.0, waveFrame.maxScrollX)) * trackSpan
                            width: thumbW
                            height: parent.height
                            radius: 3
                            color: hScrollMa.pressed ? MusicStyle.colPrimary : (hScrollMa.containsMouse ? Qt.rgba(1, 1, 1, 0.48) : Qt.rgba(1, 1, 1, 0.30))
                        }
                    }

                    MouseArea {
                        id: hScrollMa
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.AllButtons
                        preventStealing: true
                        cursorShape: Qt.PointingHandCursor
                        property real dragStartMouseX: 0
                        property real dragStartScrollX: 0
                        onPressed: mouse => {
                            mouse.accepted = true;
                            if (mouse.button !== Qt.LeftButton) return;
                            if (mouse.x >= hScrollThumb.x && mouse.x <= hScrollThumb.x + hScrollThumb.width) {
                                dragStartMouseX = mouse.x;
                                dragStartScrollX = waveFrame.scrollX;
                            } else {
                                const frac = Math.max(0.0, Math.min(1.0, (mouse.x - hScrollThumb.width * 0.5) / hScrollThumb.trackSpan));
                                waveFrame.scrollX = frac * waveFrame.maxScrollX;
                                dragStartMouseX = mouse.x;
                                dragStartScrollX = waveFrame.scrollX;
                                root.repaintWaveBg();
                                root.repaintCurves();
                            }
                        }
                        onPositionChanged: mouse => {
                            if (!pressed || !(mouse.buttons & Qt.LeftButton)) return;
                            const dx = mouse.x - dragStartMouseX;
                            const nextScroll = dragStartScrollX + (dx / hScrollThumb.trackSpan) * waveFrame.maxScrollX;
                            waveFrame.scrollX = Math.max(0.0, Math.min(waveFrame.maxScrollX, nextScroll));
                            root.repaintWaveBg();
                            root.repaintCurves();
                        }
                        onWheel: wheel => {
                            wheel.accepted = true;
                            const delta = Math.abs(wheel.angleDelta.x) > Math.abs(wheel.angleDelta.y)
                                ? -wheel.angleDelta.x * 0.65
                                : -wheel.angleDelta.y * 0.65;
                            waveFrame.panScroll(delta);
                        }
                    }
                }

                // ── Top-Left 5-Tab Bar: Mover onda | Curva Vol | Curva EQ | Curva Filtro | Curva FX ──
                Rectangle {
                    id: toolTabBar
                    visible: !root.loading && root.loadError.length === 0
                    anchors.top: parent.top; anchors.left: parent.left; anchors.margins: 8
                    z: 7
                    height: 30; implicitWidth: Math.ceil(toolRow.implicitWidth) + 8; width: implicitWidth; radius: 8
                    color: Qt.rgba(0.10, 0.10, 0.11, 0.94)
                    border.width: 1; border.color: root.colHairline

                    Row {
                        id: toolRow; anchors.centerIn: parent; spacing: 3
                        Repeater {
                            model: [
                                { id: "cue",    label: Translation.tr("Ondas"),   col: "#F4F5F7" },
                                { id: "vol",    label: Translation.tr("Volumen"), col: root.colVolCurve },
                                { id: "eq",     label: Translation.tr("EQ"),      col: root.colEqCurve },
                                { id: "filter", label: Translation.tr("Filtro"),  col: root.colFilterCurve },
                                { id: "fx",     label: Translation.tr("Efectos"), col: root.colFxSendCurve }
                            ]
                            delegate: AbstractButton {
                                id: tBtn
                                required property var modelData
                                readonly property bool sel: root.canvasTool === modelData.id
                                implicitHeight: 24; implicitWidth: Math.ceil(tContent.implicitWidth) + 20; width: implicitWidth; padding: 0; hoverEnabled: true
                                onClicked: {
                                    root.resetPointerInteraction();
                                    root.canvasTool = modelData.id;
                                    root.repaintCurves();
                                }
                                HoverHandler { cursorShape: Qt.PointingHandCursor }
                                background: Rectangle {
                                    radius: 6
                                    color: tBtn.sel ? "#F4F5F7" : (tBtn.hovered ? Qt.rgba(1, 1, 1, 0.08) : "transparent")
                                }
                                contentItem: Row {
                                    id: tContent
                                    anchors.centerIn: parent
                                    spacing: 5
                                    Rectangle {
                                        visible: tBtn.modelData.id !== "cue"
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 5; height: 5; radius: 2.5
                                        color: tBtn.modelData.col
                                    }
                                    MusicText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        wrapMode: Text.NoWrap
                                        text: tBtn.modelData.label
                                        color: tBtn.sel ? "#121212" : "#D4D7DE"
                                        font.pixelSize: 11; font.weight: tBtn.sel ? Font.Bold : Font.Medium
                                    }
                                }
                            }
                        }
                    }
                }

                // ── Top-Right Real Zoom Selector (1x | 1.5x | 2x | 3x | 4x + Ctrl+Wheel anchored) ──
                Rectangle {
                    id: zoomBar
                    visible: !root.loading && root.loadError.length === 0
                    anchors.top: parent.top; anchors.right: parent.right; anchors.margins: 8
                    z: 7
                    height: 30; implicitWidth: Math.ceil(zoomRow.implicitWidth) + 12; width: implicitWidth; radius: 8
                    color: Qt.rgba(0.10, 0.10, 0.11, 0.94)
                    border.width: 1; border.color: root.colHairline

                    Row {
                        id: zoomRow
                        anchors.centerIn: parent
                        spacing: 2
                        MusicIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            symbol: "zoom_in"
                            size: 13
                            color: root.colTextSubtle
                        }
                        Repeater {
                            model: root.zoomLevels
                            delegate: AbstractButton {
                                id: zBtn
                                required property real modelData
                                readonly property bool sel: Math.abs(root.waveZoom - modelData) < 0.05
                                implicitHeight: 22
                                implicitWidth: Math.ceil(zLbl.implicitWidth) + 16
                                width: implicitWidth
                                padding: 0
                                hoverEnabled: true
                                onClicked: waveFrame.setZoomAnchored(zBtn.modelData, waveFrame.viewportW * 0.5)
                                HoverHandler { cursorShape: Qt.PointingHandCursor }
                                background: Rectangle {
                                    radius: 6
                                    color: zBtn.sel ? "#2C2E33" : (zBtn.hovered ? Qt.rgba(1, 1, 1, 0.08) : "transparent")
                                }
                                contentItem: MusicText {
                                    id: zLbl
                                    wrapMode: Text.NoWrap
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                    text: (zBtn.modelData % 1 === 0 ? zBtn.modelData.toFixed(0) : zBtn.modelData.toFixed(1)) + "x"
                                    color: zBtn.sel ? "#FFFFFF" : root.colTextMuted
                                    font.pixelSize: 10
                                    font.weight: zBtn.sel ? Font.Bold : Font.Medium
                                }
                            }
                        }
                    }
                }

                // ── Curve Sub-Toolbar (Scrollable; EQ Band | Destino | Snap | Segmento | Rango | Generadores | Limpiar) ──
                Rectangle {
                    id: curveSubToolbar
                    visible: !root.loading && root.loadError.length === 0 && root.canvasTool !== "cue"
                    anchors.top: parent.top; anchors.topMargin: 42
                    anchors.left: parent.left; anchors.right: parent.right; anchors.leftMargin: 8; anchors.rightMargin: 8
                    z: 7
                    height: 30; radius: 8
                    color: Qt.rgba(0.10, 0.10, 0.11, 0.94)
                    border.width: 1; border.color: root.colHairline

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 6
                        anchors.rightMargin: 6
                        spacing: 4

                        AbstractButton {
                            visible: subToolbarFlick.contentWidth > subToolbarFlick.width + 2
                            enabled: subToolbarFlick.contentX > 2
                            implicitWidth: 22; implicitHeight: 22; padding: 0; hoverEnabled: true
                            onClicked: subToolbarFlick.contentX = Math.max(0, subToolbarFlick.contentX - 200)
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            background: Rectangle { radius: 11; color: parent.hovered ? Qt.rgba(1,1,1,0.14) : Qt.rgba(1,1,1,0.06) }
                            contentItem: MusicIcon { anchors.centerIn: parent; symbol: "chevron_left"; size: 14; color: parent.enabled ? "#E6E8EC" : "#5A606D" }
                        }

                        Flickable {
                            id: subToolbarFlick
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            contentWidth: subToolbarRow.implicitWidth
                            contentHeight: height
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            onWidthChanged: {
                                const maxX = Math.max(0, contentWidth - width);
                                if (contentX > maxX) contentX = maxX;
                            }
                            Behavior on contentX {
                                enabled: MusicStyle.animate && !subToolbarFlick.dragging
                                NumberAnimation { duration: 150 }
                            }

                            WheelHandler {
                                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                                onWheel: event => {
                                    event.accepted = true;
                                    const maxX = Math.max(0, subToolbarFlick.contentWidth - subToolbarFlick.width);
                                    if (maxX <= 1) return;
                                    const delta = Math.abs(event.angleDelta.x) > Math.abs(event.angleDelta.y)
                                        ? -event.angleDelta.x * 0.75
                                        : -event.angleDelta.y * 0.75;
                                    subToolbarFlick.contentX = Math.max(0, Math.min(maxX, subToolbarFlick.contentX + delta));
                                }
                            }

                            Row {
                                id: subToolbarRow
                                height: parent.height
                                spacing: 5

                                // EQ Band selector (Low | Mid | High) — generous implicitWidth!
                                Row {
                                    visible: root.canvasTool === "eq"
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 3
                                    Repeater {
                                        model: [{ id: "low", label: "Low" }, { id: "mid", label: "Mid" }, { id: "high", label: "High" }]
                                        delegate: AbstractButton {
                                            id: eqbBtn; required property var modelData
                                            readonly property bool sel: root.activeEqBand === modelData.id
                                            implicitHeight: 22; implicitWidth: Math.ceil(eqbLbl.implicitWidth) + 22; width: implicitWidth; padding: 0; hoverEnabled: true
                                            onClicked: {
                                                root.resetPointerInteraction();
                                                root.activeEqBand = modelData.id;
                                                root.repaintCurves();
                                            }
                                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                                            background: Rectangle { radius: 11; color: eqbBtn.sel ? root.colEqCurve : Qt.rgba(1,1,1,0.08) }
                                            contentItem: MusicText {
                                                id: eqbLbl
                                                wrapMode: Text.NoWrap
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                                text: eqbBtn.modelData.label
                                                color: eqbBtn.sel ? "#111315" : "#E6E8EC"; font.pixelSize: 10; font.weight: Font.Bold
                                            }
                                        }
                                    }
                                }

                                Rectangle { visible: root.canvasTool === "eq"; anchors.verticalCenter: parent.verticalCenter; width: 1; height: 14; color: Qt.rgba(1,1,1,0.16) }

                                // Per-deck FX 1 / FX 2 curve selector pills (shown ONLY for decks with an active FX 2)
                                Row {
                                    visible: root.canvasTool === "fx" && (root.hasFx2A || root.hasFx2B)
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 6

                                    Row {
                                        visible: root.hasFx2A
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 3
                                        MusicText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            wrapMode: Text.NoWrap
                                            text: "A:"
                                            color: "#A0A6B2"
                                            font.pixelSize: 10
                                            font.weight: Font.Bold
                                        }
                                        Repeater {
                                            model: [{ slot: 1, label: "FX 1" }, { slot: 2, label: "FX 2" }]
                                            delegate: AbstractButton {
                                                id: fxSlotABtn
                                                required property var modelData
                                                readonly property bool sel: root.activeFxSlotA === modelData.slot
                                                readonly property color slotCol: modelData.slot === 2 ? root.colFxSendCurve2 : root.colFxSendCurve
                                                implicitHeight: 22
                                                implicitWidth: Math.ceil(fxSlotARow.implicitWidth) + 18
                                                width: implicitWidth
                                                padding: 0
                                                hoverEnabled: true
                                                onClicked: {
                                                    root.resetPointerInteraction();
                                                    root.activeFxSlotA = modelData.slot;
                                                    root.markDeckInteracted("A");
                                                    root.repaintCurves();
                                                }
                                                HoverHandler { cursorShape: Qt.PointingHandCursor }
                                                background: Rectangle {
                                                    radius: 11
                                                    color: fxSlotABtn.sel
                                                        ? Qt.rgba(fxSlotABtn.slotCol.r, fxSlotABtn.slotCol.g, fxSlotABtn.slotCol.b, 0.24)
                                                        : (fxSlotABtn.hovered ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(1, 1, 1, 0.06))
                                                    border.width: 1
                                                    border.color: fxSlotABtn.sel ? fxSlotABtn.slotCol : Qt.rgba(1, 1, 1, 0.12)
                                                }
                                                contentItem: Row {
                                                    id: fxSlotARow
                                                    anchors.centerIn: parent
                                                    spacing: 4
                                                    Rectangle {
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        width: 6; height: 6; radius: 3
                                                        color: fxSlotABtn.slotCol
                                                    }
                                                    MusicText {
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        wrapMode: Text.NoWrap
                                                        text: fxSlotABtn.modelData.label
                                                        color: fxSlotABtn.sel ? "#FFFFFF" : "#C8CDD6"
                                                        font.pixelSize: 10
                                                        font.weight: fxSlotABtn.sel ? Font.Bold : Font.Medium
                                                    }
                                                }
                                                MusicToolTip {
                                                    requireOverlay: false
                                                    maxTextWidth: 320
                                                    text: fxSlotABtn.modelData.slot === 1
                                                        ? Translation.tr("Curva FX 1 Pista A (%1) · se aplica en serie FX 1 → FX 2").arg(MixLogic.fxLabel(root.draft?.fx_a?.type || "none"))
                                                        : Translation.tr("Curva FX 2 Pista A (%1) · se aplica en serie FX 1 → FX 2").arg(MixLogic.fxLabel(root.draft?.fx_a_2?.type || "none"))
                                                }
                                            }
                                        }
                                    }

                                    Row {
                                        visible: root.hasFx2B
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 3
                                        MusicText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            wrapMode: Text.NoWrap
                                            text: "B:"
                                            color: "#A0A6B2"
                                            font.pixelSize: 10
                                            font.weight: Font.Bold
                                        }
                                        Repeater {
                                            model: [{ slot: 1, label: "FX 1" }, { slot: 2, label: "FX 2" }]
                                            delegate: AbstractButton {
                                                id: fxSlotBBtn
                                                required property var modelData
                                                readonly property bool sel: root.activeFxSlotB === modelData.slot
                                                readonly property color slotCol: modelData.slot === 2 ? root.colFxSendCurve2 : root.colFxSendCurve
                                                implicitHeight: 22
                                                implicitWidth: Math.ceil(fxSlotBRow.implicitWidth) + 18
                                                width: implicitWidth
                                                padding: 0
                                                hoverEnabled: true
                                                onClicked: {
                                                    root.resetPointerInteraction();
                                                    root.activeFxSlotB = modelData.slot;
                                                    root.markDeckInteracted("B");
                                                    root.repaintCurves();
                                                }
                                                HoverHandler { cursorShape: Qt.PointingHandCursor }
                                                background: Rectangle {
                                                    radius: 11
                                                    color: fxSlotBBtn.sel
                                                        ? Qt.rgba(fxSlotBBtn.slotCol.r, fxSlotBBtn.slotCol.g, fxSlotBBtn.slotCol.b, 0.24)
                                                        : (fxSlotBBtn.hovered ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(1, 1, 1, 0.06))
                                                    border.width: 1
                                                    border.color: fxSlotBBtn.sel ? fxSlotBBtn.slotCol : Qt.rgba(1, 1, 1, 0.12)
                                                }
                                                contentItem: Row {
                                                    id: fxSlotBRow
                                                    anchors.centerIn: parent
                                                    spacing: 4
                                                    Rectangle {
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        width: 6; height: 6; radius: 3
                                                        color: fxSlotBBtn.slotCol
                                                    }
                                                    MusicText {
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        wrapMode: Text.NoWrap
                                                        text: fxSlotBBtn.modelData.label
                                                        color: fxSlotBBtn.sel ? "#FFFFFF" : "#C8CDD6"
                                                        font.pixelSize: 10
                                                        font.weight: fxSlotBBtn.sel ? Font.Bold : Font.Medium
                                                    }
                                                }
                                                MusicToolTip {
                                                    requireOverlay: false
                                                    maxTextWidth: 320
                                                    text: fxSlotBBtn.modelData.slot === 1
                                                        ? Translation.tr("Curva FX 1 Pista B (%1) · se aplica en serie FX 1 → FX 2").arg(MixLogic.fxLabel(root.draft?.fx_b?.type || "none"))
                                                        : Translation.tr("Curva FX 2 Pista B (%1) · se aplica en serie FX 1 → FX 2").arg(MixLogic.fxLabel(root.draft?.fx_b_2?.type || "none"))
                                                }
                                            }
                                        }
                                    }
                                }

                                Rectangle { visible: root.canvasTool === "fx" && (root.hasFx2A || root.hasFx2B); anchors.verticalCenter: parent.verticalCenter; width: 1; height: 14; color: Qt.rgba(1,1,1,0.16) }

                                // Destino selector: Pista A | Pista B | Ambas
                                MusicText { anchors.verticalCenter: parent.verticalCenter; wrapMode: Text.NoWrap; text: Translation.tr("Destino:"); color: "#A0A6B2"; font.pixelSize: 10; font.weight: Font.Bold }
                                Row {
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 3
                                    Repeater {
                                        model: [
                                            { id: "A",    label: Translation.tr("Pista A") },
                                            { id: "B",    label: Translation.tr("Pista B") },
                                            { id: "both", label: Translation.tr("Ambas") }
                                        ]
                                        delegate: AbstractButton {
                                            id: tgtBtn; required property var modelData
                                            readonly property bool sel: root.curveTarget === modelData.id
                                            implicitHeight: 22; implicitWidth: Math.ceil(tgtLbl.implicitWidth) + 22; width: implicitWidth; padding: 0; hoverEnabled: true
                                            onClicked: root.selectCurveTarget(tgtBtn.modelData.id)
                                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                                            background: Rectangle {
                                                radius: 6
                                                color: tgtBtn.sel ? "#F4F5F7" : Qt.rgba(1, 1, 1, 0.06)
                                            }
                                            contentItem: MusicText {
                                                id: tgtLbl
                                                wrapMode: Text.NoWrap
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                                text: tgtBtn.modelData.label
                                                color: tgtBtn.sel ? "#121212" : "#D4D7DE"; font.pixelSize: 10; font.weight: tgtBtn.sel ? Font.Bold : Font.Medium
                                            }
                                        }
                                    }
                                }

                                Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 1; height: 14; color: Qt.rgba(1,1,1,0.16) }

                                // Snap selector (1 bar | 1/2 | 1/4 | 1/8 | 1/16 | 1/32 | Libre)
                                MusicText { anchors.verticalCenter: parent.verticalCenter; wrapMode: Text.NoWrap; text: "Snap:"; color: "#A0A6B2"; font.pixelSize: 10; font.weight: Font.Bold }
                                Row {
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 3
                                    Repeater {
                                        model: MixLogic.SNAP_OPTIONS
                                        delegate: AbstractButton {
                                            id: snBtn; required property var modelData
                                            readonly property bool sel: root.snapId === modelData.id
                                            implicitHeight: 22; implicitWidth: Math.ceil(snLbl.implicitWidth) + 20; width: implicitWidth; padding: 0; hoverEnabled: true
                                            onClicked: root.snapId = modelData.id
                                            onHoveredChanged: root.hoverHint = hovered ? ("Snap " + modelData.label + ": " + (modelData.hint || "")) : ""
                                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                                            background: Rectangle { radius: 6; color: snBtn.sel ? "#2E3138" : Qt.rgba(1,1,1,0.05) }
                                            contentItem: MusicText {
                                                id: snLbl
                                                wrapMode: Text.NoWrap
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                                text: snBtn.modelData.label
                                                color: snBtn.sel ? "#FFFFFF" : root.colTextMuted; font.pixelSize: 10; font.weight: snBtn.sel ? Font.Bold : Font.Medium
                                            }
                                        }
                                    }
                                }

                                Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 1; height: 14; color: Qt.rgba(1,1,1,0.16) }

                                // Segment Mode toggle (Suave | Lineal | Escalón)
                                Row {
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 3
                                    Repeater {
                                        model: MixLogic.INTERP_MODES
                                        delegate: AbstractButton {
                                            id: imBtn; required property var modelData
                                            readonly property bool sel: root.segmentMode === modelData.id
                                            implicitHeight: 22; implicitWidth: Math.ceil(imLbl.implicitWidth) + 22; width: implicitWidth; padding: 0; hoverEnabled: true
                                            onClicked: root.setSegmentModeAll(modelData.id)
                                            onHoveredChanged: root.hoverHint = hovered ? (modelData.label + ": " + (modelData.hint || "")) : ""
                                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                                            background: Rectangle { radius: 6; color: imBtn.sel ? "#2E3138" : Qt.rgba(1,1,1,0.05) }
                                            contentItem: MusicText {
                                                id: imLbl
                                                wrapMode: Text.NoWrap
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                                text: imBtn.modelData.label
                                                color: imBtn.sel ? "#FFFFFF" : root.colTextMuted; font.pixelSize: 10; font.weight: imBtn.sel ? Font.Bold : Font.Medium
                                            }
                                        }
                                    }
                                }

                                Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 1; height: 14; color: Qt.rgba(1,1,1,0.16) }

                                // Compact Bar Range selector: Rango: Todo | Bar X -> Y (apply generators without overwriting outside bars!)
                                MusicText { anchors.verticalCenter: parent.verticalCenter; wrapMode: Text.NoWrap; text: Translation.tr("Rango:"); color: "#A0A6B2"; font.pixelSize: 10; font.weight: Font.Bold }
                                AbstractButton {
                                    id: rangeAllBtn
                                    anchors.verticalCenter: parent.verticalCenter
                                    implicitHeight: 22; implicitWidth: Math.ceil(rAllLbl.implicitWidth) + 20; width: implicitWidth; padding: 0; hoverEnabled: true
                                    onClicked: root.genRangeAll = !root.genRangeAll
                                    onHoveredChanged: root.hoverHint = hovered ? Translation.tr("Rango: elegí Todo o un tramo de compases (ej. solo Bar 2 o Bars 5→8) sin pisar el resto de la curva.") : ""
                                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                                    background: Rectangle { radius: 6; color: root.genRangeAll ? "#2E3138" : Qt.rgba(1,1,1,0.06) }
                                    contentItem: MusicText {
                                        id: rAllLbl; wrapMode: Text.NoWrap
                                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                                        text: root.genRangeAll ? Translation.tr("Todo") : Translation.tr("Tramo")
                                        color: "#F4F5F7"
                                        font.pixelSize: 10; font.weight: Font.DemiBold
                                    }
                                }
                                Row {
                                    visible: !root.genRangeAll && root.bars > 0
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 2
                                    AbstractButton {
                                        implicitWidth: 20; implicitHeight: 22; padding: 0; hoverEnabled: true
                                        onClicked: root.genStartBar = Math.max(1, root.genStartBar - 1)
                                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                                        background: Rectangle { radius: 10; color: parent.hovered ? Qt.rgba(1,1,1,0.16) : Qt.rgba(1,1,1,0.08) }
                                        contentItem: MusicText { horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; text: "-"; color: "#E6E8EC"; font.pixelSize: 11; font.weight: Font.Bold }
                                    }
                                    Rectangle {
                                        height: 22; implicitWidth: Math.ceil(barFromLbl.implicitWidth) + 16; width: implicitWidth; radius: 11
                                        color: Qt.rgba(1, 1, 1, 0.06)
                                        MusicText { id: barFromLbl; anchors.centerIn: parent; wrapMode: Text.NoWrap; text: "Bar " + root.genStartBar; color: "#F2F6FC"; font.pixelSize: 10; font.weight: Font.Bold }
                                    }
                                    AbstractButton {
                                        implicitWidth: 20; implicitHeight: 22; padding: 0; hoverEnabled: true
                                        onClicked: {
                                            root.genStartBar = Math.min(Math.max(1, root.bars), root.genStartBar + 1);
                                            if (root.genEndBar < root.genStartBar) root.genEndBar = root.genStartBar;
                                        }
                                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                                        background: Rectangle { radius: 10; color: parent.hovered ? Qt.rgba(1,1,1,0.16) : Qt.rgba(1,1,1,0.08) }
                                        contentItem: MusicText { horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; text: "+"; color: "#E6E8EC"; font.pixelSize: 11; font.weight: Font.Bold }
                                    }
                                    MusicText { anchors.verticalCenter: parent.verticalCenter; text: "→"; color: "#A0A6B2"; font.pixelSize: 10; font.weight: Font.Bold }
                                    AbstractButton {
                                        implicitWidth: 20; implicitHeight: 22; padding: 0; hoverEnabled: true
                                        onClicked: root.genEndBar = Math.max(root.genStartBar, root.genEndBar - 1)
                                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                                        background: Rectangle { radius: 10; color: parent.hovered ? Qt.rgba(1,1,1,0.16) : Qt.rgba(1,1,1,0.08) }
                                        contentItem: MusicText { horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; text: "-"; color: "#E6E8EC"; font.pixelSize: 11; font.weight: Font.Bold }
                                    }
                                    Rectangle {
                                        height: 22; implicitWidth: Math.ceil(barToLbl.implicitWidth) + 16; width: implicitWidth; radius: 11
                                        color: Qt.rgba(1, 1, 1, 0.06)
                                        MusicText { id: barToLbl; anchors.centerIn: parent; wrapMode: Text.NoWrap; text: "Bar " + root.genEndBar; color: "#F2F6FC"; font.pixelSize: 10; font.weight: Font.Bold }
                                    }
                                    AbstractButton {
                                        implicitWidth: 20; implicitHeight: 22; padding: 0; hoverEnabled: true
                                        onClicked: root.genEndBar = Math.min(Math.max(1, root.bars), root.genEndBar + 1)
                                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                                        background: Rectangle { radius: 10; color: parent.hovered ? Qt.rgba(1,1,1,0.16) : Qt.rgba(1,1,1,0.08) }
                                        contentItem: MusicText { horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; text: "+"; color: "#E6E8EC"; font.pixelSize: 11; font.weight: Font.Bold }
                                    }
                                }

                                Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 1; height: 14; color: Qt.rgba(1,1,1,0.16) }

                                // 3 Decoupled Snap-Guided & Range-Aware Pattern Generators + 180-deg Counter-Phase A<->B toggle + Limpiar curva
                                AbstractButton {
                                    id: altPhaseBtn
                                    anchors.verticalCenter: parent.verticalCenter
                                    implicitHeight: 22; implicitWidth: Math.ceil(altLbl.implicitWidth) + 22; width: implicitWidth; padding: 0; hoverEnabled: true
                                    onClicked: root.alternatePhaseB = !root.alternatePhaseB
                                    onHoveredChanged: root.hoverHint = hovered ? Translation.tr("Alternado A↔B (contrafase 180°): Pista B entra en oposición exacta a Pista A para que nunca se silencien a la vez.") : ""
                                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                                    background: Rectangle {
                                        radius: 11
                                        color: root.alternatePhaseB
                                            ? Qt.rgba(99/255, 230/255, 154/255, 0.24)
                                            : (altPhaseBtn.hovered ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(1, 1, 1, 0.06))
                                        border.width: 1
                                        border.color: root.alternatePhaseB ? "#63E69A" : Qt.rgba(1, 1, 1, 0.18)
                                    }
                                    contentItem: MusicText {
                                        id: altLbl; wrapMode: Text.NoWrap
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                        text: root.curveTarget === "B"
                                            ? Translation.tr("Invertir B")
                                            : Translation.tr("Alternado A↔B")
                                        color: root.alternatePhaseB ? "#B8F5CE" : root.colTextMuted
                                        font.pixelSize: 10; font.weight: root.alternatePhaseB ? Font.Bold : Font.Medium
                                    }
                                }
                                AbstractButton {
                                    id: gateGenBtn
                                    anchors.verticalCenter: parent.verticalCenter
                                    implicitHeight: 22; implicitWidth: Math.ceil(gLbl.implicitWidth) + 24; width: implicitWidth; padding: 0; hoverEnabled: true
                                    onClicked: root.applyQuickGenerator("gate")
                                    onHoveredChanged: root.hoverHint = hovered ? Translation.tr("Gate / Chopper: cortes cuadrados al ritmo exacto del Snap activo (1/4 si está en Libre). Con Alternado A↔B invierte Pista B 180°.") : ""
                                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                                    background: Rectangle {
                                        radius: 11
                                        color: gateGenBtn.hovered
                                            ? Qt.rgba(root.activeToolColor.r, root.activeToolColor.g, root.activeToolColor.b, 0.34)
                                            : Qt.rgba(root.activeToolColor.r, root.activeToolColor.g, root.activeToolColor.b, 0.18)
                                        border.width: 1
                                        border.color: root.activeToolColor
                                    }
                                    contentItem: MusicText {
                                        id: gLbl; wrapMode: Text.NoWrap
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                        text: "Gate / Chopper"; color: "#F2F6FC"; font.pixelSize: 10; font.weight: Font.Bold
                                    }
                                }
                                AbstractButton {
                                    id: waveGenBtn
                                    anchors.verticalCenter: parent.verticalCenter
                                    implicitHeight: 22; implicitWidth: Math.ceil(wLbl.implicitWidth) + 24; width: implicitWidth; padding: 0; hoverEnabled: true
                                    onClicked: root.applyQuickGenerator("wave")
                                    onHoveredChanged: root.hoverHint = hovered ? Translation.tr("Wave / Zig-Zag: onda triangular clavada al Snap activo (1/4 si está en Libre). Con Alternado A↔B alterna A y B en contrafase 180°.") : ""
                                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                                    background: Rectangle {
                                        radius: 11
                                        color: waveGenBtn.hovered
                                            ? Qt.rgba(root.activeToolColor.r, root.activeToolColor.g, root.activeToolColor.b, 0.34)
                                            : Qt.rgba(root.activeToolColor.r, root.activeToolColor.g, root.activeToolColor.b, 0.18)
                                        border.width: 1
                                        border.color: root.activeToolColor
                                    }
                                    contentItem: MusicText {
                                        id: wLbl; wrapMode: Text.NoWrap
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                        text: "Wave / Zig-Zag"; color: "#F2F6FC"; font.pixelSize: 10; font.weight: Font.Bold
                                    }
                                }
                                AbstractButton {
                                    id: pumpGenBtn
                                    anchors.verticalCenter: parent.verticalCenter
                                    implicitHeight: 22; implicitWidth: Math.ceil(pumpLbl.implicitWidth) + 24; width: implicitWidth; padding: 0; hoverEnabled: true
                                    onClicked: root.applyQuickGenerator("pump")
                                    onHoveredChanged: root.hoverHint = hovered ? Translation.tr("Sube y Baja: patrón arriba-abajo guiado por el Snap activo (1/4 en Libre). Con Ambas + Alternado A↔B nunca se callan juntas.") : ""
                                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                                    background: Rectangle {
                                        radius: 11
                                        color: pumpGenBtn.hovered
                                            ? Qt.rgba(root.activeToolColor.r, root.activeToolColor.g, root.activeToolColor.b, 0.34)
                                            : Qt.rgba(root.activeToolColor.r, root.activeToolColor.g, root.activeToolColor.b, 0.18)
                                        border.width: 1
                                        border.color: root.activeToolColor
                                    }
                                    contentItem: MusicText {
                                        id: pumpLbl; wrapMode: Text.NoWrap
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                        text: Translation.tr("Sube y Baja"); color: "#F2F6FC"; font.pixelSize: 10; font.weight: Font.Bold
                                    }
                                }
                                AbstractButton {
                                    id: clearCurveBtn
                                    anchors.verticalCenter: parent.verticalCenter
                                    implicitHeight: 22; implicitWidth: Math.ceil(clrLbl.implicitWidth) + 24; width: implicitWidth; padding: 0; hoverEnabled: true
                                    onClicked: root.clearActiveCurve()
                                    onHoveredChanged: root.hoverHint = hovered ? Translation.tr("Limpiar curva: restablece solo esta curva del destino elegido a 2 extremos limpios (deshacible con Ctrl+Z).") : ""
                                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                                    background: Rectangle {
                                        radius: 11
                                        color: clearCurveBtn.hovered ? Qt.rgba(1, 0.38, 0.38, 0.28) : Qt.rgba(1, 1, 1, 0.08)
                                        border.width: 1
                                        border.color: clearCurveBtn.hovered ? "#FF6B6B" : Qt.rgba(1, 1, 1, 0.20)
                                    }
                                    contentItem: MusicText {
                                        id: clrLbl; wrapMode: Text.NoWrap
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                        text: Translation.tr("Limpiar curva"); color: "#F2F6FC"; font.pixelSize: 10; font.weight: Font.Bold
                                    }
                                }
                            }
                        }

                        AbstractButton {
                            visible: subToolbarFlick.contentWidth > subToolbarFlick.width + 2
                            enabled: subToolbarFlick.contentX + subToolbarFlick.width < subToolbarFlick.contentWidth - 2
                            implicitWidth: 22; implicitHeight: 22; padding: 0; hoverEnabled: true
                            onClicked: subToolbarFlick.contentX = Math.min(Math.max(0, subToolbarFlick.contentWidth - subToolbarFlick.width), subToolbarFlick.contentX + 200)
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            background: Rectangle { radius: 11; color: parent.hovered ? Qt.rgba(1,1,1,0.14) : Qt.rgba(1,1,1,0.06) }
                            contentItem: MusicIcon { anchors.centerIn: parent; symbol: "chevron_right"; size: 14; color: parent.enabled ? "#E6E8EC" : "#5A606D" }
                        }
                    }
                }

                // ── Compact "Filtro DJ" Control Strip (visible in Filtro tab — matte Spotify restraint) ──
                Rectangle {
                    id: djFilterStrip
                    visible: !root.loading && root.loadError.length === 0 && root.canvasTool === "filter"
                    anchors.top: parent.top; anchors.topMargin: 76
                    anchors.left: parent.left; anchors.right: parent.right; anchors.leftMargin: 8; anchors.rightMargin: 8
                    z: 7
                    height: 34; radius: 8
                    clip: true
                    color: Qt.rgba(0.10, 0.10, 0.11, 0.94)
                    border.width: 1
                    border.color: root.colHairline

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 8
                        spacing: 6

                        Row {
                            spacing: 5
                            Layout.alignment: Qt.AlignVCenter
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 3; height: 12; radius: 1.5
                                color: root.colFilterCurve
                            }
                            MusicText {
                                anchors.verticalCenter: parent.verticalCenter
                                wrapMode: Text.NoWrap
                                text: Translation.tr("Filtro DJ")
                                color: root.colTextPrimary
                                font.pixelSize: 11
                                font.weight: Font.DemiBold
                            }
                        }

                        MusicText {
                            wrapMode: Text.NoWrap
                            text: Translation.tr("◄ Bajo el agua")
                            color: root.djFilterInfo.mode === "lpf" ? "#7AD4FF" : root.colTextMuted
                            font.pixelSize: 10
                            font.weight: root.djFilterInfo.mode === "lpf" ? Font.DemiBold : Font.Medium
                        }

                        // Bipolar DJ Filter Slider (0.0 LPF ~200Hz ↔ 0.50 exact Bypass ↔ 1.0 HPF 7800Hz)
                        Slider {
                            id: djFilterSlider
                            Layout.fillWidth: true
                            Layout.minimumWidth: 96
                            Layout.preferredWidth: 180
                            from: 0.0
                            to: 1.0
                            value: root.djFilterCurrentY
                            property bool undoRecorded: false
                            onPressedChanged: { undoRecorded = false; }
                            onMoved: {
                                const snapped = Math.abs(value - 0.5) < 0.025 ? 0.5 : value;
                                root.applyDjFilterValue(snapped, !undoRecorded);
                                undoRecorded = true;
                            }
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            MusicToolTip {
                                requireOverlay: false
                                maxTextWidth: 320
                                text: Translation.tr("Filtro DJ bipolar: izquierda sumerge los graves (LPF ~200 Hz), centro = sin filtro, derecha quita el bajo (HPF 7.8 kHz).")
                            }
                            background: Rectangle {
                                x: djFilterSlider.leftPadding
                                y: djFilterSlider.topPadding + djFilterSlider.availableHeight / 2 - 2
                                width: djFilterSlider.availableWidth
                                height: 4
                                radius: 2
                                color: Qt.rgba(1, 1, 1, 0.14)
                                Rectangle {
                                    x: parent.width * 0.5 - 1
                                    y: -3
                                    width: 2
                                    height: 10
                                    radius: 1
                                    color: Qt.rgba(1, 1, 1, 0.36)
                                }
                                Rectangle {
                                    readonly property real mid: parent.width * 0.5
                                    readonly property real cur: djFilterSlider.visualPosition * parent.width
                                    x: Math.min(mid, cur)
                                    width: Math.abs(cur - mid)
                                    height: parent.height
                                    radius: 2
                                    color: djFilterSlider.value < 0.5 ? "#5AC8FA" : root.colFilterCurve
                                }
                            }
                            handle: Rectangle {
                                x: djFilterSlider.leftPadding + djFilterSlider.visualPosition * (djFilterSlider.availableWidth - width)
                                y: djFilterSlider.topPadding + djFilterSlider.availableHeight / 2 - height / 2
                                width: 12
                                height: 12
                                radius: 6
                                color: "#FFFFFF"
                            }
                        }

                        MusicText {
                            wrapMode: Text.NoWrap
                            text: Translation.tr("Sin bajo ►")
                            color: root.djFilterInfo.mode === "hpf" ? root.colFilterCurve : root.colTextMuted
                            font.pixelSize: 10
                            font.weight: root.djFilterInfo.mode === "hpf" ? Font.DemiBold : Font.Medium
                        }

                        // Quiet readout
                        MusicText {
                            id: djFltReadout
                            wrapMode: Text.NoWrap
                            text: root.djFilterInfo.label
                            color: root.djFilterInfo.mode === "bypass" ? root.colTextSubtle : root.colTextPrimary
                            font.pixelSize: 10
                            font.weight: Font.Medium
                            font.features: MusicStyle.tabular
                        }

                        AbstractButton {
                            id: djFltCenterBtn
                            implicitHeight: 22
                            implicitWidth: Math.ceil(djFltCenterLbl.implicitWidth) + 16
                            Layout.preferredWidth: implicitWidth
                            Layout.preferredHeight: implicitHeight
                            padding: 0
                            hoverEnabled: true
                            onClicked: root.applyDjFilterValue(0.5, true)
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            background: Rectangle {
                                radius: 6
                                color: djFltCenterBtn.hovered ? root.colSurfaceHover : root.colSurface2
                                border.width: 1; border.color: root.colHairline
                            }
                            contentItem: MusicText {
                                id: djFltCenterLbl
                                wrapMode: Text.NoWrap
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                text: Translation.tr("Centro")
                                color: root.colTextPrimary
                                font.pixelSize: 10
                                font.weight: Font.Medium
                            }
                            MusicToolTip { requireOverlay: false; text: Translation.tr("Volver a 0.50 (bypass exacto sin filtro)") }
                        }

                        Rectangle { Layout.preferredWidth: 1; Layout.preferredHeight: 14; color: root.colHairline }

                        AbstractButton {
                            id: djSubmergeBtn
                            implicitHeight: 22
                            implicitWidth: Math.ceil(djSubmergeLbl.implicitWidth) + 18
                            Layout.preferredWidth: implicitWidth
                            Layout.preferredHeight: implicitHeight
                            padding: 0
                            hoverEnabled: true
                            onClicked: root.applyDjFilterShortcut("lpf")
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            background: Rectangle {
                                radius: 6
                                color: djSubmergeBtn.hovered ? root.colSurfaceHover : root.colSurface2
                                border.width: 1; border.color: root.colHairlineStrong
                            }
                            contentItem: MusicText {
                                id: djSubmergeLbl
                                wrapMode: Text.NoWrap
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                text: Translation.tr("Sumergir / Bajo el agua")
                                color: "#DDF4FF"
                                font.pixelSize: 10
                                font.weight: Font.Medium
                            }
                            MusicToolTip { requireOverlay: false; maxTextWidth: 300; text: Translation.tr("Aplica un barrido LPF limpio hacia grave respetando Destino y Rango (Ctrl+Z deshace)") }
                        }

                        AbstractButton {
                            id: djAirBtn
                            implicitHeight: 22
                            implicitWidth: Math.ceil(djAirLbl.implicitWidth) + 18
                            Layout.preferredWidth: implicitWidth
                            Layout.preferredHeight: implicitHeight
                            padding: 0
                            hoverEnabled: true
                            onClicked: root.applyDjFilterShortcut("hpf")
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            background: Rectangle {
                                radius: 6
                                color: djAirBtn.hovered ? root.colSurfaceHover : root.colSurface2
                                border.width: 1; border.color: root.colHairlineStrong
                            }
                            contentItem: MusicText {
                                id: djAirLbl
                                wrapMode: Text.NoWrap
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                text: Translation.tr("Sin bajo / Aire")
                                color: "#F7DFF5"
                                font.pixelSize: 10
                                font.weight: Font.Medium
                            }
                            MusicToolTip { requireOverlay: false; maxTextWidth: 300; text: Translation.tr("Aplica un barrido HPF limpio quitando bajos respetando Destino y Rango (Ctrl+Z deshace)") }
                        }
                    }
                }

                // Subtle indicator pill when "Sin mix" bypass is active for this track pair
                Rectangle {
                    visible: !root.loading && root.loadError.length === 0 && root.isNoMix
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: parent.top; anchors.topMargin: 44
                    z: 8
                    height: 26
                    implicitWidth: Math.ceil(noMixBannerRow.implicitWidth) + 22
                    width: implicitWidth
                    radius: 13
                    color: Qt.rgba(0.11, 0.11, 0.13, 0.94)
                    border.width: 1
                    border.color: root.colHairlineStrong
                    Row {
                        id: noMixBannerRow
                        anchors.centerIn: parent
                        spacing: 6
                        MusicIcon { anchors.verticalCenter: parent.verticalCenter; symbol: "link_off"; size: 13; color: root.colTextMuted }
                        MusicText {
                            anchors.verticalCenter: parent.verticalCenter
                            wrapMode: Text.NoWrap
                            text: Translation.tr("Sin mix activo · Pista A sonará completa hasta el final")
                            color: root.colTextMuted
                            font.pixelSize: 11; font.weight: Font.Medium
                        }
                    }
                }

                // ── Unlocked Bars Selector (1 | 2 | 4 | 8 | 16 | 32 bars — clean Spotify matte bar) ──
                Rectangle {
                    visible: !root.loading && root.loadError.length === 0
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom; anchors.bottomMargin: 8
                    z: 7
                    height: 28; implicitWidth: Math.ceil(barsRow.implicitWidth) + 10; width: implicitWidth; radius: 8
                    color: Qt.rgba(0.10, 0.10, 0.11, 0.94)
                    border.width: 1; border.color: root.colHairline

                    Row {
                        id: barsRow; anchors.centerIn: parent; spacing: 3
                        Repeater {
                            model: [1, 2, 4, 8, 16, 32]
                            delegate: AbstractButton {
                                id: barBtn; required property int modelData
                                readonly property bool selected: !root.isNoMix && root.bars === modelData
                                implicitHeight: 22; implicitWidth: Math.ceil(barLbl.implicitWidth) + 20; width: implicitWidth; padding: 0; hoverEnabled: true
                                onClicked: {
                                    const patch = { bars: modelData, bypass: false };
                                    if (root.modeStr === "none" || root.isNoMix) { patch.mode = "custom"; patch.preset_name = "custom"; }
                                    root.applyDraftPatch(patch, true, true);
                                }
                                HoverHandler { cursorShape: Qt.PointingHandCursor }
                                background: Rectangle {
                                    radius: 6
                                    color: barBtn.selected ? "#F4F5F7" : (barBtn.hovered ? Qt.rgba(1, 1, 1, 0.08) : "transparent")
                                }
                                contentItem: MusicText {
                                    id: barLbl; wrapMode: Text.NoWrap
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                    text: barBtn.modelData === 1 ? "1 bar" : (barBtn.modelData + " bars")
                                    color: barBtn.selected ? "#121212" : root.colTextMuted
                                    font.pixelSize: 10; font.weight: barBtn.selected ? Font.Bold : Font.Medium
                                }
                            }
                        }
                    }
                }
            }

            // ── 5. Song B Strip (clean matte row matching Song A) ─
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: colTrackB.implicitHeight + 14
                radius: 10
                color: root.colSurface1
                border.width: 1
                border.color: root.colHairline
                clip: true

                ColumnLayout {
                    id: colTrackB
                    anchors.left: parent.left; anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: 12; anchors.rightMargin: 12
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        MusicCover {
                            size: 36; radius: 6
                            url: root.toTrack?.coverUrl || root.toTrack?.thumbnail || ""
                        }
                        ColumnLayout {
                            Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 1
                            RowLayout {
                                spacing: 6
                                MusicText {
                                    text: "B"
                                    color: root.colTextSubtle
                                    font.pixelSize: 10; font.weight: Font.Bold
                                }
                                MusicText {
                                    Layout.fillWidth: true; elide: Text.ElideRight
                                    text: root.toTrack?.title || ""
                                    color: root.colTextPrimary; font.pixelSize: 13; font.weight: Font.DemiBold
                                }
                            }
                            MusicText {
                                Layout.fillWidth: true; elide: Text.ElideRight
                                text: MusicStore.subtitle(root.toTrack) || Translation.tr("Canción entrante")
                                color: root.colTextMuted; font.pixelSize: 11
                            }
                        }

                        AbstractButton {
                            id: bpmBtnB
                            implicitHeight: 26; implicitWidth: Math.ceil(bpmRowB.implicitWidth) + 20; Layout.preferredWidth: implicitWidth; Layout.preferredHeight: implicitHeight; padding: 0; hoverEnabled: true
                            onClicked: root.editingBpmDeck = (root.editingBpmDeck === "B" ? "" : "B")
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            background: Rectangle {
                                radius: 7
                                color: root.editingBpmDeck === "B" ? "#F4F5F7" : (bpmBtnB.hovered ? root.colSurfaceHover : root.colSurface2)
                                border.width: 1; border.color: root.colHairline
                            }
                            contentItem: RowLayout {
                                id: bpmRowB; anchors.centerIn: parent; spacing: 4
                                MusicText {
                                    wrapMode: Text.NoWrap
                                    readonly property string dirArrow: root.speedB > 1.005 ? " ↑" : (root.speedB < 0.995 ? " ↓" : "")
                                    text: root.analysisB ? ((Math.round(root.bpmB * 10) / 10) + " BPM" + dirArrow) : "… BPM"
                                    color: root.editingBpmDeck === "B" ? "#121212" : root.colTextPrimary
                                    font.pixelSize: 11; font.weight: Font.DemiBold
                                    font.features: MusicStyle.tabular
                                }
                                MusicIcon { symbol: "edit"; size: 11; color: root.editingBpmDeck === "B" ? "#121212" : root.colTextSubtle }
                            }
                            MusicToolTip { requireOverlay: false; text: Translation.tr("Ajustar BPM detectado o velocidad de Pista B") }
                        }

                        Rectangle {
                            visible: Boolean(root.analysisB?.camelot)
                            Layout.preferredHeight: 26; implicitWidth: Math.max(32, Math.ceil(camBTxt.implicitWidth) + 16); Layout.preferredWidth: implicitWidth; radius: 7
                            color: "transparent"
                            border.width: 1; border.color: root.colHairline
                            MusicText {
                                id: camBTxt; anchors.centerIn: parent; wrapMode: Text.NoWrap
                                text: root.analysisB?.camelot || ""
                                color: root.colTextMuted; font.pixelSize: 11; font.weight: Font.Medium
                            }
                        }

                        RowLayout {
                            spacing: 2
                            MusicIconButton {
                                kind: "text-neutral"; size: 24; iconPx: 15; symbol: "chevron_left"
                                label: Translation.tr("-1 compás entrada (admite retraso negativo)")
                                onClicked: root.applyDraftPatch({ in_start_sec: root.snapCue(root.inCueSec - root.barSecB, root.analysisB, false, false) }, true, true)
                            }
                            MusicText {
                                text: root.formatCueTime(root.inCueSec)
                                color: root.inCueSec < -0.05 ? "#6AD59A" : root.colTextMuted
                                font.pixelSize: 11; font.weight: Font.Medium
                                font.features: MusicStyle.tabular
                            }
                            MusicIconButton {
                                kind: "text-neutral"; size: 24; iconPx: 15; symbol: "chevron_right"
                                label: Translation.tr("+1 compás entrada")
                                onClicked: root.applyDraftPatch({ in_start_sec: root.snapCue(root.inCueSec + root.barSecB, root.analysisB, false, false) }, true, true)
                            }
                        }
                    }

                    // Inline BPM & Speed Drawer B
                    Rectangle {
                        Layout.fillWidth: true
                        visible: root.editingBpmDeck === "B" && root.analysisB !== null
                        implicitHeight: 36; radius: 8; color: root.colSurface2
                        border.width: 1; border.color: root.colHairline
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 5
                            MusicText { text: Translation.tr("BPM:"); color: root.colTextMuted; font.pixelSize: 11; font.weight: Font.Medium }
                            MusicButton { kind: "tonal"; size: 24; label: "-1"; onClicked: root.setSongBaseBpm("B", root.baseBpmB - 1) }
                            MusicButton { kind: "tonal"; size: 24; label: "+1"; onClicked: root.setSongBaseBpm("B", root.baseBpmB + 1) }
                            MusicButton { kind: "tonal"; size: 24; label: "×1.5"; onClicked: root.setSongBaseBpm("B", root.baseBpmB * 1.5) }
                            MusicButton { kind: "tonal"; size: 24; label: "÷1.5"; onClicked: root.setSongBaseBpm("B", root.baseBpmB / 1.5) }
                            MusicButton { kind: "tonal"; size: 24; label: "×2"; onClicked: root.setSongBaseBpm("B", root.baseBpmB * 2.0) }
                            MusicButton { kind: "tonal"; size: 24; label: "÷2"; onClicked: root.setSongBaseBpm("B", root.baseBpmB * 0.5) }
                            Rectangle { Layout.preferredWidth: 1; Layout.preferredHeight: 18; color: root.colHairline }
                            MusicText { text: Translation.tr("Vel:"); color: root.colTextMuted; font.pixelSize: 11; font.weight: Font.Medium }
                            Slider {
                                Layout.fillWidth: true; from: 0.80; to: 1.25; value: root.speedB
                                onMoved: root.applyDraftPatch({ speed_override_b: Math.round(value * 1000) / 1000 }, false, true)
                            }
                            MusicButton { kind: "tonal"; size: 24; label: Math.round(root.speedB * 100) + "%"; onClicked: root.applyDraftPatch({ speed_override_b: 1.0 }, true, true) }
                        }
                    }
                }
            }

            // ── 6. Spotify-Style Clean Horizontal Parameter Rows (left color bar · label · dropdown value) ─
            Rectangle {
                Layout.fillWidth: true
                visible: !root.loading && root.draft !== null
                implicitHeight: paramGrid.implicitHeight + 8
                radius: 10
                color: root.colSurface1
                border.width: 1
                border.color: root.colHairline

                component ParamRow: AbstractButton {
                    id: pr
                    property color barColor: root.colTextSubtle
                    property bool showBar: true
                    property string paramLabel: ""
                    property string paramSub: ""
                    property string valueText: ""
                    property bool activeState: false
                    property bool accentValue: false
                    property color accentColor: MusicStyle.colPrimary
                    property string tipText: ""

                    Layout.fillWidth: true
                    implicitHeight: 34
                    padding: 0
                    hoverEnabled: true
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    background: Rectangle {
                        radius: 7
                        color: pr.hovered ? root.colSurfaceHover : (pr.activeState ? Qt.rgba(1, 1, 1, 0.04) : "transparent")
                    }
                    contentItem: RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 9
                        Rectangle {
                            visible: pr.showBar
                            Layout.preferredWidth: 3
                            Layout.preferredHeight: 15
                            radius: 1.5
                            color: pr.barColor
                            opacity: pr.activeState ? 1.0 : 0.72
                        }
                        MusicText {
                            text: pr.paramLabel
                            color: root.colTextPrimary
                            font.pixelSize: 12
                            font.weight: Font.Medium
                        }
                        MusicText {
                            visible: pr.paramSub.length > 0
                            text: pr.paramSub
                            color: root.colTextSubtle
                            font.pixelSize: 11
                            font.weight: Font.Medium
                        }
                        Item { Layout.fillWidth: true }
                        MusicText {
                            elide: Text.ElideRight
                            Layout.maximumWidth: Math.max(110, pr.width * 0.56)
                            text: pr.valueText
                            color: pr.accentValue ? pr.accentColor : root.colTextMuted
                            font.pixelSize: 12
                            font.weight: pr.accentValue ? Font.DemiBold : Font.Medium
                        }
                        MusicIcon {
                            symbol: "expand_more"
                            size: 15
                            color: root.colTextSubtle
                        }
                    }
                    MusicToolTip {
                        requireOverlay: false
                        maxTextWidth: 320
                        extraVisibleCondition: pr.tipText.length > 0
                        text: pr.tipText
                    }
                }

                RowLayout {
                    id: paramGrid
                    anchors.left: parent.left; anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.margins: 4
                    spacing: 4

                    // Left Column: Volumen · EQ · Filtro · Efectos A (+ opcional Efecto 2 A)
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignTop
                        spacing: 1

                        ParamRow {
                            id: volBtn
                            barColor: root.colVolCurve
                            paramLabel: Translation.tr("Volumen")
                            valueText: root.draft?.volume_preset === "custom"
                                ? Translation.tr("Curva manual")
                                : root.labelInList(MixLogic.VOLUME_CURVES, root.draft?.volume_preset || "overlap")
                            activeState: root.canvasTool === "vol"
                            onClicked: volMenu.open()
                            MixOptionMenu {
                                id: volMenu; y: volBtn.height + 4
                                options: MixLogic.VOLUME_CURVES
                                selectedId: root.draft?.volume_preset || "overlap"
                                onPicked: optionId => root.applyVolumeSubpreset(String(optionId))
                            }
                        }

                        Rectangle { Layout.fillWidth: true; Layout.leftMargin: 10; Layout.rightMargin: 10; Layout.preferredHeight: 1; color: root.colHairline }

                        ParamRow {
                            id: eqBtn
                            barColor: root.colEqCurve
                            paramLabel: Translation.tr("EQ")
                            paramSub: "(" + (root.activeEqBand === "low" ? "Low" : (root.activeEqBand === "mid" ? "Mid" : "High")) + ")"
                            valueText: root.draft?.eq_preset === "custom"
                                ? Translation.tr("Curva manual")
                                : root.labelInList(MixLogic.EQ_CURVES, root.draft?.eq_preset || "center_bass")
                            activeState: root.canvasTool === "eq"
                            onClicked: eqMenu.open()
                            MixOptionMenu {
                                id: eqMenu; y: eqBtn.height + 4
                                options: MixLogic.EQ_CURVES
                                selectedId: root.draft?.eq_preset || "center_bass"
                                onPicked: optionId => root.applyEqSubpreset(String(optionId))
                            }
                        }

                        Rectangle { Layout.fillWidth: true; Layout.leftMargin: 10; Layout.rightMargin: 10; Layout.preferredHeight: 1; color: root.colHairline }

                        ParamRow {
                            id: fltBtn
                            barColor: root.colFilterCurve
                            paramLabel: Translation.tr("Filtro")
                            valueText: root.draft?.filter_preset === "custom"
                                ? Translation.tr("Curva bipolar")
                                : root.labelInList(MixLogic.FILTER_PATTERNS, root.draft?.filter_preset || "none")
                            activeState: root.canvasTool === "filter"
                            tipText: Translation.tr("Filtro bipolar pasa-bajos / pasa-altos y atajos rápidos de Filtro DJ")
                            onClicked: fltMenu.open()
                            MixOptionMenu {
                                id: fltMenu; y: fltBtn.height + 4
                                options: MixLogic.FILTER_PATTERNS
                                selectedId: root.draft?.filter_preset || "none"
                                onPicked: optionId => root.applyFilterSubpreset(String(optionId))
                            }
                        }

                        Rectangle { Layout.fillWidth: true; Layout.leftMargin: 10; Layout.rightMargin: 10; Layout.preferredHeight: 1; color: root.colHairline }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 3
                            ParamRow {
                                id: fxABtn
                                barColor: root.colFxSendCurve
                                paramLabel: Translation.tr("Efectos")
                                paramSub: root.fxSlot2OpenA ? Translation.tr("Pista A · FX 1") : Translation.tr("Pista A")
                                valueText: MixLogic.fxLabel(root.draft?.fx_a?.type || "none")
                                activeState: root.canvasTool === "fx" && (root.activeFxSlotA === 1 || !root.hasFx2A)
                                accentValue: (root.draft?.fx_a?.type || "none") !== "none"
                                tipText: root.hasFx2A
                                    ? Translation.tr("Efecto 1 de Pista A · se aplica en serie antes del Efecto 2 (FX 1 → FX 2)")
                                    : Translation.tr("Efecto de Pista A · usá + para apilar un segundo efecto en serie (FX 1 → FX 2)")
                                onClicked: fxAMenu.open()
                                MixOptionMenu {
                                    id: fxAMenu; y: fxABtn.height + 4
                                    options: MixLogic.FX_TYPES
                                    selectedId: root.draft?.fx_a?.type || "none"
                                    onPicked: optionId => root.applyFxType(true, String(optionId), 1)
                                }
                            }
                            AbstractButton {
                                id: addFxA2Btn
                                visible: !root.fxSlot2OpenA
                                Layout.alignment: Qt.AlignVCenter
                                Layout.rightMargin: 4
                                implicitWidth: 26
                                implicitHeight: 26
                                padding: 0
                                hoverEnabled: true
                                onClicked: {
                                    root.fxSlot2OpenA = true;
                                    Qt.callLater(() => fxA2Menu.open());
                                }
                                HoverHandler { cursorShape: Qt.PointingHandCursor }
                                background: Rectangle {
                                    radius: 6
                                    color: addFxA2Btn.hovered ? root.colSurfaceHover : "transparent"
                                    border.width: addFxA2Btn.hovered ? 1 : 0
                                    border.color: root.colHairlineStrong
                                }
                                contentItem: MusicIcon {
                                    anchors.centerIn: parent
                                    symbol: "add"
                                    size: 15
                                    color: addFxA2Btn.hovered ? root.colTextPrimary : root.colTextMuted
                                }
                                MusicToolTip {
                                    requireOverlay: false
                                    maxTextWidth: 300
                                    text: Translation.tr("Agregar Efecto 2 en serie en Pista A (FX 1 → FX 2)")
                                }
                            }
                        }

                        Rectangle {
                            visible: root.fxSlot2OpenA
                            Layout.fillWidth: true; Layout.leftMargin: 10; Layout.rightMargin: 10
                            Layout.preferredHeight: 1; color: root.colHairline
                        }

                        RowLayout {
                            visible: root.fxSlot2OpenA
                            Layout.fillWidth: true
                            spacing: 3
                            ParamRow {
                                id: fxA2Btn
                                barColor: root.colFxSendCurve2
                                accentColor: root.colFxSendCurve2
                                paramLabel: Translation.tr("Efecto 2")
                                paramSub: Translation.tr("Pista A")
                                valueText: MixLogic.fxLabel(root.draft?.fx_a_2?.type || "none")
                                activeState: root.canvasTool === "fx" && root.activeFxSlotA === 2 && root.hasFx2A
                                accentValue: root.hasFx2A
                                tipText: Translation.tr("Segundo efecto en serie en Pista A · se aplica en orden FX 1 → FX 2")
                                onClicked: fxA2Menu.open()
                                MixOptionMenu {
                                    id: fxA2Menu; y: fxA2Btn.height + 4
                                    options: MixLogic.FX_TYPES
                                    selectedId: root.draft?.fx_a_2?.type || "none"
                                    onPicked: optionId => root.applyFxType(true, String(optionId), 2)
                                }
                            }
                            AbstractButton {
                                id: removeFxA2Btn
                                Layout.alignment: Qt.AlignVCenter
                                Layout.rightMargin: 4
                                implicitWidth: 26
                                implicitHeight: 26
                                padding: 0
                                hoverEnabled: true
                                onClicked: root.removeFxSlot2(true)
                                HoverHandler { cursorShape: Qt.PointingHandCursor }
                                background: Rectangle {
                                    radius: 6
                                    color: removeFxA2Btn.hovered ? root.colSurfaceHover : "transparent"
                                }
                                contentItem: MusicIcon {
                                    anchors.centerIn: parent
                                    symbol: "close"
                                    size: 14
                                    color: removeFxA2Btn.hovered ? "#F08A8A" : root.colTextSubtle
                                }
                                MusicToolTip {
                                    requireOverlay: false
                                    text: Translation.tr("Quitar Efecto 2 de Pista A (volver a Ninguno)")
                                }
                            }
                        }
                    }

                    // Clean 1px center hairline separating left & right parameter columns
                    Rectangle {
                        Layout.preferredWidth: 1
                        Layout.fillHeight: true
                        Layout.topMargin: 6
                        Layout.bottomMargin: 6
                        color: root.colHairline
                    }

                    // Right Column: Efectos B (+ opcional Efecto 2 B) · Looping A · Looping B · Beatmatching
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignTop
                        spacing: 1

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 3
                            ParamRow {
                                id: fxBBtn
                                barColor: root.colFxSendCurve
                                paramLabel: Translation.tr("Efectos")
                                paramSub: root.fxSlot2OpenB ? Translation.tr("Pista B · FX 1") : Translation.tr("Pista B")
                                valueText: MixLogic.fxLabel(root.draft?.fx_b?.type || "none")
                                activeState: root.canvasTool === "fx" && (root.activeFxSlotB === 1 || !root.hasFx2B)
                                accentValue: (root.draft?.fx_b?.type || "none") !== "none"
                                tipText: root.hasFx2B
                                    ? Translation.tr("Efecto 1 de Pista B · se aplica en serie antes del Efecto 2 (FX 1 → FX 2)")
                                    : Translation.tr("Efecto de Pista B · usá + para apilar un segundo efecto en serie (FX 1 → FX 2)")
                                onClicked: fxBMenu.open()
                                MixOptionMenu {
                                    id: fxBMenu; y: fxBBtn.height + 4
                                    options: MixLogic.FX_TYPES
                                    selectedId: root.draft?.fx_b?.type || "none"
                                    onPicked: optionId => root.applyFxType(false, String(optionId), 1)
                                }
                            }
                            AbstractButton {
                                id: addFxB2Btn
                                visible: !root.fxSlot2OpenB
                                Layout.alignment: Qt.AlignVCenter
                                Layout.rightMargin: 4
                                implicitWidth: 26
                                implicitHeight: 26
                                padding: 0
                                hoverEnabled: true
                                onClicked: {
                                    root.fxSlot2OpenB = true;
                                    Qt.callLater(() => fxB2Menu.open());
                                }
                                HoverHandler { cursorShape: Qt.PointingHandCursor }
                                background: Rectangle {
                                    radius: 6
                                    color: addFxB2Btn.hovered ? root.colSurfaceHover : "transparent"
                                    border.width: addFxB2Btn.hovered ? 1 : 0
                                    border.color: root.colHairlineStrong
                                }
                                contentItem: MusicIcon {
                                    anchors.centerIn: parent
                                    symbol: "add"
                                    size: 15
                                    color: addFxB2Btn.hovered ? root.colTextPrimary : root.colTextMuted
                                }
                                MusicToolTip {
                                    requireOverlay: false
                                    maxTextWidth: 300
                                    text: Translation.tr("Agregar Efecto 2 en serie en Pista B (FX 1 → FX 2)")
                                }
                            }
                        }

                        Rectangle {
                            visible: root.fxSlot2OpenB
                            Layout.fillWidth: true; Layout.leftMargin: 10; Layout.rightMargin: 10
                            Layout.preferredHeight: 1; color: root.colHairline
                        }

                        RowLayout {
                            visible: root.fxSlot2OpenB
                            Layout.fillWidth: true
                            spacing: 3
                            ParamRow {
                                id: fxB2Btn
                                barColor: root.colFxSendCurve2
                                accentColor: root.colFxSendCurve2
                                paramLabel: Translation.tr("Efecto 2")
                                paramSub: Translation.tr("Pista B")
                                valueText: MixLogic.fxLabel(root.draft?.fx_b_2?.type || "none")
                                activeState: root.canvasTool === "fx" && root.activeFxSlotB === 2 && root.hasFx2B
                                accentValue: root.hasFx2B
                                tipText: Translation.tr("Segundo efecto en serie en Pista B · se aplica en orden FX 1 → FX 2")
                                onClicked: fxB2Menu.open()
                                MixOptionMenu {
                                    id: fxB2Menu; y: fxB2Btn.height + 4
                                    options: MixLogic.FX_TYPES
                                    selectedId: root.draft?.fx_b_2?.type || "none"
                                    onPicked: optionId => root.applyFxType(false, String(optionId), 2)
                                }
                            }
                            AbstractButton {
                                id: removeFxB2Btn
                                Layout.alignment: Qt.AlignVCenter
                                Layout.rightMargin: 4
                                implicitWidth: 26
                                implicitHeight: 26
                                padding: 0
                                hoverEnabled: true
                                onClicked: root.removeFxSlot2(false)
                                HoverHandler { cursorShape: Qt.PointingHandCursor }
                                background: Rectangle {
                                    radius: 6
                                    color: removeFxB2Btn.hovered ? root.colSurfaceHover : "transparent"
                                }
                                contentItem: MusicIcon {
                                    anchors.centerIn: parent
                                    symbol: "close"
                                    size: 14
                                    color: removeFxB2Btn.hovered ? "#F08A8A" : root.colTextSubtle
                                }
                                MusicToolTip {
                                    requireOverlay: false
                                    text: Translation.tr("Quitar Efecto 2 de Pista B (volver a Ninguno)")
                                }
                            }
                        }

                        Rectangle { Layout.fillWidth: true; Layout.leftMargin: 10; Layout.rightMargin: 10; Layout.preferredHeight: 1; color: root.colHairline }

                        ParamRow {
                            id: loopABtn
                            barColor: Number(root.draft?.loop_a_beats || 0) > 0 ? MusicStyle.colPrimary : root.colTextSubtle
                            paramLabel: Translation.tr("Looping")
                            paramSub: Translation.tr("Pista A")
                            valueText: root.labelInList(MixLogic.LOOP_BEATS_OPTIONS, Number(root.draft?.loop_a_beats || 0))
                            accentValue: Number(root.draft?.loop_a_beats || 0) > 0
                            tipText: Translation.tr("Repite un bucle sincronizado al beat (1/8 a 16 beats) en Pista A durante la mezcla")
                            onClicked: loopAMenu.open()
                            MixOptionMenu {
                                id: loopAMenu; y: loopABtn.height + 4
                                options: MixLogic.LOOP_BEATS_OPTIONS
                                selectedId: Number(root.draft?.loop_a_beats || 0)
                                onPicked: optionId => root.applyDraftPatch({ mode: "custom", preset_name: "custom", bypass: false, loop_a_beats: Number(optionId) }, true, true)
                            }
                        }

                        Rectangle { Layout.fillWidth: true; Layout.leftMargin: 10; Layout.rightMargin: 10; Layout.preferredHeight: 1; color: root.colHairline }

                        ParamRow {
                            id: loopBBtn
                            barColor: Number(root.draft?.loop_b_beats || 0) > 0 ? MusicStyle.colPrimary : root.colTextSubtle
                            paramLabel: Translation.tr("Looping")
                            paramSub: Translation.tr("Pista B")
                            valueText: root.labelInList(MixLogic.LOOP_BEATS_OPTIONS, Number(root.draft?.loop_b_beats || 0))
                            accentValue: Number(root.draft?.loop_b_beats || 0) > 0
                            tipText: Translation.tr("Repite un bucle sincronizado en Pista B antes de soltar la canción completa")
                            onClicked: loopBMenu.open()
                            MixOptionMenu {
                                id: loopBMenu; y: loopBBtn.height + 4
                                options: MixLogic.LOOP_BEATS_OPTIONS
                                selectedId: Number(root.draft?.loop_b_beats || 0)
                                onPicked: optionId => root.applyDraftPatch({ mode: "custom", preset_name: "custom", bypass: false, loop_b_beats: Number(optionId) }, true, true)
                            }
                        }

                        Rectangle { Layout.fillWidth: true; Layout.leftMargin: 10; Layout.rightMargin: 10; Layout.preferredHeight: 1; color: root.colHairline }

                        ParamRow {
                            id: softEntryBtn
                            barColor: root.softEntryBeats > 0 ? "#63E69A" : root.colTextSubtle
                            accentColor: "#63E69A"
                            paramLabel: Translation.tr("Entrada suave")
                            paramSub: Translation.tr("Pista B")
                            valueText: root.labelInList(MixLogic.SOFT_ENTRY_OPTIONS, root.softEntryBeats)
                            accentValue: root.softEntryBeats > 0
                            tipText: Translation.tr("Aplica una curva S independiente al arranque de Pista B sin tocar Volumen ni Efectos.")
                            onClicked: softEntryMenu.open()
                            MixOptionMenu {
                                id: softEntryMenu; y: softEntryBtn.height + 4
                                options: MixLogic.SOFT_ENTRY_OPTIONS
                                selectedId: root.softEntryBeats
                                onPicked: optionId => root.applyDraftPatch({ mode: "custom", preset_name: "custom", bypass: false, soft_entry_beats: Number(optionId) }, true, false)
                            }
                        }

                        Rectangle { Layout.fillWidth: true; Layout.leftMargin: 10; Layout.rightMargin: 10; Layout.preferredHeight: 1; color: root.colHairline }

                        ParamRow {
                            id: bmBtn
                            barColor: root.beatmatchOn ? MusicStyle.colPrimary : root.colTextSubtle
                            paramLabel: Translation.tr("Beatmatching")
                            valueText: root.labelInList(MixLogic.BEATMATCH_MODES, root.beatmatchMode)
                            accentValue: root.beatmatchOn
                            tipText: Translation.tr("Iguala automáticamente el BPM de ambas canciones manteniendo la afinación original")
                            onClicked: bmMenu.open()
                            MixOptionMenu {
                                id: bmMenu; y: bmBtn.height + 4
                                options: MixLogic.BEATMATCH_MODES
                                selectedId: root.beatmatchMode
                                onPicked: optionId => root.applyDraftPatch({ mode: "custom", preset_name: "custom", bypass: false, beatmatch_mode: String(optionId) }, true, true)
                            }
                        }
                    }
                }
            }

            // ── 7. Bottom Scrollable Macro-Preset Strip (Spotify sober rounded-rectangular chips) ─
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                AbstractButton {
                    id: presetLeftBtn
                    implicitWidth: 30; implicitHeight: 34; padding: 0; hoverEnabled: true
                    enabled: presetFlick.contentX > 1
                    onClicked: presetFlick.scrollBy(-Math.max(200, Math.round(presetFlick.width * 0.45)))
                    HoverHandler { cursorShape: presetLeftBtn.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
                    background: Rectangle {
                        radius: 8
                        color: presetLeftBtn.enabled ? (presetLeftBtn.hovered ? root.colSurfaceHover : root.colSurface1) : "transparent"
                        border.width: presetLeftBtn.enabled ? 1 : 0; border.color: root.colHairline
                    }
                    contentItem: MusicIcon {
                        anchors.centerIn: parent; symbol: "chevron_left"; size: 18
                        color: presetLeftBtn.enabled ? root.colTextPrimary : root.colTextSubtle
                        opacity: presetLeftBtn.enabled ? 1.0 : 0.35
                    }
                }

                Flickable {
                    id: presetFlick
                    Layout.fillWidth: true
                    implicitHeight: 36
                    contentWidth: presetRow.implicitWidth
                    contentHeight: height
                    clip: true
                    flickableDirection: Flickable.HorizontalFlick
                    boundsBehavior: Flickable.StopAtBounds

                    readonly property real maxScrollX: Math.max(0, contentWidth - width)
                    function scrollBy(delta: real): void {
                        contentX = Math.max(0, Math.min(maxScrollX, contentX + delta));
                    }
                    onWidthChanged: if (contentX > maxScrollX) contentX = maxScrollX
                    onContentWidthChanged: if (contentX > maxScrollX) contentX = maxScrollX

                    Behavior on contentX {
                        enabled: MusicStyle.animate && !presetFlick.dragging
                        NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                    }

                    WheelHandler {
                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                        onWheel: event => {
                            event.accepted = true;
                            if (presetFlick.maxScrollX <= 1) return;
                            const delta = Math.abs(event.angleDelta.x) > Math.abs(event.angleDelta.y)
                                ? -event.angleDelta.x * 0.85
                                : -event.angleDelta.y * 0.85;
                            presetFlick.scrollBy(delta);
                        }
                    }

                    Row {
                        id: presetRow
                        spacing: 8
                        height: parent.height

                        AbstractButton {
                            id: customChip
                            readonly property bool sel: root.isCustom && root.activePreset === "custom"
                            implicitHeight: 34; height: implicitHeight
                            implicitWidth: Math.ceil(customRow.implicitWidth) + 28; width: implicitWidth
                            padding: 0
                            anchors.verticalCenter: parent.verticalCenter
                            hoverEnabled: true
                            onClicked: root.applyDraftPatch({ mode: "custom", preset_name: "custom" }, true, false)
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            background: Rectangle {
                                radius: 8
                                color: customChip.sel ? "#F4F5F7" : (customChip.hovered ? root.colSurfaceHover : root.colSurface1)
                                border.width: 1
                                border.color: customChip.sel ? "#F4F5F7" : root.colHairline
                            }
                            contentItem: Row {
                                id: customRow; anchors.centerIn: parent; spacing: 6
                                MusicIcon {
                                    anchors.verticalCenter: parent.verticalCenter; symbol: "tune"; size: 14
                                    color: customChip.sel ? "#121212" : root.colTextMuted
                                }
                                MusicText {
                                    wrapMode: Text.NoWrap
                                    anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("Personalizado")
                                    color: customChip.sel ? "#121212" : "#D6DAE2"
                                    font.pixelSize: 12; font.weight: customChip.sel ? Font.Bold : Font.Medium
                                }
                            }
                        }

                        Repeater {
                            model: MixLogic.PRESETS
                            delegate: AbstractButton {
                                id: pBtn; required property var modelData
                                readonly property bool selected: (modelData.id === "auto" && root.modeStr === "auto")
                                    || (modelData.id === "no_mix" && root.isNoMix)
                                    || (modelData.id === "no_transition" && root.isNoTransition)
                                    || (modelData.id !== "auto" && modelData.id !== "no_mix" && !root.isNoMix && root.activePreset === modelData.id)
                                implicitHeight: 34; height: implicitHeight
                                implicitWidth: Math.ceil(pRow.implicitWidth) + 28; width: implicitWidth
                                padding: 0
                                anchors.verticalCenter: parent.verticalCenter
                                hoverEnabled: true
                                onClicked: root.applyMacroPreset(modelData.id)
                                HoverHandler { cursorShape: Qt.PointingHandCursor }

                                background: Rectangle {
                                    radius: 8
                                    color: pBtn.selected ? "#F4F5F7" : (pBtn.hovered ? root.colSurfaceHover : root.colSurface1)
                                    border.width: 1
                                    border.color: pBtn.selected ? "#F4F5F7" : root.colHairline
                                }
                                contentItem: Row {
                                    id: pRow; anchors.centerIn: parent; spacing: 5
                                    MusicIcon {
                                        visible: pBtn.modelData.id === "auto" || pBtn.modelData.id === "no_mix"
                                        anchors.verticalCenter: parent.verticalCenter
                                        symbol: pBtn.modelData.id === "no_mix" ? "link_off" : "auto_awesome"
                                        size: 13
                                        color: pBtn.selected ? "#121212" : (pBtn.modelData.id === "no_mix" ? root.colTextMuted : MusicStyle.colPrimary)
                                    }
                                    MusicText {
                                        wrapMode: Text.NoWrap
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: (pBtn.modelData.id === "auto" && pBtn.selected && root.autoInfo?.resolvedPreset)
                                            ? ("Auto · " + MixLogic.transitionLabel({ mode: "custom", preset_name: root.autoInfo.resolvedPreset }))
                                            : pBtn.modelData.label
                                        color: pBtn.selected ? "#121212" : "#D6DAE2"
                                        font.pixelSize: 12; font.weight: pBtn.selected ? Font.Bold : Font.Medium
                                    }
                                }
                                MusicToolTip {
                                    requireOverlay: false
                                    maxTextWidth: 280
                                    extraVisibleCondition: Boolean(pBtn.modelData.desc)
                                    text: pBtn.modelData.desc || ""
                                }
                            }
                        }
                    }
                }

                AbstractButton {
                    id: presetRightBtn
                    implicitWidth: 30; implicitHeight: 34; padding: 0; hoverEnabled: true
                    enabled: presetFlick.contentX < presetFlick.maxScrollX - 1
                    onClicked: presetFlick.scrollBy(Math.max(200, Math.round(presetFlick.width * 0.45)))
                    HoverHandler { cursorShape: presetRightBtn.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
                    background: Rectangle {
                        radius: 8
                        color: presetRightBtn.enabled ? (presetRightBtn.hovered ? root.colSurfaceHover : root.colSurface1) : "transparent"
                        border.width: presetRightBtn.enabled ? 1 : 0; border.color: root.colHairline
                    }
                    contentItem: MusicIcon {
                        anchors.centerIn: parent; symbol: "chevron_right"; size: 18
                        color: presetRightBtn.enabled ? root.colTextPrimary : root.colTextSubtle
                        opacity: presetRightBtn.enabled ? 1.0 : 0.35
                    }
                }
            }
        }

        // ── Quick Guide Popover (`?` button) — plain, friendly 4-point onboarding ──
        Rectangle {
            id: helpPopover
            visible: root.helpOpen
            z: 25
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.topMargin: root.isFullscreen ? 58 : 56
            anchors.rightMargin: root.isFullscreen ? 20 : 18
            width: Math.min(parent.width - 36, 404)
            implicitHeight: helpCol.implicitHeight + 28
            height: implicitHeight
            radius: 14
            color: "#1B1B1E"
            border.width: 1
            border.color: root.colHairlineStrong

            // Absorb clicks inside popover so cardEventShield doesn't close it
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                onPressed: mouse => { mouse.accepted = true; }
                onWheel: wheel => { wheel.accepted = true; }
            }

            ColumnLayout {
                id: helpCol
                anchors.left: parent.left; anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 14
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    MusicText {
                        text: Translation.tr("Guía rápida del Mixer")
                        color: root.colTextPrimary
                        font.pixelSize: 13
                        font.weight: Font.Bold
                    }
                    Item { Layout.fillWidth: true }
                    AbstractButton {
                        implicitWidth: 24; implicitHeight: 24; padding: 0; hoverEnabled: true
                        onClicked: root.helpOpen = false
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        background: Rectangle { radius: 12; color: parent.hovered ? root.colSurfaceHover : "transparent" }
                        contentItem: MusicIcon { anchors.centerIn: parent; symbol: "close"; size: 15; color: root.colTextMuted }
                    }
                }

                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: root.colHairline }

                component HelpRow: RowLayout {
                    property string iconName: ""
                    property string heading: ""
                    property string body: ""
                    Layout.fillWidth: true
                    spacing: 10
                    Rectangle {
                        Layout.alignment: Qt.AlignTop
                        Layout.topMargin: 2
                        Layout.preferredWidth: 26; Layout.preferredHeight: 26; radius: 7
                        color: root.colSurface2
                        border.width: 1; border.color: root.colHairline
                        MusicIcon { anchors.centerIn: parent; symbol: parent.parent.iconName; size: 14; color: root.colTextPrimary }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        MusicText {
                            Layout.fillWidth: true
                            text: parent.parent.heading
                            color: root.colTextPrimary
                            font.pixelSize: 12; font.weight: Font.DemiBold
                        }
                        MusicText {
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            text: parent.parent.body
                            color: root.colTextMuted
                            font.pixelSize: 11
                            lineHeightMode: Text.ProportionalHeight
                            lineHeight: 1.32
                        }
                    }
                }

                HelpRow {
                    iconName: "graphic_eq"
                    heading: Translation.tr("Alinear ondas y compases (1–32 bars)")
                    body: Translation.tr("Arrastrá las ondas (o usá < >) para hacer coincidir los bombos. Elegí abajo cuántos compases dura el cruce; mantené Shift para ajuste libre.")
                }
                HelpRow {
                    iconName: "timeline"
                    heading: Translation.tr("Curvas, Snap y Alternado A↔B")
                    body: Translation.tr("Clic suma nodo, arrastrar moldea y doble clic borra. En Volumen, los patrones siguen el Snap activo; combiná Sube y Baja normal en Pista A + Invertido en Pista B (o Alternado A↔B) para mashups pregunta-respuesta.")
                }
                HelpRow {
                    iconName: "sync"
                    heading: Translation.tr("Beatmatching y compatibilidad armónica (1B, 8A)")
                    body: Translation.tr("Beatmatching iguala el ritmo de ambas canciones sin alterar la afinación. El código Camelot indica si sus tonos combinan bien.")
                }
                HelpRow {
                    iconName: "keyboard"
                    heading: Translation.tr("Atajos útiles")
                    body: Translation.tr("Espacio: reproducir vista previa con pre-roll · Ctrl+Z: deshacer · F / F11: pantalla completa · Ctrl + rueda: zoom.")
                }
            }
        }
    }
}
