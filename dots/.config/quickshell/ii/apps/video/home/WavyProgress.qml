pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import qs.modules.common.video
import "HomeShapes.js" as Shapes

// Static M3E wavy progress line (no infinite animation loop).
Item {
    id: root

    property real value: 0
    property real strokeWidth: 3.5
    property real amplitude: 2.2
    property real wavelength: 20
    property color indicatorColor: VideoStyle.colPrimary
    property color trackColor: VideoStyle.alpha(VideoStyle.colText, 0.25)

    readonly property real clamped: Math.max(0, Math.min(1, Number(root.value) || 0))
    readonly property real activeWidth: Math.round(root.width * root.clamped)

    implicitHeight: 10
    implicitWidth: 160

    Rectangle {
        visible: root.width - x > 2
        x: Math.min(root.width, root.activeWidth + (root.activeWidth > 0 ? 6 : 0))
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(0, root.width - x)
        height: Math.max(2, root.strokeWidth - 0.5)
        radius: height / 2
        color: root.trackColor
    }

    Shape {
        visible: root.activeWidth > 2
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            fillColor: "transparent"
            strokeColor: root.indicatorColor
            strokeWidth: root.strokeWidth
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin

            PathSvg {
                path: Shapes.wavyPath(root.activeWidth, root.height / 2, root.amplitude, root.wavelength)
            }
        }
    }
}
