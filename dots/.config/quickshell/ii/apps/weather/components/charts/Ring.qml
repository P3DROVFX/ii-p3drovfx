import QtQuick
import QtQuick.Shapes
import qs.weather.components

/**
 * Circular progress ring (QtQuick.Shapes PathAngleArc), starting at 12 o'clock.
 */
Item {
    id: root

    property real progress: 0.5
    property real strokeWidth: 10
    property color colTrack: WeatherStyle.colLayer2
    property color colProgress: WeatherStyle.colPrimary

    implicitWidth: 72
    implicitHeight: 72

    readonly property real radius: Math.max(4, Math.min(width, height) / 2 - root.strokeWidth / 2)
    readonly property real frac: Math.max(0, Math.min(1, root.progress))

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            strokeWidth: root.strokeWidth
            strokeColor: root.colTrack
            fillColor: "transparent"
            PathAngleArc {
                centerX: root.width / 2
                centerY: root.height / 2
                radiusX: root.radius
                radiusY: root.radius
                startAngle: -90
                sweepAngle: 360
            }
        }

        ShapePath {
            strokeWidth: root.frac > 0.005 ? root.strokeWidth : 0
            strokeColor: root.colProgress
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            PathAngleArc {
                centerX: root.width / 2
                centerY: root.height / 2
                radiusX: root.radius
                radiusY: root.radius
                startAngle: -90
                sweepAngle: root.frac * 360
            }
        }
    }
}
