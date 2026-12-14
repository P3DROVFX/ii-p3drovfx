import QtQuick
import QtQuick.Shapes
import qs.modules.common.widgets
import qs.weather.components

/**
 * 180-degree pressure gauge (950..1050 hPa), radius 50, stroke 10, value centered inside arc.
 */
Item {
    id: root

    property real pressureHpa: 1013
    property string valueText: "1013"
    property string unitText: "hPa"
    property string wordText: ""

    implicitWidth: 156
    implicitHeight: 94

    readonly property real frac: Math.max(0, Math.min(1, (root.pressureHpa - 950.0) / 100.0))
    readonly property real radius: Math.min(width / 2 - 10, height - 16)
    readonly property real cx: width / 2
    readonly property real cy: height - 12

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        // Track 180 deg
        ShapePath {
            strokeWidth: 10
            strokeColor: WeatherStyle.colLayer2
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            PathAngleArc {
                centerX: root.cx
                centerY: root.cy
                radiusX: root.radius
                radiusY: root.radius
                startAngle: 180
                sweepAngle: 180
            }
        }

        // Fill
        ShapePath {
            strokeWidth: root.frac > 0.01 ? 10 : 0
            strokeColor: WeatherStyle.colPrimary
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            PathAngleArc {
                centerX: root.cx
                centerY: root.cy
                radiusX: root.radius
                radiusY: root.radius
                startAngle: 180
                sweepAngle: Math.max(2, root.frac * 180)
            }
        }
    }

    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 0
        spacing: -1

        StyledText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.valueText
            font.family: WeatherStyle.fontNumbers
            font.variableAxes: WeatherStyle.axesDigitsBold
            font.pixelSize: 22
            font.weight: Font.Bold
            color: WeatherStyle.colOnSurface
        }

        StyledText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.unitText
            font.family: WeatherStyle.fontMain
            font.pixelSize: 11
            font.weight: Font.DemiBold
            color: WeatherStyle.colSubtext
        }

        StyledText {
            visible: root.wordText.length > 0
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.wordText
            font.family: WeatherStyle.fontMain
            font.pixelSize: 11
            font.weight: Font.Medium
            color: WeatherStyle.colSubtext
        }
    }
}
