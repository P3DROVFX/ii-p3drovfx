// Transition seam thumbnail ("emenda"): deck A fills the block, deck B rises over it
// using the transition's real volume curves (exact 41-sample emenda()/seam()/LEAD maths).
// Single SDF ShaderEffect with 3 mat4 uniforms (48 floats) + smooth GPU morph, zero layers.
import QtQuick
import qs.music
import "../../MusicMixLogic.js" as MixLogic

Item {
    id: root

    property string kind: "mix"           // "mix" | "cut" | "nomix" | "pending"
    property int bars: 8
    property var volA: [[0, 1], [0.5, 0.707], [1, 0]]
    property var volB: [[0, 0], [0.5, 0.707], [1, 1]]
    property string interp: "cosine"
    property color deckAColor: MusicStyle.colPrimaryContainer
    property color deckBColor: MusicStyle.colTertiaryContainer
    property color gapColor: MusicStyle.colLayer1
    property color pendingColor: MusicStyle.colSurfaceHigh
    property color lineColor: MusicStyle.colOnSurface
    property real cornerRadius: MusicStyle.radiusTiny
    property real progress: -1            // 0..1 shows live playhead line; <0 hides
    property real gapWidth: 2.0

    readonly property var _leadMap: ({ 1: 0.4, 2: 0.32, 4: 0.24, 8: 0.15, 16: 0.06, 32: 0.02 })
    readonly property real _lead: _leadMap[root.bars] !== undefined ? _leadMap[root.bars] : 0.15

    property matrix4x4 _a0: Qt.matrix4x4()
    property matrix4x4 _a1: Qt.matrix4x4()
    property matrix4x4 _a2: Qt.matrix4x4()
    property matrix4x4 _p0: Qt.matrix4x4()
    property matrix4x4 _p1: Qt.matrix4x4()
    property matrix4x4 _p2: Qt.matrix4x4()
    property real _prevLead: 0.15
    property real _morph: 1.0
    property bool _ready: false

    implicitWidth: MusicStyle.mixSeamRowW
    implicitHeight: MusicStyle.mixSeamRowH

    function _sample(k) {
        const t = Math.max(0.0, Math.min(1.0, k / 40.0));
        const a = MixLogic.evalCurve(root.volA, t, root.interp, 1 - t);
        const b = MixLogic.evalCurve(root.volB, t, root.interp, t);
        return (a + b) < 0.02 ? 0.5 : (b / (a + b));
    }

    function _packMat(offset) {
        const s = i => root._sample(offset + i);
        // GLSL mat4 reads column-major; Qt.matrix4x4 args are row-major, so transpose indices.
        return Qt.matrix4x4(
            s(0),  s(4),  s(8),  s(12),
            s(1),  s(5),  s(9),  s(13),
            s(2),  s(6),  s(10), s(14),
            s(3),  s(7),  s(11), s(15)
        );
    }

    function _syncCurves(animateChange) {
        const n0 = root._packMat(0);
        const n1 = root._packMat(16);
        const n2 = root._packMat(32);
        if (!root._ready || !animateChange || !MusicStyle.animate) {
            root._p0 = n0; root._p1 = n1; root._p2 = n2;
            root._a0 = n0; root._a1 = n1; root._a2 = n2;
            root._prevLead = root._lead;
            root._morph = 1.0;
            root._ready = true;
            return;
        }
        morphAnim.stop();
        root._p0 = root._a0; root._p1 = root._a1; root._p2 = root._a2;
        root._a0 = n0; root._a1 = n1; root._a2 = n2;
        root._prevLead = root._lead;
        root._morph = 0.0;
        morphAnim.start();
    }

    Component.onCompleted: root._syncCurves(false)
    onVolAChanged: if (root._ready) root._syncCurves(true)
    onVolBChanged: if (root._ready) root._syncCurves(true)
    onInterpChanged: if (root._ready) root._syncCurves(true)
    onBarsChanged: if (root._ready) root._syncCurves(true)

    NumberAnimation {
        id: morphAnim
        target: root
        property: "_morph"
        from: 0.0
        to: 1.0
        duration: MusicStyle.motionFast.duration
        easing.type: Easing.OutCubic
    }

    ShaderEffect {
        anchors.fill: parent
        property vector2d size: Qt.vector2d(Math.max(1, width), Math.max(1, height))
        property real cornerRadius: root.cornerRadius
        property real gapWidth: root.gapWidth
        property real kind: root.kind === "pending" ? 3.0
            : (root.kind === "nomix" ? 2.0 : (root.kind === "cut" ? 1.0 : 0.0))
        property real lead: root._lead
        property real prevLead: root._prevLead
        property real morph: root._morph
        property real progress: root.progress
        property color deckAColor: root.deckAColor
        property color deckBColor: root.deckBColor
        property color gapColor: root.gapColor
        property color pendingColor: root.pendingColor
        property color lineColor: root.lineColor
        property matrix4x4 a0: root._a0
        property matrix4x4 a1: root._a1
        property matrix4x4 a2: root._a2
        property matrix4x4 p0: root._p0
        property matrix4x4 p1: root._p1
        property matrix4x4 p2: root._p2
        fragmentShader: Qt.resolvedUrl("shaders/mixSeam.frag.qsb")
    }
}
