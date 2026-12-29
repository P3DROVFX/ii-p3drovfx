pragma ComponentBehavior: Bound

import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

NeuralTile {
    id: root

    card.lights: Qt.vector4d(0.00, 0.68, 0.86, 0.00)
    tooltipText: Translation.tr("Neural Calendar")
    actionName: Config.options.calendarApp?.enable === false ? "" : Translation.tr("Open calendar")
    onActivated: GlobalStates.openTimetableAt(selectedDate)

    // Date fields, not elapsed milliseconds, keep the week intact across DST.
    property int dayOffset: 0
    readonly property var locale: Qt.locale(Translation.languageCode)
    readonly property date now: new Date(Math.floor(DateTime.clock.date.getTime() / 60000) * 60000)
    readonly property date today: new Date(now.getFullYear(), now.getMonth(), now.getDate())
    readonly property date selectedDate: new Date(today.getFullYear(), today.getMonth(), today.getDate() + dayOffset)
    readonly property int firstDay: ((Config.options.time.firstDayOfWeek ?? 6) + 1) % 7
    readonly property int weekday: (selectedDate.getDay() - firstDay + 7) % 7
    readonly property date weekStart: new Date(selectedDate.getFullYear(), selectedDate.getMonth(), selectedDate.getDate() - weekday)
    readonly property var events: {
        if (!live || !agendaVisible)
            return [];
        const list = CalendarService.eventsForDay(selectedDate) ?? [];
        return dayOffset !== 0 ? list : list.filter(e => CalendarService.isAllDayEvent(e) || e.endDate >= now);
    }
    onLiveChanged: if (!live) dayOffset = 0

    readonly property bool strip: roomHeight < 72
    readonly property bool slim: roomWidth < 154
    readonly property bool sideBySide: roomWidth >= (strip ? 296 : 340)
    readonly property bool vertical: slim && roomHeight >= 224
    readonly property bool showWeek: vertical || sideBySide || (!slim && !strip)
    readonly property real gap: Math.max(5, Math.min(14, Math.round(shortSide * 0.053)))
    readonly property real dateWidth: sideBySide ? Math.max(95, Math.min(roomWidth * 0.33, 190)) : roomWidth
    readonly property real headerHeight: !showWeek || sideBySide ? roomHeight
        : vertical ? Math.min(104, roomHeight * 0.28) : Math.min(95, roomHeight * (roomHeight >= 133 ? 0.34 : 0.46))
    readonly property real railHeight: !showWeek ? 0
        : vertical ? Math.min(7 * 40, roomHeight - headerHeight - gap)
        : sideBySide && strip ? roomHeight : Math.min(88, (sideBySide ? roomHeight : roomHeight - headerHeight - gap),
            Math.max(44, roomHeight * (sideBySide ? 0.55 : 0.32)))
    readonly property real agendaY: (sideBySide ? 0 : headerHeight + gap) + railHeight + gap
    readonly property bool agendaVisible: showWeek && roomHeight - agendaY >= (vertical ? 42 : 22) && !strip
    readonly property bool navigation: showWeek && !vertical && !strip && (!sideBySide || roomHeight >= 87)
    readonly property real navSize: Math.min(37, Math.floor(headerHeight * 0.7), dateWidth * (sideBySide ? 0.29 : 0.18))
    readonly property bool goHome: dayOffset !== 0 && (sideBySide ? dateWidth >= navSize * 3 + 12 : dateWidth >= 233)

    Item {
        id: headline
        width: root.dateWidth - (root.navigation && !root.sideBySide ? nav.width + root.gap : 0)
        height: root.headerHeight - (root.navigation && root.sideBySide ? nav.height + root.gap : 0)
        readonly property bool column: height >= width * 0.9 && height >= 75
        readonly property bool twoLines: !column && height >= 39 && width >= 85
        readonly property real dayHeight: column ? height * 0.61 : height

        TileLabel {
            id: number
            width: headline.column ? parent.width : Math.min(parent.width * 0.54, parent.height * 1.41)
            height: headline.dayHeight
            text: root.selectedDate.getDate()
            display: true
            horizontalAlignment: headline.column ? Text.AlignHCenter : Text.AlignLeft
        }

        Item {
            x: headline.column ? 0 : number.width + 3
            y: headline.column ? number.height : 0
            width: Math.max(0, parent.width - x)
            height: Math.max(0, parent.height - y)
            TileLabel {
                id: month
                width: parent.width
                height: parent.height * (headline.column || headline.twoLines ? 0.53 : 1)
                horizontalAlignment: headline.column ? Text.AlignHCenter : Text.AlignLeft
                text: root.locale.toString(root.selectedDate, width >= 92 ? "MMMM" : "MMM").replace(".", "")
                display: true
                weight: 770
                stretch: 106
                color: Appearance.colors.colPrimary
                font.pixelSize: Math.round(Math.max(11, Math.min(32, height * 0.79)))
            }
            TileLabel {
                visible: headline.column || headline.twoLines
                width: parent.width
                height: parent.height - month.height
                y: month.height
                horizontalAlignment: headline.column ? Text.AlignHCenter : Text.AlignLeft
                text: root.locale.toString(root.selectedDate, width > 70 ? "dddd" : "ddd").replace(".", "")
                fontSizeMode: Text.HorizontalFit
                font.pixelSize: Math.round(Math.max(10, Math.min(18, height * 0.64)))
            }
        }
    }

    Row {
        id: nav
        visible: root.navigation
        spacing: 5
        x: root.sideBySide ? (root.dateWidth - width) / 2 : parent.width - width
        y: root.sideBySide ? parent.height - height : (root.headerHeight - height) / 2
        TileAction {
            objectName: "previousWeek"
            width: root.navSize
            height: width
            label: Translation.tr("Previous week")
            materialIcon: "chevron_left"
            onClicked: root.dayOffset -= 7
        }
        TileAction {
            visible: root.goHome
            width: root.navSize
            height: width
            tone: NeuralButton.Tone.Primary
            label: Translation.tr("Today")
            materialIcon: "today"
            onClicked: root.dayOffset = 0
        }
        TileAction {
            objectName: "nextWeek"
            width: root.navSize
            height: width
            label: Translation.tr("Next week")
            materialIcon: "chevron_right"
            onClicked: root.dayOffset += 7
        }
    }

    Loader {
        id: stripLoader
        active: root.showWeek
        x: root.sideBySide ? root.dateWidth + root.gap : 0
        y: root.sideBySide ? 0 : root.headerHeight + root.gap
        width: parent.width - x
        height: root.railHeight
        sourceComponent: NeuralWeek {
            objectName: "week"
            first: root.weekStart
            selected: root.weekday
            today: root.weekday - root.dayOffset
            vertical: root.vertical
            live: root.live
            onStepped: days => root.dayOffset += days
        }
    }

    Item {
        id: agenda
        visible: root.agendaVisible
        x: stripLoader.x
        y: root.agendaY
        width: stripLoader.width
        height: Math.max(0, parent.height - y)
        readonly property bool stacked: width < 180 && height >= 42
        readonly property int count: Math.min(root.events.length, Math.max(1, Math.floor(height / (stacked ? 57 : 31))))
        readonly property real rowHeight: Math.min(stacked ? 68 : 48, height / Math.max(1, count))

        Repeater {
            model: root.agendaVisible ? agenda.count : 0
            delegate: Item {
                id: eventRow
                required property int index
                readonly property var entry: root.events[index]
                width: parent.width
                height: agenda.rowHeight
                y: index * height
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 4
                    height: parent.height * 0.58
                    radius: 2
                    color: eventRow.index % 2 ? Appearance.colors.colTertiary : Appearance.colors.colPrimary
                }
                TileLabel {
                    id: dateTime
                    x: 10
                    width: agenda.stacked ? parent.width - x : Math.min(parent.width * 0.32, 85)
                    height: agenda.stacked ? 21 : parent.height
                    text: !eventRow.entry ? "" : CalendarService.isAllDayEvent(eventRow.entry) ? Translation.tr("All day")
                        : root.locale.toString(eventRow.entry.startDate, Config.options.time.format)
                    fontSizeMode: Text.HorizontalFit
                    color: Appearance.colors.colPrimary
                }
                TileLabel {
                    x: agenda.stacked ? dateTime.x : dateTime.x + dateTime.width + 5
                    y: agenda.stacked ? dateTime.height : 0
                    width: Math.max(0, parent.width - x)
                    height: parent.height - y
                    wrapMode: Text.Wrap
                    maximumLineCount: agenda.stacked && height >= 36 ? 2 : 1
                    text: eventRow.entry?.content || eventRow.entry?.summary || Translation.tr("Event")
                    color: Appearance.colors.colOnSurface
                    font.pixelSize: height >= 32 && width >= 100 ? Appearance.font.pixelSize.small : Appearance.font.pixelSize.smallie
                }
            }
        }
        TileLabel {
            visible: agenda.count === 0
            anchors.centerIn: parent
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: Translation.tr("No events")
        }
    }
}
