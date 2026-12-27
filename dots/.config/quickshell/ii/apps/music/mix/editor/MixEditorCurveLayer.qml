pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import qs.music
import "../../MusicMixLogic.js" as MixLogic

// GPU Shape-based automation curve renderer with fill, dashed center line,
// secondary faint curves (other EQ bands / other FX slot), handles, and drag bubble.
Item {
    id: root

    required property bool isDeckA
    required property color lineColor
    required property color deckBgColor
    required property var primaryPoints
    required property var secondaryCurves    // Array of point arrays
    required property string defaultInterp
    required property bool hasCenterBase     // true for EQ and Filter
    required property real overlapStartX
    required property real overlapEndX
    required property real dimOpacity
    required property var hoveredNode        // { deck, index } | null
    required property var grabbedNode        // { deck, index } | null
    required property string tool

    readonly property real padV: 26
    readonly property real overlapW: Math.max(1, root.overlapEndX - root.overlapStartX)
    readonly property real innerH: Math.max(1, height - padV * 2)
    readonly property string deckId: root.isDeckA ? "A" : "B"

    function xForT(t: real): real {
        return root.overlapStartX + Math.max(0, Math.min(1, t)) * root.overlapW;
    }

    function yForV(v: real): real {
        return height - root.padV - Math.max(0, Math.min(1, v)) * root.innerH;
    }

    function _sampleCurve(pts, closeToBase): var {
        if (!Array.isArray(pts) || pts.length < 2) return [];
        const steps = Math.max(48, Math.min(260, Math.round(root.overlapW / 3)));
        const out = [];
        const baseY = root.yForV(root.hasCenterBase ? 0.5 : 0.0);
        if (closeToBase) out.push(Qt.point(root.xForT(0), baseY));
        for (let i = 0; i <= steps; i++) {
            const t = i / steps;
            const v = MixLogic.evalCurve(pts, t, root.defaultInterp, root.hasCenterBase ? 0.5 : 0.0);
            out.push(Qt.point(root.xForT(t), root.yForV(v)));
        }
        if (closeToBase) out.push(Qt.point(root.xForT(1), baseY));
        return out;
    }

    // Dashed center line for EQ / Filter
    Shape {
        anchors.fill: parent
        visible: root.hasCenterBase
        opacity: 0.4
        ShapePath {
            fillColor: "transparent"
            strokeColor: root.lineColor
            strokeWidth: 1.5
            strokeStyle: ShapePath.DashLine
            dashPattern: [5, 5]
            startX: root.overlapStartX
            startY: root.yForV(0.5)
            PathLine { x: root.overlapEndX; y: root.yForV(0.5) }
        }
    }

    // Fill area under primary curve
    Shape {
        // The plain renderer: the curve one drops an area whose first point sits on its base.
        // The 4 px line covers the edge.
        anchors.fill: parent
        opacity: 0.24 * root.dimOpacity
        ShapePath {
            fillColor: root.lineColor
            strokeColor: "transparent"
            PathPolyline { path: root._sampleCurve(root.primaryPoints, true) }
        }
    }

    // Secondary curves (faint)
    Repeater {
        // By index: a list inside modelData is no longer a JS array.
        model: root.secondaryCurves.length
        delegate: Shape {
            id: ghost
            required property int index
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            opacity: 0.4
            ShapePath {
                fillColor: "transparent"
                strokeColor: root.lineColor
                strokeWidth: 1.5
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                PathPolyline { path: root._sampleCurve(root.secondaryCurves[ghost.index], false) }
            }
        }
    }

    // Primary curve line
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        opacity: root.dimOpacity
        ShapePath {
            fillColor: "transparent"
            strokeColor: root.lineColor
            strokeWidth: 4
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathPolyline { path: root._sampleCurve(root.primaryPoints, false) }
        }
    }

    // Snap vertical guide while grabbing a point
    Rectangle {
        visible: root.grabbedNode !== null && root.grabbedNode.deck === root.deckId
        x: {
            if (!visible || !Array.isArray(root.primaryPoints)) return 0;
            const idx = root.grabbedNode.index;
            if (idx < 0 || idx >= root.primaryPoints.length) return 0;
            return root.xForT(Number(root.primaryPoints[idx][0])) - 0.75;
        }
        y: 0
        width: 1.5
        height: parent.height
        color: root.lineColor
        opacity: 0.35
    }

    // Control point handles
    Repeater {
        model: Array.isArray(root.primaryPoints) ? root.primaryPoints.length : 0
        delegate: Item {
            required property int index
            readonly property var pt: root.primaryPoints[index]
            readonly property bool many: root.primaryPoints.length > 40
            readonly property bool isHot: (root.hoveredNode && root.hoveredNode.deck === root.deckId && root.hoveredNode.index === index)
                || (root.grabbedNode && root.grabbedNode.deck === root.deckId && root.grabbedNode.index === index)
            readonly property real outerR: many ? 3 : (isHot ? 10 : 7.5)
            readonly property real innerR: isHot ? 5 : 3.5

            x: root.xForT(Number(pt[0]))
            y: root.yForV(Number(pt[1]))
            opacity: root.dimOpacity

            Rectangle {
                anchors.centerIn: parent
                width: parent.outerR * 2
                height: parent.outerR * 2
                radius: parent.outerR
                color: root.lineColor
                Behavior on width { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration } }
                Behavior on height { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration } }
            }

            Rectangle {
                visible: !parent.many
                anchors.centerIn: parent
                width: parent.innerR * 2
                height: parent.innerR * 2
                radius: parent.innerR
                color: root.deckBgColor
            }
        }
    }

    // Value bubble while dragging a node
    Rectangle {
        id: bubble
        visible: root.grabbedNode !== null && root.grabbedNode.deck === root.deckId && Array.isArray(root.primaryPoints)
        readonly property int gIdx: (root.grabbedNode && root.grabbedNode.deck === root.deckId) ? root.grabbedNode.index : -1
        readonly property var gpt: (gIdx >= 0 && Array.isArray(root.primaryPoints) && gIdx < root.primaryPoints.length) ? root.primaryPoints[gIdx] : null
        x: gpt ? Math.max(4, Math.min(root.width - width - 4, root.xForT(Number(gpt[0])) - width / 2)) : 0
        y: gpt ? Math.max(4, root.yForV(Number(gpt[1])) - height - 14) : 0
        height: 26
        width: bubbleLbl.implicitWidth + 16
        radius: 13
        color: MusicStyle.colOnSurface

        MusicText {
            id: bubbleLbl
            anchors.centerIn: parent
            font.pixelSize: 12
            font.weight: 700
            color: MusicStyle.colBackground
            text: {
                if (!bubble.gpt) return "";
                const v = Number(bubble.gpt[1]);
                if (root.tool === "filter") return MixLogic.djFilterReadout(v).label;
                if (root.tool === "eq") {
                    const db = Math.round((v * 2 - 1) * 12);
                    return (db > 0 ? "+" : "") + db + " dB";
                }
                return Math.round(v * 100) + "%";
            }
        }
    }
}
