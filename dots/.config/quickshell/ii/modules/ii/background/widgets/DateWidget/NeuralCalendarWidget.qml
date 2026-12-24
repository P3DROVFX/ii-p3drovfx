pragma ComponentBehavior: Bound

import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.background.widgets
import qs.modules.ii.background.widgets.clock

/*
 * Neural Calendar (2x1). The weekday is the title with the month as its tag,
 * the next event reads under it, and the week is a row of lit capsules with
 * today as the bright one. A click opens the timetable.
 */
NeuralCardWidget {
    id: root

    configEntryName: "calendar_neural"
    designWidth: 492

    readonly property bool showEvents: root.options?.showEvents ?? true

    // -- Geometry (design units) --
    readonly property real padding: 26
    readonly property real stripMargin: 22
    readonly property real capsuleGap: 6
    readonly property real capsuleHeight: 92
    readonly property real todayWidth: 88
    readonly property real capsuleWidth: (root.designWidth - root.stripMargin * 2 - root.capsuleGap * 6 - root.todayWidth) / 6

    CalendarWidgetData {
        id: cal
    }

    onCardTapped: {
        root.neuralCard.sweep();
        GlobalStates.openTimetableAt(cal.today);
    }

    StyledText {
        id: weekday
        x: root.padding
        y: 20
        width: Math.min(implicitWidth, root.designWidth - root.padding * 2 - month.width - 12)
        height: 48
        verticalAlignment: Text.AlignVCenter
        text: cal.capitalized(cal.locale.toString(cal.today, "dddd"))
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: root.colText
        font.family: Appearance.font.family.title
        font.pixelSize: 40
        font.variableAxes: root.titleAxes(880, 118)
    }

    NeuralPill {
        id: month
        anchors.left: weekday.right
        anchors.leftMargin: 12
        anchors.verticalCenter: weekday.verticalCenter
        label: cal.capitalized(cal.locale.toString(cal.today, "MMMM"))
        icon: "calendar_month"
        foreground: root.colTag
        color: Qt.alpha(root.colTag, 0.16)
    }

    Row {
        x: root.padding
        y: 76
        height: 28
        spacing: 8

        MaterialSymbol {
            id: eventIcon
            anchors.verticalCenter: parent.verticalCenter
            text: !root.showEvents ? "date_range" : cal.nextEvent ? "event" : "event_available"
            iconSize: 20
            fill: 1
            color: root.colTag
        }
        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, root.designWidth - root.padding * 2 - eventIcon.width - 16 - (when.visible ? when.width : 0))
            text: !root.showEvents ? Translation.tr("Week %1").arg(cal.weekNumber(cal.today))
                : cal.nextEvent ? cal.nextEvent.content : Translation.tr("No Upcoming Events")
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: root.colText
            font.pixelSize: Appearance.font.pixelSize.normal
        }
        NeuralPill {
            id: when
            anchors.verticalCenter: parent.verticalCenter
            visible: root.showEvents && cal.nextEvent !== null
            label: cal.nextEvent ? cal.eventWhen(cal.nextEvent) : ""
            icon: "schedule"
            foreground: root.colText
            color: Qt.alpha(root.colText, 0.08)
        }
    }

    Row {
        x: root.stripMargin
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root.stripMargin
        spacing: root.capsuleGap

        Repeater {
            model: cal.currentWeek

            delegate: NeuralClockTile {
                id: capsule
                required property var modelData
                required property int index
                readonly property bool today: cal.isToday(capsule.modelData)
                readonly property bool marked: root.showEvents && cal.eventsFor(capsule.modelData).length > 0

                width: capsule.today ? root.todayWidth : root.capsuleWidth
                height: root.capsuleHeight
                radius: capsule.today ? 30 : width / 2
                tone: capsule.today ? NeuralClockTile.Tone.Primary : NeuralClockTile.Tone.Tonal
                // Neighbours light different ends, so the row never looks stamped.
                lights: [
                    Qt.vector4d(0.07, 0.10, 0.86, 0.94),
                    Qt.vector4d(0.10, 0.90, 0.60, 1.00),
                    Qt.vector4d(0.50, 0.02, 0.95, 0.14)
                ][capsule.index % 3]

                StyledText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 12
                    text: capsule.today ? cal.capitalized(cal.locale.dayName(capsule.modelData.getDay(), Locale.ShortFormat).replace(".", ""))
                        : cal.locale.dayName(capsule.modelData.getDay(), Locale.NarrowFormat)
                    textFormat: Text.PlainText
                    color: capsule.colForeground
                    opacity: capsule.today ? 1 : 0.8
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.variableAxes: root.titleAxes(700, 104)
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: capsule.today ? 26 : 34
                    text: capsule.modelData.getDate()
                    textFormat: Text.PlainText
                    color: capsule.colForeground
                    font.family: Appearance.font.family.title
                    font.pixelSize: capsule.today ? 44 : 24
                    font.variableAxes: root.titleAxes(capsule.today ? 900 : 760, capsule.today ? 116 : 104)
                    renderType: Text.QtRendering
                }
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 10
                    visible: capsule.marked
                    width: 6
                    height: 6
                    radius: 3
                    color: capsule.colForeground
                }
            }
        }
    }
}
