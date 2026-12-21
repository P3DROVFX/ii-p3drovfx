import QtQuick
import QtQuick.Shapes
import qs.modules.common.widgets
import qs.weather.components

/**
 * Semi-ellipse sun path from (16, 96) to (184, 96) with rx=84, ry=78 (logical 200x110).
 * Track stroke 10 in colLayer2; daylight progress in colTertiary; Sunny MaterialShape
 * (24 px) at current sun position. At night, progress is hidden and sun rests at left end.
 */
Item {
    id: root

    /// Daylight progress 0..1 (0 at night)
    property real progress: 0.5
    property bool night: false
    property color colTrack: WeatherStyle.colLayer2
    property color colProgress: WeatherStyle.colTertiary
    property color colSun: WeatherStyle.colTertiary

    implicitWidth: 170
    implicitHeight: 99

    readonly property real sx: width / 200.0
    readonly property real sy: height / 110.0
    readonly property real f: root.night ? 0 : Math.max(0, Math.min(1, root.progress))
    readonly property real angle: Math.PI * (1.0 - root.f)
    readonly property real sunX: (100.0 + 84.0 * Math.cos(root.angle)) * root.sx
    readonly property real sunY: (96.0 - 78.0 * Math.sin(root.angle)) * root.sy

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        // Background semi-ellipse track
        ShapePath {
            strokeWidth: Math.max(6, Math.round(10 * root.sx))
            strokeColor: root.colTrack
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            startX: 16 * root.sx
            startY: 96 * root.sy

            PathArc {
                x: 184 * root.sx
                y: 96 * root.sy
                radiusX: 84 * root.sx
                radiusY: 78 * root.sy
                useLargeArc: false
                direction: PathArc.Clockwise
            }
        }

        // Active daylight arc
        ShapePath {
            strokeWidth: (!root.night && root.f > 0.01) ? Math.max(6, Math.round(10 * root.sx)) : 0
            strokeColor: root.colProgress
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            startX: 16 * root.sx
            startY: 96 * root.sy

            PathArc {
                x: root.sunX
                y: root.sunY
                radiusX: 84 * root.sx
                radiusY: 78 * root.sy
                useLargeArc: false
                direction: PathArc.Clockwise
            }
        }
    }

    // Sun marker
    MaterialShape {
        width: 24
        height: 24
        x: Math.round(root.sunX - width / 2)
        y: Math.round(root.sunY - height / 2)
        shape: MaterialShape.Shape.Sunny
        color: root.night ? WeatherStyle.colSubtext : root.colSun
    }
}
