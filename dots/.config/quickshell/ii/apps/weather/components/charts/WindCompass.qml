pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import qs.clock.components
import qs.modules.common.widgets
import qs.weather.components

/**
 * Wind compass (logical -112..+112, rendered at 220x220 or responsive square):
 * - Disc radius 104 with 7% tint of colOnSecondaryContainer
 * - 32 tick dots at radius 86 (skipping cardinals; every 3rd radius 2.8 else 1.6, opacity 0.5)
 * - N/E/S/W labels at radius 86 (N in colPrimary, 15 px bold 800)
 * - Arrow from -74 to +52 with 22 px triangular head and radius-7 tail ring at +62,
 *   rotated by (deg + 180) % 360 (pointing where wind blows toward)
 * - Center Cookie9Sided shape (radius 45) in colPrimary with wind speed & unit in colOnPrimary.
 */
Item {
    id: root

    property real deg: 0
    property string speedText: "0"
    property string unitText: "km/h"
    property color colTintBase: WeatherStyle.colOnSecondaryContainer

    implicitWidth: 220
    implicitHeight: 220

    readonly property real side: Math.min(width, height)
    readonly property real scaleF: side / 224.0
    readonly property real cx: width / 2
    readonly property real cy: height / 2
    readonly property real arrowAngle: ((root.deg + 180) % 360 + 360) % 360

    // Outer subtle disc (radius 104)
    Rectangle {
        width: Math.round(208 * root.scaleF)
        height: width
        radius: width / 2
        anchors.centerIn: parent
        color: WeatherStyle.tint(root.colTintBase, 0.07)
    }

    // 32 tick dots at radius 86 (skipping 0, 8, 16, 24)
    Repeater {
        model: 32

        delegate: Rectangle {
            required property int index
            readonly property bool isCardinal: (index % 8) === 0
            readonly property bool isMajor: (index % 3) === 0
            readonly property real rad: (index * 360.0 / 32.0 - 90.0) * Math.PI / 180.0
            readonly property real dotR: (isMajor ? 2.8 : 1.6) * root.scaleF

            visible: !isCardinal
            width: Math.max(2, Math.round(dotR * 2))
            height: width
            radius: width / 2
            x: Math.round(root.cx + 86 * root.scaleF * Math.cos(rad) - width / 2)
            y: Math.round(root.cy + 86 * root.scaleF * Math.sin(rad) - height / 2)
            color: root.colTintBase
            opacity: 0.5
        }
    }

    // Cardinal labels N / E / S / W at radius 86
    Repeater {
        model: [
            { label: "N", angle: -90, primary: true },
            { label: "E", angle: 0,   primary: false },
            { label: "S", angle: 90,  primary: false },
            { label: "W", angle: 180, primary: false }
        ]

        delegate: StyledText {
            required property var modelData
            readonly property real rad: modelData.angle * Math.PI / 180.0

            text: modelData.label
            font.family: WeatherStyle.fontMain
            font.pixelSize: Math.max(11, Math.round((modelData.primary ? 15 : 13) * root.scaleF))
            font.weight: modelData.primary ? Font.ExtraBold : Font.Bold
            color: modelData.primary ? WeatherStyle.colPrimary : WeatherStyle.tint(root.colTintBase, 0.72)
            x: Math.round(root.cx + 86 * root.scaleF * Math.cos(rad) - implicitWidth / 2)
            y: Math.round(root.cy + 86 * root.scaleF * Math.sin(rad) - implicitHeight / 2)
        }
    }

    // Rotating wind arrow
    Item {
        anchors.centerIn: parent
        width: Math.round(224 * root.scaleF)
        height: width
        rotation: root.arrowAngle

        Behavior on rotation {
            enabled: !ClockStyle.reducedMotion
            RotationAnimation {
                direction: RotationAnimation.Shortest
                duration: ClockStyle.motionDefault.duration
                easing.type: Easing.OutCubic
            }
        }

        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer

            // Shaft from -56 to +52
            ShapePath {
                strokeWidth: Math.max(3, Math.round(4 * root.scaleF))
                strokeColor: WeatherStyle.colPrimary
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                startX: 112 * root.scaleF
                startY: (112 - 56) * root.scaleF
                PathLine {
                    x: 112 * root.scaleF
                    y: (112 + 54) * root.scaleF
                }
            }

            // Triangular head pointing up (-74 tip, 22 wide at -52)
            ShapePath {
                strokeWidth: 0
                fillColor: WeatherStyle.colPrimary
                startX: 112 * root.scaleF
                startY: (112 - 74) * root.scaleF
                PathLine { x: (112 + 11) * root.scaleF; y: (112 - 52) * root.scaleF }
                PathLine { x: (112 - 11) * root.scaleF; y: (112 - 52) * root.scaleF }
                PathLine { x: 112 * root.scaleF; y: (112 - 74) * root.scaleF }
            }

            // Tail ring at +62, radius 7
            ShapePath {
                strokeWidth: Math.max(2, Math.round(3.5 * root.scaleF))
                strokeColor: WeatherStyle.colPrimary
                fillColor: "transparent"
                startX: (112 + 7) * root.scaleF
                startY: (112 + 62) * root.scaleF
                PathAngleArc {
                    centerX: 112 * root.scaleF
                    centerY: (112 + 62) * root.scaleF
                    radiusX: 7 * root.scaleF
                    radiusY: 7 * root.scaleF
                    startAngle: 0
                    sweepAngle: 360
                }
            }
        }
    }

    // Center Cookie9Sided badge (radius 45 -> diameter 90)
    MaterialShape {
        id: centerBadge
        anchors.centerIn: parent
        width: Math.round(90 * root.scaleF)
        height: width
        shape: MaterialShape.Shape.Cookie9Sided
        color: WeatherStyle.colPrimary

        Column {
            anchors.centerIn: parent
            spacing: -2

            StyledText {
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.speedText
                font.family: WeatherStyle.fontNumbers
                font.variableAxes: WeatherStyle.axesDigitsBold
                font.pixelSize: Math.max(20, Math.round(34 * root.scaleF))
                font.weight: Font.Bold
                color: WeatherStyle.colOnPrimary
            }

            StyledText {
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.unitText
                font.family: WeatherStyle.fontMain
                font.pixelSize: Math.max(10, Math.round(13 * root.scaleF))
                font.weight: Font.DemiBold
                color: WeatherStyle.colOnPrimary
                opacity: 0.9
            }
        }
    }
}
