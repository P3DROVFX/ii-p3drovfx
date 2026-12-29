pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.common.quickToggles.androidStyle.neural
import qs.modules.ii.background.widgets

NeuralDesktopCard {
    id: root

    configEntryName: "neural_calendar_month"
    designHeight: 492
    neuralCard.lights: Qt.vector4d(0.68, 1.00, 0.00, 0.19)

    CalendarWidgetData { id: cal }
    readonly property var locale: Qt.locale(Translation.languageCode)
    readonly property date today: new Date(cal.today.getFullYear(), cal.today.getMonth(), cal.today.getDate())
    // An unpinned almanac follows midnight. A day chosen by the user sticks.
    property var selection: null
    readonly property date selectedDate: selection ?? today
    readonly property date monthStart: new Date(selectedDate.getFullYear(), selectedDate.getMonth(), 1)
    readonly property var cells: cal.monthCells(monthStart)
    readonly property var events: live ? cal.eventsFor(selectedDate) : []

    function browse(step: int): void {
        if (!canAct)
            return;
        const month = selectedDate.getMonth() + step;
        const year = selectedDate.getFullYear();
        const lastDay = new Date(year, month + 1, 0).getDate();
        selection = new Date(year, month, Math.min(selectedDate.getDate(), lastDay));
    }
    onCardTapped: if (canAct && Config.options.calendarApp?.enable !== false) GlobalStates.openTimetableAt(selectedDate)

    TileLabel {
        x: 18
        y: 14
        width: 204
        height: 48
        display: true
        color: root.colText
        text: cal.capitalized(root.locale.toString(root.selectedDate, "MMMM"))
    }
    TileLabel {
        x: 20
        y: 64
        width: 80
        height: 32
        display: true
        color: root.colTag
        text: root.selectedDate.getFullYear()
    }
    Row {
        x: 108
        y: 62
        spacing: 4
        TileAction {
            objectName: "previousMonth"
            materialIcon: "chevron_left"
            label: Translation.tr("Previous month")
            width: 36
            onClicked: root.browse(-1)
        }
        TileAction {
            objectName: "today"
            materialIcon: "today"
            label: Translation.tr("Today")
            tone: NeuralButton.Tone.Primary
            width: 36
            onClicked: if (root.canAct) root.selection = null
        }
        TileAction {
            objectName: "nextMonth"
            materialIcon: "chevron_right"
            label: Translation.tr("Next month")
            width: 36
            onClicked: root.browse(1)
        }
    }

    Row {
        x: 15
        y: 112
        Repeater {
            model: 7
            delegate: TileLabel {
                required property int index
                width: 30
                height: 22
                text: root.locale.dayName((cal.firstDay + index) % 7, Locale.NarrowFormat).toUpperCase()
                weight: 760
                color: root.colTag
                horizontalAlignment: Text.AlignHCenter
            }
        }
    }
    Grid {
        x: 15
        y: 138
        columns: 7
        Repeater {
            model: root.cells
            delegate: AbstractButton {
                id: day
                required property date modelData
                readonly property bool selected: cal.sameDay(modelData, root.selectedDate)
                readonly property bool today: cal.sameDay(modelData, root.today)
                readonly property bool hasEvents: root.live && cal.eventsFor(modelData).length > 0
                width: 30
                height: 192 / (root.cells.length / 7)
                hoverEnabled: true
                Accessible.name: root.locale.toString(modelData, Locale.LongFormat)
                Accessible.selected: selected
                onClicked: if (root.canAct) root.selection = today ? null : modelData

                Rectangle {
                    anchors.centerIn: parent
                    width: 29
                    height: 31
                    radius: day.selected ? 11 : 15
                    color: day.selected ? root.colAccent
                        : day.hovered || day.visualFocus ? Qt.alpha(root.colTag, 0.21) : "transparent"
                    border.width: day.today && !day.selected ? 1 : 0
                    border.color: root.colTag
                    Behavior on color {
                        enabled: root.animate
                        ColorAnimation { duration: 120 }
                    }
                }
                TileLabel {
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: day.hasEvents ? -2 : 0
                    text: day.modelData.getDate()
                    font.pixelSize: 14
                    weight: day.selected ? 850 : 600
                    color: day.selected ? root.colOnAccent : root.colText
                    opacity: day.modelData.getMonth() === root.monthStart.getMonth() ? 1 : 0.4
                }
                Rectangle {
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: 10
                    width: 4
                    height: width
                    radius: 2
                    color: day.selected ? root.colOnAccent : root.colTag
                    visible: day.hasEvents
                }
            }
        }
    }

    NeuralInset {
        x: 13
        y: 345
        width: 214
        height: 134
        radius: 25
        fill: ColorUtils.mix(Qt.alpha(WidgetColorScheme.cardBgColor, 1), root.colTag, 0.88)
        light: root.colAccent
        ink: root.colText

        TileLabel {
            x: 13
            y: 9
            width: 158
            height: 30
            display: true
            color: root.colTag
            text: cal.capitalized(root.locale.toString(root.selectedDate, "ddd, d MMM"))
        }
        MaterialSymbol {
            x: 179
            y: 13
            iconSize: 22
            text: "north_east"
            color: root.colTag
        }
        TileLabel {
            visible: root.events.length === 0
            x: 13
            y: 54
            width: 188
            height: 36
            color: root.colText
            text: Translation.tr("No events for this day")
            fontSizeMode: Text.HorizontalFit
        }
        Repeater {
            model: root.events.slice(0, 3)
            delegate: Item {
                required property var modelData
                required property int index
                x: 13
                y: 43 + index * 27
                width: 188
                height: 27
                TileLabel {
                    width: 54
                    height: 27
                    fontSizeMode: Text.HorizontalFit
                    color: root.colTag
                    text: cal.eventTime(parent.modelData)
                }
                TileLabel {
                    x: 60
                    width: 128
                    height: 27
                    color: root.colText
                    text: parent.modelData.content || parent.modelData.summary || Translation.tr("Event")
                }
            }
        }
    }
}
