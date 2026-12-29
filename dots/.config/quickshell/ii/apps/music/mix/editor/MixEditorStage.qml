pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music
import "../../MusicMixLogic.js" as MixLogic

// Two-track timeline stage with deck cards, rounded blocks, beat/bar grid,
// static batched waveforms, Shape-based curves, bar ruler (range drag), playhead, and zoom/pan.
Item {
    id: root

    required property MixEditorController ed

    // The editor sets (and animates) the height.
    readonly property real laneH: Math.max(80, (height - rulerH) / 2)
    readonly property real rulerH: 34
    readonly property real deckW: width < 680 ? 156 : 200
    readonly property real laneGap: 4
    readonly property real trackW: Math.max(120, width - deckW - laneGap)
    readonly property bool cueMode: root.ed.tool === "waves" || root.ed.bars <= 0
    readonly property bool showCurve: !root.cueMode && root.ed.bars > 0
    readonly property real cutGap: root.ed.isNoMix ? 16 : 2

    // Normalized overlap window inside track area (matches prototype CW * 0.5 * zoom)
    readonly property real baseOverlapW: root.ed.bars <= 0 ? 0.0 : root.trackW * 0.5
    readonly property real contentW: root.trackW * root.ed.zoom
    readonly property real scrollPx: root.ed.scrollFrac * root.contentW

    // Overlap start/end in viewport coordinates of the track area
    readonly property real rawCenter: root.contentW * 0.5
    readonly property real overlapStartX: (root.ed.bars <= 0 ? root.rawCenter : (root.rawCenter - (root.baseOverlapW * root.ed.zoom) * 0.5)) - root.scrollPx
    readonly property real overlapEndX: (root.ed.bars <= 0 ? root.rawCenter : (root.rawCenter + (root.baseOverlapW * root.ed.zoom) * 0.5)) - root.scrollPx
    readonly property real overlapW: Math.max(0, root.overlapEndX - root.overlapStartX)

    // Smooth animated height & fade
    implicitHeight: 366

    function fmtMmSs(sec: real): string {
        const s = Math.max(0, Math.floor(Number(sec) || 0));
        return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0");
    }

    function axisLabels(): var {
        if (root.ed.tool === "eq") return [Translation.tr("+6 dB"), Translation.tr("Normal"), Translation.tr("Muted")];
        if (root.ed.tool === "filter") return [Translation.tr("No bass"), Translation.tr("Normal"), Translation.tr("Muffled")];
        if (root.ed.tool === "fx") return [Translation.tr("Full level"), "", Translation.tr("Dry")];
        return [Translation.tr("Full level"), "", Translation.tr("Muted")];
    }

    function secondaryCurvesFor(isA: bool): var {
        void root.ed.draftVersion;
        if (!root.ed.draft) return [];
        const p = isA ? "a_" : "b_";
        if (root.ed.tool === "eq") {
            const out = [];
            const bands = ["low", "mid", "high"];
            for (let i = 0; i < bands.length; i++) {
                if (bands[i] !== root.ed.eqBand) out.push(root.ed.curvePointsFor(p + bands[i]));
            }
            return out;
        }
        if (root.ed.tool === "fx") {
            const otherSlot = (isA ? root.ed.fxSlotA : root.ed.fxSlotB) === 1 ? 0 : 1;
            const key = (isA ? "fx_a" : "fx_b") + (otherSlot === 1 ? "_2" : "");
            return [root.ed.curvePointsFor(key)];
        }
        return [];
    }

    // The curves of the other tools; the ones that do nothing stay out.
    function curvesBehind(isA: bool): var {
        void root.ed.draftVersion;
        if (!root.ed.draft || root.ed.bars <= 0 || !MusicStore.mixCurvesBehind) return [];
        const deck = isA ? "a" : "b", out = [];
        const add = (kind, key, rest) => {
            const points = root.ed.curvePointsFor(key);
            if (rest < 0 || points.some(p => Math.abs(Number(p[1]) - rest) > 0.01))
                out.push({ kind: kind, points: points, interp: root.ed.curveInterpFor(key) });
        };
        if (root.ed.tool !== "volume") add("volume", "vol_" + deck, -1);
        if (root.ed.tool !== "eq") for (const band of ["low", "mid", "high"]) add("eq", deck + "_" + band, 0.5);
        if (root.ed.tool !== "filter") add("filter", "filter_" + deck, 0.5);
        if (root.ed.tool !== "fx") for (const slot of [0, 1])
            if (String(root.ed.fxMeta(isA, slot).type || "none") !== "none") add("fx", "fx_" + deck + (slot ? "_2" : ""), 0);
        return out;
    }

    function xToT(vx: real): real {
        if (root.overlapW <= 1) return 0;
        return Math.max(0, Math.min(1, (vx - root.overlapStartX) / root.overlapW));
    }

    function yToV(vy: real): real {
        const pad = 26;
        const inner = Math.max(1, root.laneH - pad * 2);
        return Math.max(0, Math.min(1, (root.laneH - pad - vy) / inner));
    }

    // Reusable track lane component
    component TrackLane: Item {
        id: lane
        required property bool isDeckA
        readonly property color bg: isDeckA ? MusicStyle.colPrimaryContainer : MusicStyle.colTertiaryContainer
        readonly property color fg: isDeckA ? MusicStyle.colOnPrimaryContainer : MusicStyle.colOnTertiaryContainer
        readonly property real cueSec: isDeckA ? root.ed.outCueSec : root.ed.inCueSec
        readonly property real winSec: isDeckA ? root.ed.windowSecA : root.ed.windowSecB
        readonly property real bpm: isDeckA ? root.ed.bpmA : root.ed.bpmB
        readonly property real loopBeats: isDeckA ? root.ed.loopABeats : root.ed.loopBBeats
        readonly property var ana: isDeckA ? root.ed.analysisA : root.ed.analysisB
        readonly property real dimOp: (root.ed.curveTarget === "both" || (isDeckA ? root.ed.curveTarget === "A" : root.ed.curveTarget === "B")) ? 1.0 : 0.45
        // Kept inside the lane, so its own corners always show: clipping is square.
        readonly property real blockStart: isDeckA ? 0 : Math.max(0, root.overlapStartX + (root.ed.bars > 0 ? 0 : root.cutGap * 0.5))
        readonly property real blockEnd: isDeckA ? Math.min(root.trackW, root.overlapEndX - (root.ed.bars > 0 ? 0 : root.cutGap * 0.5)) : root.trackW
        readonly property bool blockTouchesDeck: isDeckA || blockStart < 1
        readonly property real sideRoom: isDeckA ? (root.trackW - root.overlapEndX) : root.overlapStartX

        property real dragStartX: 0
        property real dragStartCue: 0
        property bool draggingWave: false
        property bool waveMoved: false
        property int draggingNodeIdx: -1

        RowLayout {
            anchors.fill: parent
            spacing: root.laneGap

            MixEditorDeckCard {
                Layout.preferredWidth: root.deckW
                Layout.fillHeight: true
                isDeckA: lane.isDeckA
                track: lane.isDeckA ? root.ed.fromTrack : root.ed.toTrack
                bpm: lane.isDeckA ? root.ed.baseBpmA : root.ed.baseBpmB
                camelot: String(lane.ana?.camelot || (lane.isDeckA ? root.ed.fromTrack?.camelot : root.ed.toTrack?.camelot) || "")
                speed: lane.isDeckA ? root.ed.speedA : root.ed.speedB
                onBpmClicked: root.ed.openBpmCard(lane.isDeckA ? "A" : "B")
                onSpeedDecremented: root.ed.nudgeSpeed(lane.isDeckA, -0.01)
                onSpeedIncremented: root.ed.nudgeSpeed(lane.isDeckA, 0.01)
                onSpeedReset: root.ed.setSpeed(lane.isDeckA, 1.0)
            }

            // Clipped lane background
            Rectangle {
                id: trackBox
                Layout.fillWidth: true
                Layout.fillHeight: true
                topLeftRadius: MusicStyle.mixInnerRadiusWide
                bottomLeftRadius: MusicStyle.mixInnerRadiusWide
                topRightRadius: 28
                bottomRightRadius: 28
                color: MusicStyle.colLayer1
                clip: true

                // Deck colored block
                Rectangle {
                    id: deckBlock
                    x: lane.blockStart
                    y: 0
                    width: Math.max(0, lane.blockEnd - lane.blockStart)
                    height: parent.height
                    topLeftRadius: lane.blockTouchesDeck ? MusicStyle.mixInnerRadiusWide : 28
                    bottomLeftRadius: topLeftRadius
                    topRightRadius: 28
                    bottomRightRadius: 28
                    color: lane.bg
                    clip: true

                    // Overlap tint clipped strictly to deck block's rounded outer corner
                    Rectangle {
                        visible: root.ed.bars > 0
                        x: Math.max(0, root.overlapStartX - deckBlock.x)
                        y: 0
                        width: Math.max(0, Math.min(deckBlock.width, root.overlapEndX - deckBlock.x) - x)
                        height: parent.height
                        topLeftRadius: x < 1 ? deckBlock.topLeftRadius : 0
                        bottomLeftRadius: topLeftRadius
                        topRightRadius: x + width > deckBlock.width - 1 ? 28 : 0
                        bottomRightRadius: topRightRadius
                        color: lane.fg
                        opacity: 0.1
                    }

                    // Beat & bar grid inside overlap (inset along the 28px corner arc so lines never poke out)
                    Item {
                        visible: root.ed.bars > 0
                        x: root.overlapStartX - deckBlock.x
                        y: 0
                        width: root.overlapW
                        height: parent.height
                        Repeater {
                            model: root.ed.bars > 0 ? Math.min(256, root.ed.bars * 4 + 1) : 0
                            delegate: Rectangle {
                                required property int index
                                readonly property bool isBar: (index % 4) === 0
                                readonly property real stepPx: root.overlapW / Math.max(1, root.ed.bars * 4)
                                readonly property real lx: index * stepPx - 0.75
                                readonly property real cornerR: 28
                                readonly property real blockX: root.overlapStartX - deckBlock.x + lx + 0.75
                                readonly property real distEdge: Math.min(deckBlock.width - blockX, lane.blockTouchesDeck ? cornerR : blockX)
                                readonly property real vInset: (distEdge >= 0 && distEdge < cornerR)
                                    ? (cornerR - Math.sqrt(Math.max(0, cornerR * cornerR - (cornerR - distEdge) * (cornerR - distEdge))))
                                    : 0
                                visible: (isBar || stepPx >= 7) && distEdge > 0.8
                                x: lx
                                y: vInset
                                width: 1.5
                                height: Math.max(0, parent.height - vInset * 2)
                                color: lane.fg
                                opacity: isBar ? 0.34 : 0.12
                            }
                        }
                    }

                    // Loop markers in waves mode
                    Item {
                        visible: lane.loopBeats > 0 && root.ed.bars > 0 && root.cueMode
                        x: root.overlapStartX - deckBlock.x
                        y: 8
                        width: root.overlapW
                        height: 8
                        Repeater {
                            model: {
                                if (!visible || lane.loopBeats <= 0) return 0;
                                return Math.min(64, Math.ceil((root.ed.bars * 4) / lane.loopBeats));
                            }
                            delegate: Rectangle {
                                required property int index
                                readonly property real lw: (lane.loopBeats / Math.max(1, root.ed.bars * 4)) * root.overlapW
                                x: index * Math.max(lw, 6) + 2
                                width: Math.max(3, Math.min(lw, root.overlapW - index * Math.max(lw, 6)) - 4)
                                height: 8
                                radius: 4
                                color: lane.fg
                                opacity: 0.95
                            }
                        }
                    }
                }

                // Static waveform layer (never repainted on drag or playhead move)
                MixEditorWaveLayer {
                    anchors.fill: parent
                    isDeckA: lane.isDeckA
                    analysis: lane.ana
                    barColor: lane.fg
                    cueSec: lane.cueSec
                    winSec: lane.winSec
                    overlapStartX: root.overlapStartX
                    overlapEndX: root.overlapEndX
                    blockStart: lane.blockStart
                    blockEnd: lane.blockEnd
                    loopBeats: lane.loopBeats
                    bpm: lane.bpm
                    barsActive: root.ed.bars > 0
                    waveFocus: root.cueMode
                    volCurve: {
                        void root.ed.draftVersion;
                        return root.ed.curvePointsFor(lane.isDeckA ? "vol_a" : "vol_b");
                    }
                    volInterp: root.ed.curveInterpFor("vol_a")
                }

                MixEditorCurvesBehind {
                    anchors.fill: parent
                    curves: root.curvesBehind(lane.isDeckA)
                    ink: lane.fg
                    overlapStartX: root.overlapStartX
                    overlapEndX: root.overlapEndX
                }

                MixEditorKickLayer {
                    anchors.fill: parent
                    visible: MusicStore.mixKickMarks && root.ed.bars > 0
                    opacity: root.cueMode ? 1 : 0.35
                    isDeckA: lane.isDeckA
                    places: lane.isDeckA ? root.ed.kickPlacesA : root.ed.kickPlacesB
                    others: lane.isDeckA ? root.ed.kickPlacesB : root.ed.kickPlacesA
                    windowSec: root.ed.windowSecA
                    beatSec: root.ed.beatSecA
                    ink: lane.fg
                    overlapStartX: root.overlapStartX
                    overlapEndX: root.overlapEndX
                    from: lane.blockStart
                    to: lane.blockEnd
                }

                // Curve layer (cross-fades on tool change)
                MixEditorCurveLayer {
                    anchors.fill: parent
                    opacity: root.showCurve ? 1.0 : 0.0
                    visible: opacity > 0.01
                    isDeckA: lane.isDeckA
                    lineColor: lane.fg
                    deckBgColor: lane.bg
                    primaryPoints: {
                        void root.ed.draftVersion;
                        return root.ed.activeCurvePoints(lane.isDeckA);
                    }
                    secondaryCurves: root.secondaryCurvesFor(lane.isDeckA)
                    defaultInterp: root.ed.activeCurveDefaultInterp()
                    hasCenterBase: root.ed.tool === "eq" || root.ed.tool === "filter"
                    overlapStartX: root.overlapStartX
                    overlapEndX: root.overlapEndX
                    dimOpacity: lane.dimOp
                    hoveredNode: root.ed.hoveredNode
                    grabbedNode: root.ed.grabbedNode
                    tool: root.ed.tool

                    Behavior on opacity {
                        enabled: MusicStyle.animate
                        NumberAnimation { duration: MusicStyle.motionFast.duration }
                    }
                }

                // Cue readout (on waves mode or hard cut)
                Column {
                    visible: root.cueMode && lane.sideRoom > 140
                    x: lane.isDeckA ? (root.overlapEndX + 22) : 22
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 0

                    MusicText {
                        text: {
                            if (lane.isDeckA) return Translation.tr("Leaves at");
                            return lane.cueSec < 0 ? Translation.tr("Waits") : Translation.tr("Enters at");
                        }
                        font.pixelSize: 15
                        font.weight: 600
                        color: MusicStyle.colSubtext
                    }
                    MusicText {
                        text: {
                            if (!lane.isDeckA && lane.cueSec < 0) return MusicStyle.decimal((-lane.cueSec).toFixed(1)) + " s";
                            return root.fmtMmSs(lane.cueSec);
                        }
                        font.pixelSize: 44
                        axes: MusicStyle.axesMixCueValue
                        color: MusicStyle.colOnSurface
                    }
                }

                // Axis labels (on curve tools)
                Item {
                    visible: root.showCurve && lane.sideRoom > 86
                    anchors.fill: parent
                    readonly property var labels: root.axisLabels()
                    readonly property real lx: lane.isDeckA ? (root.overlapEndX + 12) : 0
                    readonly property real lw: lane.isDeckA ? Math.max(0, lane.sideRoom - 18) : Math.max(0, root.overlapStartX - 12)

                    MusicText {
                        x: parent.lx; width: parent.lw; y: 20
                        horizontalAlignment: lane.isDeckA ? Text.AlignLeft : Text.AlignRight
                        text: parent.labels[0]
                        font.pixelSize: 13; font.weight: 650; color: MusicStyle.colSubtext
                    }
                    MusicText {
                        x: parent.lx; width: parent.lw; y: parent.height * 0.5 - 8
                        visible: parent.labels[1].length > 0
                        horizontalAlignment: lane.isDeckA ? Text.AlignLeft : Text.AlignRight
                        text: parent.labels[1]
                        font.pixelSize: 13; font.weight: 650; color: MusicStyle.colSubtext
                    }
                    MusicText {
                        x: parent.lx; width: parent.lw; y: parent.height - 34
                        horizontalAlignment: lane.isDeckA ? Text.AlignLeft : Text.AlignRight
                        text: parent.labels[2]
                        font.pixelSize: 13; font.weight: 650; color: MusicStyle.colSubtext
                    }
                }

                // Pointer interaction area (drag wave, drag/add/delete curve points, wheel zoom/pan)
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: root.cueMode ? (lane.draggingWave ? Qt.ClosedHandCursor : Qt.OpenHandCursor) : (lane.draggingNodeIdx >= 0 ? Qt.ClosedHandCursor : Qt.CrossCursor)

                    function _hitNode(mx, my) {
                        const pts = root.ed.activeCurvePoints(lane.isDeckA);
                        if (!Array.isArray(pts)) return -1;
                        const pad = 26;
                        const inner = Math.max(1, trackBox.height - pad * 2);
                        let best = -1, bestD = 15;
                        for (let i = 0; i < pts.length; i++) {
                            const nx = root.overlapStartX + Number(pts[i][0]) * root.overlapW;
                            const ny = trackBox.height - pad - Number(pts[i][1]) * inner;
                            const d = Math.hypot(mx - nx, my - ny);
                            if (d < bestD) { bestD = d; best = i; }
                        }
                        return best;
                    }

                    onPressed: mouse => {
                        if (mouse.button === Qt.RightButton) {
                            if (root.showCurve) {
                                const hit = _hitNode(mouse.x, mouse.y);
                                if (hit >= 0) root.ed.deletePoint(lane.isDeckA, hit);
                            }
                            return;
                        }
                        if (root.cueMode) {
                            lane.draggingWave = true;
                            lane.dragStartX = mouse.x;
                            lane.dragStartCue = lane.cueSec;
                            lane.waveMoved = false;
                            return;
                        }
                        if (mouse.x < root.overlapStartX - 10 || mouse.x > root.overlapEndX + 10) return;
                        const hit = _hitNode(mouse.x, mouse.y);
                        if (hit >= 0) {
                            lane.draggingNodeIdx = hit;
                            root.ed.pushUndo();
                            root.ed.grabbedNode = { deck: lane.isDeckA ? "A" : "B", index: hit };
                        } else {
                            // Only near the line: a stray click must not bend the curve.
                            const lineV = MixLogic.evalCurve(root.ed.activeCurvePoints(lane.isDeckA), root.xToT(mouse.x),
                                root.ed.activeCurveDefaultInterp(), 0.5);
                            if (Math.abs(lineV - root.yToV(mouse.y)) * (trackBox.height - 52) > 22) return;
                            const idx = root.ed.insertPoint(lane.isDeckA, root.xToT(mouse.x), root.yToV(mouse.y));
                            if (idx >= 0) {
                                lane.draggingNodeIdx = idx;
                                root.ed.grabbedNode = { deck: lane.isDeckA ? "A" : "B", index: idx };
                            }
                        }
                    }

                    onPositionChanged: mouse => {
                        if (lane.draggingWave) {
                            const dx = mouse.x - lane.dragStartX;
                            if (!lane.waveMoved && Math.abs(dx) < 2) return;
                            const pps = Math.max(1, root.overlapW || root.trackW * 0.25) / Math.max(0.5, lane.winSec);
                            const free = (mouse.modifiers & Qt.ShiftModifier) !== 0;
                            // One undo step for the whole drag.
                            root.ed.setCue(lane.isDeckA, lane.dragStartCue - dx / pps, free, !lane.waveMoved);
                            lane.waveMoved = true;
                            return;
                        }
                        if (lane.draggingNodeIdx >= 0) {
                            const free = (mouse.modifiers & Qt.ShiftModifier) !== 0;
                            root.ed.movePoint(lane.isDeckA, lane.draggingNodeIdx, root.xToT(mouse.x), root.yToV(mouse.y), false, free, 7 / Math.max(1, root.overlapW));
                            return;
                        }
                        if (root.showCurve) {
                            const hit = _hitNode(mouse.x, mouse.y);
                            root.ed.hoveredNode = hit >= 0 ? { deck: lane.isDeckA ? "A" : "B", index: hit } : null;
                        }
                    }

                    onReleased: mouse => {
                        if (lane.draggingWave) {
                            lane.draggingWave = false;
                            return;
                        }
                        if (lane.draggingNodeIdx >= 0) {
                            lane.draggingNodeIdx = -1;
                            root.ed.grabbedNode = null;
                        }
                    }

                    onDoubleClicked: mouse => {
                        if (root.showCurve) {
                            const hit = _hitNode(mouse.x, mouse.y);
                            if (hit >= 0) root.ed.deletePoint(lane.isDeckA, hit);
                        }
                    }

                    onExited: {
                        if (lane.draggingNodeIdx < 0 && root.ed.hoveredNode?.deck === (lane.isDeckA ? "A" : "B")) {
                            root.ed.hoveredNode = null;
                        }
                    }

                    onWheel: wheel => {
                        if ((wheel.modifiers & Qt.ControlModifier) !== 0) {
                            const factor = wheel.angleDelta.y > 0 ? 1.25 : 0.8;
                            root.ed.zoomBy(factor, Math.max(0, Math.min(1, wheel.x / Math.max(1, width))));
                        } else if (root.ed.zoom > 1.01) {
                            const delta = (wheel.angleDelta.x !== 0 ? -wheel.angleDelta.x : -wheel.angleDelta.y) / Math.max(1, root.contentW) * 0.5;
                            root.ed.setScroll(root.ed.scrollFrac + delta);
                        }
                        wheel.accepted = true;
                    }
                }
            }
        }
    }

    // Track A lane
    TrackLane {
        id: laneA
        isDeckA: true
        x: 0; y: 0
        width: parent.width
        height: root.laneH
    }

    // Beside the ruler, under the first deck: show the curves of the other tools too.
    RippleButton {
        id: behindBtn
        readonly property bool on: MusicStore.mixCurvesBehind
        visible: root.ed.bars > 0
        y: root.laneH + 4
        width: root.deckW - kicksBtn.width - 4
        height: root.rulerH - 8
        buttonRadius: height / 2
        colBackground: behindBtn.on ? MusicStyle.colPrimary : MusicStyle.colSecondaryContainer
        colBackgroundHover: behindBtn.on ? MusicStyle.colPrimaryHover : MusicStyle.colSecondaryContainerHover
        colRipple: behindBtn.on ? MusicStyle.colPrimaryActive : MusicStyle.colSecondaryContainerActive
        activeFocusOnTab: true
        Accessible.role: Accessible.CheckBox
        Accessible.name: behindLabel.text
        Accessible.checked: behindBtn.on
        onClicked: MusicStore.mixCurvesBehind = !MusicStore.mixCurvesBehind
        contentItem: Item {
            Row {
                anchors.centerIn: parent
                spacing: 6
                MusicIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    symbol: "stacked_line_chart"
                    size: 18
                    filled: MusicStyle.mixIconFilled
                    color: behindLabel.color
                }
                MusicText {
                    id: behindLabel
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, behindBtn.width - 44)
                    elide: Text.ElideRight
                    text: Translation.tr("Other curves")
                    font.pixelSize: 13
                    font.weight: 650
                    color: behindBtn.on ? MusicStyle.colOnPrimary : MusicStyle.colOnSecondaryContainer
                }
            }
        }
        MusicToolTip { visible: behindBtn.hovered; text: Translation.tr("Show the curves of the other tools behind this one") }
        MusicFocusRing { target: behindBtn }
    }

    // And where the kicks of the two songs land.
    RippleButton {
        id: kicksBtn
        readonly property bool on: MusicStore.mixKickMarks
        visible: root.ed.bars > 0
        x: root.deckW - width
        y: behindBtn.y
        width: 40
        height: behindBtn.height
        buttonRadius: height / 2
        colBackground: kicksBtn.on ? MusicStyle.colPrimary : MusicStyle.colSecondaryContainer
        colBackgroundHover: kicksBtn.on ? MusicStyle.colPrimaryHover : MusicStyle.colSecondaryContainerHover
        colRipple: kicksBtn.on ? MusicStyle.colPrimaryActive : MusicStyle.colSecondaryContainerActive
        activeFocusOnTab: true
        Accessible.role: Accessible.CheckBox
        Accessible.name: Translation.tr("Mark the kicks")
        Accessible.checked: kicksBtn.on
        onClicked: MusicStore.mixKickMarks = !MusicStore.mixKickMarks
        contentItem: Item {
            MusicIcon {
                anchors.centerIn: parent
                symbol: "align_justify_center"
                size: 18
                filled: MusicStyle.mixIconFilled
                color: kicksBtn.on ? MusicStyle.colOnPrimary : MusicStyle.colOnSecondaryContainer
            }
        }
        MusicToolTip { visible: kicksBtn.hovered; text: Translation.tr("Mark where the kicks of both songs land") }
        MusicFocusRing { target: kicksBtn }
    }

    // Bar ruler between tracks (drag to select range)
    Item {
        id: ruler
        x: root.deckW + root.laneGap
        y: root.laneH
        width: root.trackW
        height: root.rulerH
        clip: true

        Rectangle {
            visible: root.ed.bars > 0
            x: root.overlapStartX + ((root.ed.rangeStartBar - 1) / Math.max(1, root.ed.bars)) * root.overlapW
            y: 5
            width: Math.max(0, ((root.ed.rangeEndBar - root.ed.rangeStartBar + 1) / Math.max(1, root.ed.bars)) * root.overlapW)
            height: root.rulerH - 10
            radius: 12
            color: MusicStyle.colSecondaryContainer
        }

        Repeater {
            model: root.ed.bars > 0 ? Math.min(32, root.ed.bars) : 0
            delegate: MusicText {
                required property int index
                readonly property int barNum: index + 1
                readonly property real barW: root.overlapW / Math.max(1, root.ed.bars)
                readonly property int step: barW < 14 ? 4 : (barW < 24 ? 2 : 1)
                readonly property real cx: root.overlapStartX + (index + 0.5) * barW
                visible: (index % step) === 0 && cx > 8 && cx < ruler.width - 8
                x: cx - width * 0.5
                y: (root.rulerH - height) * 0.5
                text: String(barNum)
                font.pixelSize: 13
                font.weight: 700
                color: (barNum >= root.ed.rangeStartBar && barNum <= root.ed.rangeEndBar)
                    ? MusicStyle.colOnSecondaryContainer
                    : MusicStyle.colSubtext
            }
        }

        Repeater {
            model: MusicStore.mixKickMarks && root.ed.bars > 0 ? 2 : 0
            delegate: MixEditorKickLayer {
                id: ticks
                required property int index
                anchors.fill: parent
                ruler: true
                isDeckA: ticks.index === 0
                places: ticks.isDeckA ? root.ed.kickPlacesA : root.ed.kickPlacesB
                others: ticks.isDeckA ? root.ed.kickPlacesB : root.ed.kickPlacesA
                windowSec: root.ed.windowSecA
                beatSec: root.ed.beatSecA
                ink: MusicStyle.colOnSurfaceVariant
                overlapStartX: root.overlapStartX
                overlapEndX: root.overlapEndX
                from: Math.max(0, root.overlapStartX - 3)
                to: Math.min(ruler.width, root.overlapEndX + 3)
            }
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: root.ed.bars > 0 ? Qt.SizeHorCursor : Qt.ArrowCursor
            property int anchorBar: 1
            function _barAt(mx) {
                if (root.ed.bars <= 0 || root.overlapW <= 1) return 1;
                const f = Math.max(0, Math.min(0.9999, (mx - root.overlapStartX) / root.overlapW));
                return Math.floor(f * root.ed.bars) + 1;
            }
            onPressed: mouse => {
                if (root.ed.bars <= 0) return;
                anchorBar = _barAt(mouse.x);
                root.ed.setRange(anchorBar, anchorBar);
            }
            onPositionChanged: mouse => {
                if (!pressed || root.ed.bars <= 0) return;
                root.ed.setRange(anchorBar, _barAt(mouse.x));
            }
            onDoubleClicked: root.ed.resetRange()
        }
    }

    // Track B lane
    TrackLane {
        id: laneB
        isDeckA: false
        x: 0; y: root.laneH + root.rulerH
        width: parent.width
        height: root.laneH
    }

    // Playhead overlay (only visible when previewing; draggable by the pill or vertical needle)
    Item {
        id: playheadOverlay
        visible: root.ed.previewPlaying
        x: root.deckW + root.laneGap
        y: 0
        width: root.trackW
        height: root.height
        clip: true
        z: 10

        property bool dragging: false
        property real dragPh: 0

        onVisibleChanged: if (!visible) dragging = false

        readonly property real minPh: root.ed.previewPrerollSec > 0
            ? -(root.ed.previewPrerollSec / Math.max(0.5, root.ed.windowSecA))
            : -1.0
        readonly property real maxPh: (root.ed.bars > 0 ? 1.0 : 0.0) + (root.ed.previewPostrollSec > 0
            ? (root.ed.previewPostrollSec / Math.max(0.5, root.ed.windowSecB))
            : 1.0)
        readonly property real ph: dragging ? dragPh : root.ed.previewTimeline
        // A cut is drawn with 2 bars per quarter of the track, the unit of the timeline there.
        readonly property real unitW: root.ed.bars > 0 ? root.overlapW : root.trackW * 0.25
        readonly property real phX: root.overlapStartX + ph * unitW

        function xToPh(localX: real): real {
            const raw = (localX - root.overlapStartX) / Math.max(1, unitW);
            return Math.max(minPh, Math.min(maxPh, raw));
        }

        function beginScrub(localX: real): void {
            dragging = true;
            dragPh = xToPh(localX);
            root.ed.seekPreview(dragPh, false);
        }

        function moveScrub(localX: real): void {
            if (!dragging) return;
            dragPh = xToPh(localX);
            root.ed.seekPreview(dragPh, false);
        }

        function endScrub(localX: real): void {
            if (!dragging) return;
            dragPh = xToPh(localX);
            root.ed.seekPreview(dragPh, true);
            dragging = false;
        }

        // Wide invisible grab strip along the vertical needle so dragging is effortless.
        Item {
            id: needleGrab
            x: playheadOverlay.phX - 9
            y: 0
            width: 18
            height: parent.height

            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                y: 0
                width: (playheadOverlay.dragging || needleMouse.containsMouse || pillMouse.containsMouse) ? 4 : 3
                height: parent.height
                radius: width * 0.5
                color: MusicStyle.colOnSurface
                Behavior on width {
                    enabled: MusicStyle.animate
                    NumberAnimation { duration: MusicStyle.motionFast.duration }
                }
            }

            MouseArea {
                id: needleMouse
                anchors.fill: parent
                hoverEnabled: true
                preventStealing: true
                cursorShape: playheadOverlay.dragging ? Qt.ClosedHandCursor : Qt.SizeHorCursor
                onPressed: mouse => playheadOverlay.beginScrub(needleMouse.mapToItem(playheadOverlay, mouse.x, 0).x)
                onPositionChanged: mouse => playheadOverlay.moveScrub(needleMouse.mapToItem(playheadOverlay, mouse.x, 0).x)
                onReleased: mouse => playheadOverlay.endScrub(needleMouse.mapToItem(playheadOverlay, mouse.x, 0).x)
                onCanceled: playheadOverlay.dragging = false
            }
        }

        Rectangle {
            id: phPill
            x: Math.max(0, Math.min(parent.width - width, playheadOverlay.phX - width * 0.5))
            y: root.laneH + 3
            height: root.rulerH - 6
            width: phLbl.implicitWidth + 22
            radius: 14
            color: MusicStyle.colOnSurface
            scale: playheadOverlay.dragging ? 1.06 : (pillMouse.containsMouse ? 1.03 : 1.0)
            Behavior on scale {
                enabled: MusicStyle.animate
                NumberAnimation { duration: MusicStyle.motionFast.duration }
            }
            MusicText {
                id: phLbl
                anchors.centerIn: parent
                font.pixelSize: 13
                font.weight: 750
                color: MusicStyle.colBackground
                text: {
                    // Outside the mix, the time in the song that is sounding; inside, bar and beat.
                    const ph = playheadOverlay.ph;
                    if (ph < 0) return MusicStyle.formatTime(1000 * Math.max(0, root.ed.outCueSec + ph * root.ed.windowSecA));
                    if (root.ed.bars <= 0 || ph >= 1) return MusicStyle.formatTime(1000 * Math.max(0, root.ed.inCueSec + ph * root.ed.windowSecB));
                    const b = Math.floor(ph * root.ed.bars * 4);
                    return (Math.floor(b / 4) + 1) + "." + ((b % 4) + 1);
                }
            }
            MouseArea {
                id: pillMouse
                anchors.fill: parent
                anchors.margins: -3
                hoverEnabled: true
                preventStealing: true
                cursorShape: playheadOverlay.dragging ? Qt.ClosedHandCursor : Qt.SizeHorCursor
                onPressed: mouse => playheadOverlay.beginScrub(pillMouse.mapToItem(playheadOverlay, mouse.x, 0).x)
                onPositionChanged: mouse => playheadOverlay.moveScrub(pillMouse.mapToItem(playheadOverlay, mouse.x, 0).x)
                onReleased: mouse => playheadOverlay.endScrub(pillMouse.mapToItem(playheadOverlay, mouse.x, 0).x)
                onCanceled: playheadOverlay.dragging = false
            }
        }
    }

    // Thin scroll thumb when zoomed
    Rectangle {
        visible: root.ed.zoom > 1.01
        x: root.deckW + root.laneGap + root.ed.scrollFrac * root.trackW
        y: root.height + 2
        width: Math.max(24, (1.0 / root.ed.zoom) * root.trackW)
        height: 4
        radius: 2
        color: MusicStyle.colOutline
        opacity: 0.65
    }
}
