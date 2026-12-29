// Two-line miniature curve preview rendered with QtQuick.Shapes.
// Used inside Volume, EQ, and Filter sub-preset cards to show the real catalog curves.
import QtQuick
import QtQuick.Shapes
import qs.music
import "../../../MusicMixLogic.js" as MixLogic

Item {
    id: root

    property var curveA: [[0, 1], [1, 0]]
    property var curveB: [[0, 0], [1, 1]]
    property string interp: "smooth"
    property color colorA: MusicStyle.colPrimary
    property color colorB: MusicStyle.colTertiary
    property real lineWidth: 4
    property int samples: 28

    function buildPath(pts, w, h) {
        const out = [];
        const padX = 2;
        const padY = 4;
        const iw = Math.max(1, w - padX * 2);
        const ih = Math.max(1, h - padY * 2);
        const n = Math.max(2, root.samples);
        for (let i = 0; i <= n; i++) {
            const t = i / n;
            const y = MixLogic.evalCurve(pts, t, root.interp, 0.5);
            out.push(Qt.point(padX + t * iw, padY + (1 - y) * ih));
        }
        return out;
    }

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            fillColor: "transparent"
            strokeColor: root.colorA
            strokeWidth: root.lineWidth
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin

            PathPolyline {
                path: root.buildPath(root.curveA, root.width, root.height)
            }
        }

        ShapePath {
            fillColor: "transparent"
            strokeColor: root.colorB
            strokeWidth: root.lineWidth
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin

            PathPolyline {
                path: root.buildPath(root.curveB, root.width, root.height)
            }
        }
    }
}
