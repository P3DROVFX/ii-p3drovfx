pragma ComponentBehavior: Bound

import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.quickToggles.androidStyle.neural
import qs.modules.ii.background.widgets

NeuralDesktopCard {
    id: root

    configEntryName: "neural_clock_horizon"
    designWidth: 492
    neuralCard.lights: Qt.vector4d(0.93, 1.00, 0.24, 0.00)
    readonly property int minuteOfDay: DateTime.clock.date.getHours() * 60 + DateTime.clock.date.getMinutes()
    readonly property var nextAlarm: live ? AlarmService.nextAlarm(DateTime.clock.date) : null
    Accessible.name: DateTime.time + " · " + DateTime.longDate
    onCardTapped: if (canAct && Config.options.clockApp?.enable !== false) GlobalStates.openClockApp("alarms")

    TileLabel {
        x: 24
        y: 9
        width: 284
        height: 96
        display: true
        text: DateTime.time
        color: root.colText
    }
    TileLabel {
        x: 316
        y: alarm.visible ? 27 : 39
        width: 150
        height: 32
        horizontalAlignment: Text.AlignRight
        font.pixelSize: 18
        fontSizeMode: Text.HorizontalFit
        color: root.colTag
        text: DateTime.longDate
    }
    NeuralPill {
        id: alarm
        visible: root.nextAlarm !== null
        x: 466 - width
        y: 61
        width: Math.min(162, implicitWidth)
        icon: "alarm"
        label: root.nextAlarm ? Qt.locale().toString(root.nextAlarm.at, Config.options.time.format) : ""
        tip: Translation.tr("Next alarm") + " · " + label
        foreground: root.colTag
        color: Qt.alpha(root.colTag, 0.13)
    }

    // The day is laid out in local wall time, including on DST change days.
    Item {
        id: day
        x: 38
        y: 99
        width: 416
        height: 130
        readonly property bool exploring: tracker.inside && root.canAct
        readonly property int minute: exploring
            ? Math.max(0, Math.min(1439, Math.round(1440 * tracker.position.x / width))) : root.minuteOfDay
        readonly property real phase: minute / 1440
        function altitude(at: real): real {
            return 27 + 52 * Math.sin(Math.PI * at);
        }

        NeuralHoverHandler { id: tracker }
        Repeater {
            model: 49
            delegate: Rectangle {
                required property int index
                readonly property real at: index / 48
                width: index % 12 === 0 ? 6 : 4
                height: day.altitude(at)
                x: day.width * at - width / 2
                y: 94 - height
                radius: width / 2
                color: Qt.alpha(root.colAccent, at <= root.minuteOfDay / 1440 ? 0.88 : 0.20)
            }
        }
        Repeater {
            model: 5
            delegate: TileLabel {
                required property int index
                x: index * day.width / 4 - width / 2
                y: 99
                width: 54
                height: 22
                text: index === 4 ? "24" : String(index * 6).padStart(2, "0")
                font.pixelSize: 13
                horizontalAlignment: Text.AlignHCenter
                color: root.colText
            }
        }
        NeuralInset {
            x: Math.max(-26, Math.min(day.width + 26 - width, day.phase * day.width - width / 2))
            y: 94 - day.altitude(day.phase) - height / 2
            height: 42
            width: day.exploring ? 94 : height
            fill: root.colAccent
            light: root.colOnAccent
            ink: root.colOnAccent
            highlighted: true
            Behavior on width {
                enabled: root.animate
                NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
            }
            MaterialSymbol {
                anchors.centerIn: parent
                visible: !day.exploring
                text: day.phase >= 0.25 && day.phase < 0.75 ? "wb_sunny" : "dark_mode"
                iconSize: 26
                fill: 1
                rotation: root.lifted ? 30 : 0
                color: root.colOnAccent
                Behavior on rotation {
                    enabled: root.animate
                    NumberAnimation { duration: 280; easing.type: Easing.OutCubic }
                }
            }
            TileLabel {
                anchors.centerIn: parent
                width: parent.width - 12
                height: 27
                visible: day.exploring
                display: true
                horizontalAlignment: Text.AlignHCenter
                text: Qt.locale().toString(new Date(2000, 0, 1, 0, day.minute), Config.options.time.format)
                color: root.colOnAccent
            }
        }
    }
}
