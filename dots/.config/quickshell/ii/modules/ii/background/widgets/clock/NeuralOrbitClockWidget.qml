pragma ComponentBehavior: Bound

import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.quickToggles.androidStyle.neural
import qs.modules.ii.background.widgets

// The hour stays put. Only the minute badge travels, always right side up.
NeuralDesktopCard {
    id: root

    configEntryName: "neural_clock_orbit"
    neuralCard.lights: Qt.vector4d(0.68, 0.00, 0.00, 0.78)
    readonly property int minute: DateTime.clock.date.getMinutes()
    readonly property real angle: minute * Math.PI / 30
    Accessible.name: DateTime.time + " · " + DateTime.longDate
    onCardTapped: if (canAct && Config.options.clockApp?.enable !== false) GlobalStates.openClockApp("alarms")

    GaugeArc {
        anchors.centerIn: parent
        width: 186
        height: width
        fraction: root.minute / 60
        tint: root.colAccent
        thickness: 5
    }
    Repeater {
        model: 60
        delegate: Rectangle {
            required property int index
            readonly property bool major: index % 5 === 0
            readonly property real angle: index * Math.PI / 30
            width: major ? 5 : 2.5
            height: major ? (root.lifted ? 15 : 10) : 4
            x: 120 + Math.sin(angle) * (84 - height / 2) - width / 2
            y: 120 - Math.cos(angle) * (84 - height / 2) - height / 2
            radius: width / 2
            rotation: index * 6
            color: Qt.alpha(root.colTag, major ? 0.95 : 0.36)
            Behavior on height {
                enabled: root.animate
                NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
            }
        }
    }
    TileLabel {
        anchors.horizontalCenter: parent.horizontalCenter
        y: 62
        height: 20
        width: 88
        text: DateTime.meridiem || DateTime.dayNameShort.toUpperCase()
        horizontalAlignment: Text.AlignHCenter
        weight: 760
        color: root.colTag
    }
    TileLabel {
        anchors.centerIn: parent
        width: 126
        height: 98
        display: true
        text: DateTime.hours
        horizontalAlignment: Text.AlignHCenter
        color: root.colText
    }
    TileLabel {
        anchors.horizontalCenter: parent.horizontalCenter
        y: 158
        width: 82
        height: 20
        text: DateTime.shortDate
        horizontalAlignment: Text.AlignHCenter
        color: root.colText
    }
    NeuralInset {
        width: 46
        height: width
        x: 120 + Math.sin(root.angle) * 90.5 - width / 2
        y: 120 - Math.cos(root.angle) * 90.5 - height / 2
        fill: root.colAccent
        ink: root.colOnAccent
        light: root.colOnAccent
        highlighted: true
        TileLabel {
            anchors.centerIn: parent
            width: 40
            height: 29
            text: DateTime.minutes
            color: root.colOnAccent
            display: true
            horizontalAlignment: Text.AlignHCenter
        }
    }
}
