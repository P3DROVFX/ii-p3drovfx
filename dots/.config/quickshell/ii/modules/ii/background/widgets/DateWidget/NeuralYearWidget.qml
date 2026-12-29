pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.quickToggles.androidStyle.neural
import qs.modules.ii.background.widgets

NeuralDesktopCard {
    id: root

    configEntryName: "neural_date_year"
    neuralCard.lights: Qt.vector4d(0.00, 0.28, 0.76, 1.00)
    readonly property var locale: Qt.locale(Translation.languageCode)
    readonly property int month: cal.today.getMonth()
    readonly property int year: cal.today.getFullYear()
    readonly property int highlightedMonth: track.inside && canAct
        ? Math.min(11, Math.max(0, Math.floor(track.position.x / 17))) : month
    readonly property bool browsing: highlightedMonth !== month

    CalendarWidgetData { id: cal }

    function openMonth(index: int): void {
        if (canAct && Config.options.calendarApp?.enable !== false)
            GlobalStates.openTimetableAt(index === month ? cal.today : new Date(year, index, 1));
    }
    onCardTapped: openMonth(highlightedMonth)

    TileLabel {
        x: 20
        y: 12
        width: 113
        height: 92
        display: true
        text: root.browsing ? "01" : root.locale.toString(cal.today, "dd")
        color: root.colText
    }
    NeuralPill {
        x: 220 - width
        y: 25
        icon: "calendar_month"
        label: String(root.year)
        foreground: root.colTag
        color: Qt.alpha(root.colTag, 0.13)
    }
    TileLabel {
        x: 127
        y: 57
        width: 93
        height: 28
        font.pixelSize: 17
        horizontalAlignment: Text.AlignRight
        fontSizeMode: Text.HorizontalFit
        color: root.colText
        text: cal.capitalized(root.locale.toString(root.browsing ? new Date(root.year, root.highlightedMonth, 1) : cal.today, "dddd"))
    }
    TileLabel {
        x: 20
        y: 95
        width: 200
        height: 44
        display: true
        color: root.colTag
        text: cal.capitalized(root.locale.standaloneMonthName(root.highlightedMonth, Locale.LongFormat))
    }

    // Each extra day above 28 adds a step to the column. Only this month
    // is partially filled. The larger touch target includes the initial.
    Row {
        x: 18
        y: 144
        NeuralHoverHandler { id: track }
        Repeater {
            model: 12
            delegate: AbstractButton {
                id: column
                required property int index
                readonly property int days: new Date(root.year, index + 1, 0).getDate()
                readonly property real fraction: index === root.month ? cal.today.getDate() / days : index < root.month ? 1 : 0
                readonly property bool active: index === root.highlightedMonth || visualFocus
                width: 17
                height: 80
                Accessible.name: root.locale.standaloneMonthName(index, Locale.LongFormat)
                onClicked: root.openMonth(index)

                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 56 - height
                    width: column.active ? 15 : 11
                    height: 30 + (column.days - 28) * 6 + (column.active ? 8 : 0)
                    radius: width / 2
                    color: Qt.alpha(root.colTag, column.active ? 0.34 : 0.14)
                    Behavior on height {
                        enabled: root.animate
                        NumberAnimation { duration: 165; easing.type: Easing.OutCubic }
                    }
                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: Math.min(parent.height, Math.max(column.fraction > 0 ? width : 0, parent.height * column.fraction))
                        radius: width / 2
                        color: column.active ? root.colText : root.colAccent
                    }
                }
                TileLabel {
                    y: 58
                    width: parent.width
                    height: 21
                    horizontalAlignment: Text.AlignHCenter
                    color: column.active ? root.colText : root.colTag
                    weight: column.active ? 860 : 580
                    font.pixelSize: 12
                    text: root.locale.standaloneMonthName(column.index, Locale.NarrowFormat).toUpperCase()
                }
            }
        }
    }
}
