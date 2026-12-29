pragma ComponentBehavior: Bound

import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

NeuralTile {
    id: root

    card.lights: Qt.vector4d(0.15, 1.00, 1.00, 0.35)
    tooltipText: Translation.tr("Neural Clock")
    actionName: Config.options.clockApp?.enable === false ? "" : Translation.tr("Clock")
    onActivated: GlobalStates.openClockApp("alarms")

    readonly property bool upright: roomHeight > roomWidth * 1.08
    readonly property bool stacked: upright && roomHeight >= 88
    readonly property bool dateVisible: stacked ? roomHeight >= 148 : roomHeight >= 71 || roomWidth >= 248
    readonly property bool shortRow: roomHeight < 71
    readonly property bool hasDial: stacked ? roomHeight > 184 : roomWidth >= 134
    readonly property real dialSize: !hasDial ? 0 : Math.floor(stacked
        ? Math.min(roomWidth, roomHeight * 0.34)
        : Math.min(roomHeight * 0.94, roomWidth * (shortRow ? 0.29 : 0.385)))
    readonly property bool alarmBeside: !stacked && !shortRow && blockWidth >= 252
    readonly property bool alarmFits: stacked ? roomHeight >= 286 : alarmBeside || (roomHeight >= 124 && roomWidth >= 190)
    readonly property var nextAlarm: live && alarmFits ? AlarmService.nextAlarm(DateTime.clock.date) : null
    readonly property string period: DateTime.meridiem
    readonly property real blockWidth: stacked ? roomWidth
        : roomWidth - (hasDial ? dialSize + Math.max(8, roomWidth * 0.04) : 0)
    readonly property real dialGap: stacked && hasDial ? Math.min(22, roomHeight * 0.055) : 0
    readonly property real blockHeight: Math.min(roomHeight - (stacked ? dialSize + dialGap : 0),
        stacked ? blockWidth * 2.08 + (dateVisible ? 32 : 0) + (nextAlarm ? 32 : 0)
            : blockWidth * 0.45 + (dateVisible ? 23 : 0) + (nextAlarm && !alarmBeside ? 32 : 0))

    NeuralDial {
        width: root.dialSize
        height: width
        visible: root.hasDial
        x: root.stacked ? (parent.width - width) / 2 : parent.width - width
        y: root.stacked ? (parent.height - width - root.dialGap - root.blockHeight) / 2 : (parent.height - height) / 2
        minute: DateTime.minuteProgress
        hour: DateTime.hourProgress
        lifted: root.lifted
    }

    Item {
        width: root.blockWidth
        height: root.blockHeight
        y: (parent.height - height + (root.stacked ? root.dialSize + root.dialGap : 0)) / 2

        TileLabel {
            id: dateLine
            visible: root.dateVisible
            readonly property bool beside: root.shortRow && !root.stacked
            width: beside ? parent.width * 0.44 : parent.width - (root.alarmBeside && alarm.visible ? alarm.width + 6 : 0)
            height: !visible ? 0 : beside ? parent.height : Math.min(34, Math.max(19, parent.height * 0.2))
            x: beside ? parent.width - width : 0
            y: root.stacked ? parent.height - height - alarm.height : 0
            horizontalAlignment: root.stacked || beside ? Text.AlignHCenter : Text.AlignLeft
            text: width >= 165 ? DateTime.longDate : width >= 97 ? DateTime.dayNameShort + " · " + DateTime.shortDate : DateTime.shortDate
            color: Appearance.colors.colPrimary
            font.pixelSize: Math.min(22, Math.max(11, Math.round(height * 0.62)))
            fontSizeMode: Text.HorizontalFit
        }

        Item {
            id: timeBox
            width: parent.width - (dateLine.visible && dateLine.beside ? dateLine.width + 6 : 0)
            height: parent.height - (dateLine.beside ? 0 : dateLine.height) - (root.alarmBeside ? 0 : alarm.height)
            y: root.stacked || dateLine.beside ? 0 : dateLine.height
            readonly property real rowHeight: root.stacked ? (height - meridiem.height) / 2 : height

            TileLabel {
                width: parent.width
                height: timeBox.rowHeight
                display: true
                horizontalAlignment: root.stacked || !root.hasDial ? Text.AlignHCenter : Text.AlignLeft
                text: root.stacked ? DateTime.hours : DateTime.time
            }
            TileLabel {
                visible: root.stacked
                y: timeBox.rowHeight
                width: parent.width
                height: timeBox.rowHeight
                display: true
                color: Appearance.colors.colPrimary
                horizontalAlignment: Text.AlignHCenter
                text: DateTime.minutes
            }
            TileLabel {
                id: meridiem
                anchors.bottom: parent.bottom
                width: parent.width
                height: root.stacked && text ? 17 : 0
                visible: height > 0
                horizontalAlignment: Text.AlignHCenter
                text: root.period
            }
        }

        NeuralPill {
            id: alarm
            visible: root.nextAlarm !== null
            y: root.alarmBeside ? 0 : parent.height - height
            width: Math.min(implicitWidth, parent.width)
            height: visible ? implicitHeight : 0
            x: root.stacked ? (parent.width - width) / 2 : root.alarmBeside ? parent.width - width : 0
            icon: parent.width >= 82 ? "alarm" : ""
            label: root.nextAlarm ? Qt.locale().toString(root.nextAlarm.at, Config.options.time.format) : ""
            tip: root.nextAlarm ? Translation.tr("Next alarm") + " · " + Qt.locale().toString(root.nextAlarm.at, "ddd, d MMM ") + label : ""
            accented: true
        }
    }
}
