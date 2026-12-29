pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import qs.services
import qs.modules.common.widgets
import qs.modules.common.quickToggles.androidStyle.neural

NeuralWaterCard {
    id: root

    configEntryName: "neural_water_tide"
    neuralCard.lights: Qt.vector4d(0.36, 1.00, 1.00, 0.24)
    Accessible.name: Translation.tr("Water Reminder") + " · " + glasses + "/" + goal

    Rectangle {
        id: bowl
        x: 46
        y: 15
        width: 148
        height: width
        radius: width / 2
        color: Qt.alpha(root.colTag, 0.13)

        property real level: root.progress
        Behavior on level {
            enabled: root.animate
            NumberAnimation { duration: 420; easing.type: Easing.OutCubic }
        }
        // The chord ends on the circle. The two waves bend in opposite
        // directions and flatten near the rim, without a texture mask.
        readonly property real surface: height * (1 - level)
        readonly property real halfChord: Math.sqrt(Math.max(0, surface * (height - surface)))
        property real swell: root.lifted ? -1 : 1
        Behavior on swell {
            enabled: root.animate
            NumberAnimation { duration: 500; easing.type: Easing.OutBack }
        }

        Repeater {
            model: 2
            delegate: Shape {
                id: wave
                required property int index
                anchors.fill: parent
                visible: bowl.level > 0 && bowl.level < 1
                preferredRendererType: Shape.CurveRenderer
                readonly property real amplitude: bowl.swell * (index ? -1 : 1)
                    * Math.min(32, bowl.surface, bowl.height - bowl.surface)
                ShapePath {
                    strokeWidth: -1
                    fillColor: Qt.alpha(root.colAccent, wave.index ? 0.93 : 0.47)
                    startX: bowl.radius - bowl.halfChord
                    startY: bowl.surface
                    PathCubic {
                        x: bowl.radius + bowl.halfChord
                        y: bowl.surface
                        control1X: bowl.radius - bowl.halfChord * 0.15
                        control1Y: bowl.surface + wave.amplitude
                        control2X: bowl.radius + bowl.halfChord * 0.15
                        control2Y: bowl.surface - wave.amplitude
                    }
                    PathArc {
                        x: bowl.radius - bowl.halfChord
                        y: bowl.surface
                        radiusX: bowl.radius
                        radiusY: bowl.radius
                        useLargeArc: bowl.level > 0.5
                        direction: PathArc.Clockwise
                    }
                }
            }
        }
        Rectangle {
            anchors.fill: parent
            radius: bowl.radius
            visible: bowl.level >= 1
            color: root.colAccent
        }
        NeuralInset {
            anchors.centerIn: parent
            width: 58
            height: width
            highlighted: true
            fill: root.colText
            ink: root.contentOn(fill)
            light: root.colAccent
            MaterialSymbol {
                anchors.centerIn: parent
                text: root.progress === 1 ? "check" : "water_drop"
                iconSize: 34
                color: parent.ink
                fill: 1
            }
        }
    }
}
