pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.quickToggles.androidStyle.neural

NeuralWaterCard {
    id: root

    configEntryName: "neural_water_petals"
    designHeight: 492
    neuralCard.lights: Qt.vector4d(0.00, 0.46, 0.80, 0.00)
    readonly property var week: live ? WaterReminderService.week() : []

    TileLabel {
        x: 19
        y: 12
        width: 202
        height: 45
        display: true
        text: Translation.tr("Hydration")
        color: root.colText
    }
    Item {
        x: 16
        y: 62
        width: 208
        height: width
        rotation: root.lifted ? 9 : 0
        Behavior on rotation {
            enabled: root.animate
            NumberAnimation { duration: 460; easing.type: Easing.OutCubic }
        }
        Repeater {
            model: root.goal
            delegate: Item {
                id: petal
                required property int index
                readonly property bool full: index < root.glasses
                anchors.fill: parent
                rotation: (index + 0.5) * 360 / root.goal
                Rectangle {
                    width: Math.min(58, 370 / root.goal)
                    height: petal.full ? 66 : 56
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 69 - height
                    radius: width / 2
                    bottomLeftRadius: 10
                    bottomRightRadius: 10
                    color: Qt.alpha(root.colAccent, petal.full ? 1 : 0.17)
                    Behavior on color {
                        enabled: root.animate
                        ColorAnimation { duration: 240 }
                    }
                    Behavior on height {
                        enabled: root.animate
                        NumberAnimation { duration: 310; easing.type: Easing.OutBack }
                    }
                }
            }
        }
        NeuralInset {
            anchors.centerIn: parent
            width: 78
            height: width
            fill: root.colText
            light: root.colAccent
            ink: root.contentOn(fill)
            highlighted: true
            MaterialSymbol {
                anchors.centerIn: parent
                color: parent.ink
                text: root.progress >= 1 ? "check" : "water_drop"
                iconSize: 45
                fill: 1
            }
        }
    }
    TileLabel {
        x: 19
        y: 281
        width: 202
        height: 30
        font.pixelSize: 17
        color: root.colTag
        text: Translation.tr("Last 7 days")
    }
    Row {
        x: 15
        y: 317
        Repeater {
            model: root.week
            delegate: Item {
                id: day
                required property var modelData
                required property int index
                width: 30
                height: 93
                readonly property bool active: hover.inside || index === 6
                NeuralHoverHandler { id: hover }
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 19
                    height: 62
                    radius: 10
                    color: Qt.alpha(root.colTag, 0.12)
                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: parent.height * Math.min(1, day.modelData.glasses / root.goal)
                        radius: width / 2
                        color: day.active ? root.colText : root.colAccent
                    }
                }
                TileLabel {
                    y: 65
                    width: 30
                    height: 23
                    horizontalAlignment: Text.AlignHCenter
                    color: day.active ? root.colText : root.colTag
                    weight: day.active ? 870 : 550
                    text: hover.inside ? day.modelData.glasses
                        : Qt.locale(Translation.languageCode).dayName(day.modelData.date.getDay(), Locale.NarrowFormat).toUpperCase()
                }
            }
        }
    }
}
