import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.services
import QtQuick
import QtQuick.Layouts
import "."
import "TimetableHelpers.js" as H

Row {
    id: headerRow
    
    property real headerHeight
    property int dayHeaderHeight
    property real itemSpacing
    property int timeColumnWidth
    property real dayColumnWidth
    property var days
    property int currentDayIndex
    property date keyboardDate
    property bool keyboardNavigationActive: false
    property int allDayChipHeight
    property int allDayChipSpacing
    property int visibleAllDayRows
    property int allDayExpanderHeight
    property bool expanded: false
    property bool hasExpandableLane: false
    property bool showShortcutHints: false
    readonly property int edgeInset: 8
    readonly property int rowTopInset: 4
    readonly property real edgeRadius: Math.max(0, Appearance.rounding.large - edgeInset)
    readonly property int shelfY: dayHeaderHeight + 6
    readonly property date referenceDate: days?.length > 0 ? days[0].sportsDate : DateTime.clock.date

    signal dayActivated(var date)
    signal eventActivated(var event)
    signal sportsDayActivated(var date)
    signal allDayExpansionRequested(bool expanded)

    height: headerHeight
    spacing: itemSpacing

    Item {
        width: timeColumnWidth
        height: headerHeight

        Rectangle {
            visible: headerRow.visibleAllDayRows > 0
            y: headerRow.shelfY
            width: headerRow.width
            height: Math.max(0, headerRow.height - y)
            radius: Appearance.rounding.small
            color: H.withOpacity(Appearance.colors.colOnSurface, Appearance.m3colors.darkmode ? 0.045 : 0.035)

            StyledText {
                x: 6
                y: 6
                width: headerRow.timeColumnWidth - 12
                horizontalAlignment: Text.AlignHCenter
                text: Translation.tr("All day")
                color: Appearance.colors.colOnSurfaceVariant
                font.pixelSize: Appearance.font.pixelSize.smallest
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
        }

        Rectangle {
            objectName: "calendarWeekNumber"
            x: headerRow.edgeInset
            y: headerRow.rowTopInset
            width: parent.width - x - 6
            height: headerRow.dayHeaderHeight - y
            radius: headerRow.edgeRadius
            color: Appearance.colors.colLayer2

            Column {
                anchors.centerIn: parent
                spacing: 1

                StyledText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: H.timezoneLabel(headerRow.referenceDate)
                    font.family: Appearance.font.family.numbers
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    font.weight: Font.Medium
                    color: Appearance.colors.colOnSurfaceVariant
                }

                StyledText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "W" + String(H.isoWeekNumber(headerRow.referenceDate))
                    font.family: Appearance.font.family.numbers
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnSurface
                }
            }
        }
    }

    Repeater {
        model: headerRow.days?.length ?? 0
        delegate: Item {
            id: dayDelegate
            required property int index
            readonly property var dayData: headerRow.days[index]
            width: dayColumnWidth
            height: headerHeight

            readonly property var allDayEvents: (dayData.events ?? []).filter(event => CalendarService.isAllDayEvent(event))
            readonly property int sportsCount: Number(dayData.sportsCount ?? 0)
            readonly property date sportsDate: dayData.sportsDate ?? new Date()
            readonly property var forecast: {
                const key = H.dayKeyOf(dayDelegate.sportsDate);
                return (Weather.forecastData ?? []).find(day => String(day?.date ?? "") === key) ?? null;
            }
            readonly property int headerChipCount: dayDelegate.allDayEvents.length + (dayDelegate.sportsCount > 0 ? 1 : 0)
            readonly property int hiddenChipCount: Math.max(0, dayDelegate.headerChipCount - 2)

            RippleButton {
                id: dayTitleButton
                readonly property bool isToday: H.sameDate(dayDelegate.sportsDate, DateTime.clock.date)

                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.topMargin: headerRow.rowTopInset
                anchors.leftMargin: 2
                anchors.rightMargin: dayDelegate.index === headerRow.days.length - 1 ? headerRow.edgeInset : 2
                height: headerRow.dayHeaderHeight - headerRow.rowTopInset
                buttonRadius: dayTitleButton.isToday ? Appearance.rounding.large : Appearance.rounding.verysmall
                topLeftRadius: dayDelegate.index === 0 ? Appearance.rounding.normal : buttonEffectiveRadius
                bottomLeftRadius: topLeftRadius
                topRightRadius: dayDelegate.index === headerRow.days.length - 1 ? headerRow.edgeRadius : buttonEffectiveRadius
                bottomRightRadius: topRightRadius
                readonly property bool keyboardSelected: headerRow.keyboardNavigationActive && H.sameDate(headerRow.keyboardDate, dayDelegate.sportsDate)
                toggled: keyboardSelected && !isToday
                colBackground: isToday ? H.withOpacity(Appearance.colors.colPrimary, 0.13) : Appearance.colors.colLayer2
                colBackgroundHover: isToday ? H.withOpacity(Appearance.colors.colPrimary, 0.19) : Appearance.colors.colLayer2Hover
                colBackgroundActive: Appearance.colors.colLayer2Active
                Accessible.name: Qt.formatDate(dayDelegate.sportsDate, "dddd, d MMMM")
                colBackgroundToggled: Appearance.colors.colSecondaryContainer
                colBackgroundToggledHover: Appearance.colors.colSecondaryContainerHover
                onClicked: headerRow.dayActivated(dayDelegate.sportsDate)

                contentItem: Item {
                    Row {
                        anchors.centerIn: parent
                        spacing: 4

                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Qt.formatDate(dayDelegate.sportsDate, "ddd")
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.Bold
                            color: Appearance.colors.colOnSurfaceVariant
                            elide: Text.ElideRight
                        }

                        Item {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 28
                            height: width

                            MaterialShape {
                                anchors.fill: parent
                                visible: dayTitleButton.isToday && Appearance.rounding.scale > 0
                                shape: dayTitleButton.hovered ? MaterialShape.Shape.Cookie12Sided : MaterialShape.Shape.Cookie9Sided
                                color: Appearance.colors.colPrimary
                            }

                            Rectangle {
                                anchors.fill: parent
                                visible: dayTitleButton.isToday && Appearance.rounding.scale === 0
                                color: Appearance.colors.colPrimary
                            }

                            TaskShortcutContent {
                                id: dayNumber
                                anchors.centerIn: parent
                                symbol: ""
                                labelText: String(dayDelegate.sportsDate.getDate())
                                shortcut: "Ctrl\n↵"
                                showHint: dayTitleButton.keyboardSelected && headerRow.showShortcutHints
                                circle: false
                                iconSize: Appearance.font.pixelSize.large + 8
                                labelPixelSize: Appearance.font.pixelSize.large
                                color: dayTitleButton.isToday ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSurface
                                badgeColor: Appearance.colors.colPrimary
                                badgeTextColor: Appearance.colors.colOnPrimary
                            }
                        }
                    }

                    Row {
                        id: forecastRow
                        visible: dayDelegate.forecast !== null && dayDelegate.width >= 150
                        anchors.right: parent.right
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 3

                        Image {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Appearance.font.pixelSize.large
                            height: width
                            source: WeatherIcons.getWeatherIcon(dayDelegate.forecast?.code ?? 113, false)
                            sourceSize: Qt.size(width, height)
                            fillMode: Image.PreserveAspectFit
                        }

                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: -2

                            StyledText {
                                text: String(Weather.useUSCS ? dayDelegate.forecast?.maxF ?? "" : dayDelegate.forecast?.maxC ?? "") + "°"
                                font.family: Appearance.font.family.numbers
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: Font.Bold
                                color: Appearance.colors.colOnSurface
                            }

                            StyledText {
                                text: String(Weather.useUSCS ? dayDelegate.forecast?.minF ?? "" : dayDelegate.forecast?.minC ?? "") + "°"
                                font.family: Appearance.font.family.numbers
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: Font.Medium
                                color: Appearance.colors.colOnSurfaceVariant
                            }
                        }

                        HoverHandler {
                            id: forecastHover
                        }

                        StyledToolTip {
                            extraVisibleCondition: forecastHover.hovered
                            text: Translation.tr("Forecast · %1° / %2°")
                                .arg(String(Weather.useUSCS ? dayDelegate.forecast?.minF ?? "" : dayDelegate.forecast?.minC ?? ""))
                                .arg(String(Weather.useUSCS ? dayDelegate.forecast?.maxF ?? "" : dayDelegate.forecast?.maxC ?? ""))
                        }
                    }
                }

                StyledToolTip {
                    requireOverlay: false
                    extraVisibleCondition: dayTitleButton.hovered
                    text: Qt.formatDate(dayDelegate.sportsDate, "dddd, d MMMM")
                }
            }

            StyledFlickable {
                id: allDayArea
                anchors.top: dayTitleButton.bottom
                anchors.topMargin: 10
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.max(0, parent.width - 12)
                height: headerRow.visibleAllDayRows > 0
                    ? headerRow.visibleAllDayRows * (allDayChipHeight + allDayChipSpacing) - allDayChipSpacing
                    : 0
                visible: height > 0
                contentWidth: width
                contentHeight: allDayChipColumn.implicitHeight
                clip: true
                interactive: headerRow.expanded && contentHeight > height

                Connections {
                    target: headerRow
                    function onExpandedChanged() {
                        if (!headerRow.expanded)
                            allDayArea.contentY = 0;
                    }
                }

                Column {
                    id: allDayChipColumn
                    width: allDayArea.width
                    spacing: allDayChipSpacing

                    RippleButtonWithIcon {
                        id: sportsDayChip
                        visible: dayDelegate.sportsCount > 0
                        width: parent.width
                        height: visible ? allDayChipHeight : 0
                        buttonRadius: Appearance.rounding.verysmall
                        centerContent: true
                        materialIcon: "sports_score"
                        mainText: Translation.tr("Sports") + " · " + String(dayDelegate.sportsCount)
                        iconPixelSize: Appearance.font.pixelSize.smallie
                        textPixelSize: Appearance.font.pixelSize.smallest
                        colText: Appearance.colors.colOnTertiaryContainer
                        colBackground: Appearance.colors.colTertiaryContainer
                        colBackgroundHover: Appearance.colors.colTertiaryContainerHover
                        colBackgroundActive: Appearance.colors.colTertiaryActive
                        onClicked: headerRow.sportsDayActivated(dayDelegate.sportsDate)

                        StyledToolTip {
                            extraVisibleCondition: sportsDayChip.hovered
                            text: Translation.tr("Sports") + " · " + Qt.formatDate(dayDelegate.sportsDate, "dddd, d MMMM")
                        }
                    }

                    Repeater {
                        model: dayDelegate.allDayEvents
                        delegate: RippleButton {
                            required property var modelData
                            // Holidays and people's dates: a symbol, on the tertiary container.
                            readonly property string mark: modelData.birthdayEvent || modelData.holidayEvent ? (modelData.icon ?? "") : ""
                            readonly property color ink: mark ? Appearance.colors.colOnTertiaryContainer : ColorUtils.getContrastingTextColor(fill)
                            readonly property color fill: mark ? Appearance.colors.colTertiaryContainer : ColorUtils.mix(H.chipColor(modelData, Appearance.colors,
                                GoogleCalendarService.colorForEvent(modelData)), Appearance.m3colors.m3surfaceContainerHigh, 0.48)
                            width: allDayChipColumn.width
                            height: allDayChipHeight
                            colBackground: fill
                            colBackgroundHover: ColorUtils.mix(fill, ColorUtils.getContrastingTextColor(fill), 0.88)
                            buttonRadius: Appearance.rounding.verysmall
                            onClicked: modelData.holidayEvent ? headerRow.dayActivated(dayDelegate.sportsDate) : headerRow.eventActivated(modelData)

                            contentItem: RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                spacing: 4

                                MaterialSymbol {
                                    visible: text.length > 0
                                    text: mark
                                    iconSize: Appearance.font.pixelSize.small
                                    color: ink
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    text: modelData.content ?? Translation.tr("Event")
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    font.weight: Font.Medium
                                    color: ink
                                    elide: Text.ElideRight
                                }
                            }

                            StyledToolTip {
                                extraVisibleCondition: allDayChipHover.hovered
                                text: (mark ? "" : Translation.tr("All day event:") + "\n") + (modelData.content ?? Translation.tr("Event"))
                            }

                            HoverHandler {
                                id: allDayChipHover
                            }
                        }
                    }
                }
            }

            RippleButton {
                id: allDayExpander
                visible: headerRow.hasExpandableLane && dayDelegate.headerChipCount > 2
                anchors.top: allDayArea.bottom
                anchors.topMargin: allDayChipSpacing
                anchors.horizontalCenter: parent.horizontalCenter
                width: parent.width - 4
                implicitHeight: headerRow.allDayExpanderHeight
                buttonRadius: Appearance.rounding.full
                colBackground: "transparent"
                colBackgroundHover: Appearance.colors.colLayer2Hover
                onClicked: headerRow.allDayExpansionRequested(!headerRow.expanded)

                contentItem: TaskShortcutContent {
                    anchors.centerIn: parent
                    symbol: headerRow.expanded ? "expand_less" : "expand_more"
                    labelText: headerRow.expanded
                        ? Translation.tr("Show less")
                        : Translation.tr("%1 more").arg(String(dayDelegate.hiddenChipCount))
                    shortcut: "Ctrl\nA"
                    showHint: headerRow.showShortcutHints
                    iconSize: Appearance.font.pixelSize.small
                    labelPixelSize: Appearance.font.pixelSize.smallest
                    color: Appearance.colors.colPrimary
                }

                StyledToolTip {
                    extraVisibleCondition: allDayExpander.hovered
                    text: (headerRow.expanded ? Translation.tr("Show less") : Translation.tr("Expand all day events")) + " (Ctrl+A)"
                }
            }
        }
    }
}
