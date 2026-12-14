pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.clock.components
import qs.services
import qs.modules.common.widgets
import qs.weather.components
import qs.weather.components.charts
import "../logic/WeatherLogic.js" as WL

/**
 * 5 days tile: 5 connected rows (colLayer2, 3 px gap, 23/6 radii) in wide/compact mode,
 * or 5 side-by-side columns in medium mode (per Layout grid spec).
 * Header button opens Forecast page.
 */
WeatherTile {
    id: root

    property var bundle: null
    property var settings: ({})
    property bool horizontal: false

    signal forecastRequested()

    readonly property int tz: Number(root.bundle?.tz ?? 0)
    readonly property string tempUnit: root.settings?.units?.temp ?? "C"
    readonly property var days: (root.bundle?.days ?? []).slice(0, 5)

    readonly property real globalMin: {
        let m = 999;
        for (let i = 0; i < root.days.length; i++) {
            if (root.days[i].lo < m) m = root.days[i].lo;
        }
        return m === 999 ? 0 : m;
    }
    readonly property real globalMax: {
        let m = -999;
        for (let i = 0; i < root.days.length; i++) {
            if (root.days[i].hi > m) m = root.days[i].hi;
        }
        return m === -999 ? 40 : m;
    }

    surface: "l1"
    tilePadding: 16

    ColumnLayout {
        anchors.fill: parent
        spacing: 10

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            StyledText {
                Layout.leftMargin: 4
                text: Translation.tr("Next 5 days")
                font.family: WeatherStyle.fontTitle
                font.variableAxes: ({ "wght": 700, "ROND": 100 })
                font.pixelSize: WeatherStyle.textCardTitle
                font.weight: Font.Bold
                color: WeatherStyle.colOnSurface
            }

            Item { Layout.fillWidth: true }

            ClockIconButton {
                symbol: "arrow_forward"
                size: 36
                iconSize: 20
                colBackground: WeatherStyle.colSecondaryContainer
                colBackgroundHover: WeatherStyle.colSecondaryContainerHover
                colIcon: WeatherStyle.colOnSecondaryContainer
                tooltip: Translation.tr("Forecast")
                onClicked: root.forecastRequested()
            }
        }

        // Vertical rows (wide & compact)
        ColumnLayout {
            visible: !root.horizontal
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 3

            Repeater {
                model: root.horizontal ? [] : root.days

                delegate: Rectangle {
                    id: dayRow
                    required property var modelData
                    required property int index

                    readonly property bool isFirst: index === 0
                    readonly property bool isLast: index === (root.days.length - 1)

                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    topLeftRadius: isFirst ? WeatherStyle.radiusLarge : WeatherStyle.radiusJoin
                    topRightRadius: topLeftRadius
                    bottomLeftRadius: isLast ? WeatherStyle.radiusLarge : WeatherStyle.radiusJoin
                    bottomRightRadius: bottomLeftRadius
                    color: WeatherStyle.colLayer2

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        spacing: 8

                        StyledText {
                            Layout.preferredWidth: 52
                            text: dayRow.index === 0
                                ? Translation.tr("Today")
                                : Translation.tr(WL.weekdayShort(dayRow.modelData.dt, root.tz))
                            font.family: WeatherStyle.fontMain
                            font.pixelSize: 14
                            font.weight: dayRow.index === 0 ? Font.Bold : Font.DemiBold
                            color: WeatherStyle.colOnSurface
                            elide: Text.ElideRight
                        }

                        MaterialSymbol {
                            text: dayRow.modelData.icon ?? "clear_day"
                            iconSize: 24
                            fill: 1
                            color: WeatherStyle.colOnSurface
                        }

                        StyledText {
                            Layout.preferredWidth: 34
                            horizontalAlignment: Text.AlignRight
                            text: dayRow.modelData.pop > 0 ? (dayRow.modelData.pop + "%") : ""
                            font.family: WeatherStyle.fontMain
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                            color: WeatherStyle.colSubtext
                        }

                        StyledText {
                            Layout.preferredWidth: 32
                            horizontalAlignment: Text.AlignRight
                            text: WL.fmtTemp(dayRow.modelData.lo, root.tempUnit, false)
                            font.family: WeatherStyle.fontNumbers
                            font.pixelSize: 14
                            font.weight: Font.Medium
                            color: WeatherStyle.colSubtext
                        }

                        RangeBar {
                            Layout.fillWidth: true
                            min: root.globalMin
                            max: root.globalMax
                            lo: dayRow.modelData.lo
                            hi: dayRow.modelData.hi
                        }

                        StyledText {
                            Layout.preferredWidth: 32
                            horizontalAlignment: Text.AlignRight
                            text: WL.fmtTemp(dayRow.modelData.hi, root.tempUnit, false)
                            font.family: WeatherStyle.fontNumbers
                            font.variableAxes: WeatherStyle.axesDigitsBold
                            font.pixelSize: 14
                            font.weight: Font.Bold
                            color: WeatherStyle.colOnSurface
                        }
                    }
                }
            }
        }

        // Horizontal 5 columns (medium width)
        RowLayout {
            visible: root.horizontal
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 4

            Repeater {
                model: root.horizontal ? root.days : []

                delegate: Rectangle {
                    id: dayCol
                    required property var modelData
                    required property int index

                    readonly property bool isFirst: index === 0
                    readonly property bool isLast: index === (root.days.length - 1)

                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    topLeftRadius: isFirst ? WeatherStyle.radiusLarge : WeatherStyle.radiusJoin
                    bottomLeftRadius: topLeftRadius
                    topRightRadius: isLast ? WeatherStyle.radiusLarge : WeatherStyle.radiusJoin
                    bottomRightRadius: topRightRadius
                    color: WeatherStyle.colLayer2

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 2

                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            text: dayCol.index === 0
                                ? Translation.tr("Today")
                                : Translation.tr(WL.weekdayShort(dayCol.modelData.dt, root.tz))
                            font.family: WeatherStyle.fontMain
                            font.pixelSize: 12
                            font.weight: Font.Bold
                            color: WeatherStyle.colOnSurface
                        }

                        MaterialSymbol {
                            Layout.alignment: Qt.AlignHCenter
                            text: dayCol.modelData.icon ?? "clear_day"
                            iconSize: 20
                            fill: 1
                            color: WeatherStyle.colOnSurface
                        }

                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            text: WL.fmtTemp(dayCol.modelData.hi, root.tempUnit, false) + " / " + WL.fmtTemp(dayCol.modelData.lo, root.tempUnit, false)
                            font.family: WeatherStyle.fontNumbers
                            font.pixelSize: 12
                            font.weight: Font.Bold
                            color: WeatherStyle.colOnSurface
                        }
                    }
                }
            }
        }
    }
}
