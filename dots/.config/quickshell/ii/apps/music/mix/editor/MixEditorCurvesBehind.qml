pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import qs.music
import "../../MusicMixLogic.js" as MixLogic

// The curves of the other tools, thin and in a colour of their own (the dot on each tool's tab),
// behind the one being edited: to line up a cut of the filter with a drop of the volume.
Item {
    id: root

    required property var curves             // [{ kind, points, interp }]
    required property color ink              // what is written on the deck; tells light from dark
    required property real overlapStartX
    required property real overlapEndX
    readonly property real padV: 26          // the same frame as MixEditorCurveLayer
    readonly property real overlapW: Math.max(1, root.overlapEndX - root.overlapStartX)

    Repeater {
        // By index: a list inside modelData is no longer a JS array.
        model: root.curves.length
        delegate: Shape {
            id: line
            required property int index
            readonly property var curve: root.curves[line.index] ?? null
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            opacity: 0.8
            ShapePath {
                fillColor: "transparent"
                strokeColor: MusicStyle.mixCurveColor(line.curve?.kind ?? "", root.ink)
                strokeWidth: 2
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                PathPolyline {
                    path: line.curve ? MixLogic.curveLine(line.curve.points, line.curve.interp, Math.max(48, Math.min(200, root.overlapW / 4)))
                        .map(p => Qt.point(root.overlapStartX + p[0] * root.overlapW,
                            root.height - root.padV - p[1] * (root.height - root.padV * 2))) : []
                }
            }
        }
    }
}
