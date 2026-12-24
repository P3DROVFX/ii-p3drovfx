pragma ComponentBehavior: Bound

import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.background.widgets
import qs.modules.ii.background.widgets.clock

/*
 * Neural Calendar (1x1). The day of the month fills the quiet center under the
 * weekday and the month, over a bright tile with the next event. A click opens
 * the timetable.
 */
NeuralCardWidget {
    id: root

    configEntryName: "calendar_neural_square"

    readonly property bool showEvents: root.options?.showEvents ?? true

    // -- Geometry (design units) --
    readonly property real padding: 22
    readonly property real tileMargin: 16

    onCardTapped: {
        root.neuralCard.sweep();
        GlobalStates.openTimetableAt(cal.today);
    }

    CalendarWidgetData {
        id: cal
    }

    StyledText {
        id: weekday
        x: root.padding
        y: 18
        width: root.designWidth - x - month.width - 8 - root.tileMargin
        height: 28
        verticalAlignment: Text.AlignVCenter
        text: cal.capitalized(cal.locale.toString(cal.today, "dddd"))
        textFormat: Text.PlainText
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: Appearance.font.pixelSize.small
        elide: Text.ElideRight
        color: root.colText
        font.family: Appearance.font.family.title
        font.pixelSize: Appearance.font.pixelSize.larger
        font.variableAxes: root.titleAxes(820, 112)
    }

    NeuralPill {
        id: month
        anchors.right: parent.right
        anchors.rightMargin: root.tileMargin
        anchors.verticalCenter: weekday.verticalCenter
        label: cal.capitalized(cal.locale.toString(cal.today, "MMM").replace(".", ""))
        foreground: root.colTag
        color: Qt.alpha(root.colTag, 0.16)
    }

    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        y: 38
        height: 128
        verticalAlignment: Text.AlignVCenter
        text: cal.today.getDate()
        textFormat: Text.PlainText
        color: root.colText
        font.family: Appearance.font.family.title
        font.pixelSize: 122
        font.variableAxes: root.titleAxes(920, 118)
        renderType: Text.QtRendering
    }

    NeuralClockTile {
        id: eventTile
        x: root.tileMargin
        width: root.designWidth - x * 2
        height: 58
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root.tileMargin
        radius: 26
        tone: NeuralClockTile.Tone.Primary

        MaterialSymbol {
            id: eventIcon
            x: 16
            anchors.verticalCenter: parent.verticalCenter
            text: !root.showEvents ? "date_range" : cal.nextEvent ? "event" : "event_available"
            iconSize: 24
            fill: 1
            color: eventTile.colForeground
        }
        Column {
            anchors.left: eventIcon.right
            anchors.leftMargin: 10
            anchors.right: parent.right
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter

            StyledText {
                width: parent.width
                text: !root.showEvents ? Translation.tr("Week %1").arg(cal.weekNumber(cal.today))
                    : cal.nextEvent ? cal.nextEvent.content : Translation.tr("No events")
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: eventTile.colForeground
                font.family: Appearance.font.family.title
                font.pixelSize: Appearance.font.pixelSize.normal
                font.variableAxes: root.titleAxes(780, 100)
            }
            StyledText {
                width: parent.width
                visible: root.showEvents && cal.nextEvent !== null
                text: cal.nextEvent ? cal.eventWhen(cal.nextEvent) : ""
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: eventTile.colForeground
                font.pixelSize: Appearance.font.pixelSize.smaller
            }
        }
    }
}
