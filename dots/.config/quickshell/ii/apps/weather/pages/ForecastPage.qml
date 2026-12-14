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
 * Forecast page: 40-step 3-hour chart with 4 metrics (Temperature, Rain chance, Wind, Humidity)
 * and a row of up to 6 selectable day cards below.
 */
WeatherPage {
    id: root

    property int selectedDay: 0

    readonly property var bundle: WeatherAppService.selected
    readonly property var settings: WeatherAppService.settings
    readonly property int tz: Number(root.bundle?.tz ?? 0)
    readonly property string tempUnit: root.settings?.units?.temp ?? "C"
    readonly property string windUnit: root.settings?.units?.wind ?? "kmh"
    readonly property string metric: root.settings?.forecastMetric ?? "temp"
    readonly property var steps: root.bundle?.steps ?? []
    readonly property var days: (root.bundle?.days ?? []).slice(0, 6)

    readonly property string metricTitle: root.metric === "rain" ? Translation.tr("Rain chance")
        : root.metric === "wind" ? Translation.tr("Wind")
        : root.metric === "humidity" ? Translation.tr("Humidity")
        : Translation.tr("Temperature")

    // Compute points, min/max, and day bands for LineChart
    readonly property var chartModel: {
        const steps = root.steps || [];
        const days = root.days || [];
        const keyToIdx = {};
        for (let d = 0; d < days.length; d++) keyToIdx[days[d].key] = d;

        const pts = [];
        let lo = 99999;
        let hi = -99999;
        const bandsMap = {};

        for (let i = 0; i < steps.length; i++) {
            const s = steps[i];
            const dk = WL.localDateKey(s.dt, root.tz);
            const di = keyToIdx[dk] !== undefined ? keyToIdx[dk] : 0;
            let val = 0;
            if (root.metric === "rain") val = Number(s.pop || 0);
            else if (root.metric === "wind") val = WL.convertWind(s.windMs, root.windUnit);
            else if (root.metric === "humidity") val = Number(s.hum || 0);
            else val = WL.convertTemp(s.temp, root.tempUnit);

            if (val < lo) lo = val;
            if (val > hi) hi = val;
            pts.push({ value: val, dayIndex: di });

            if (!bandsMap[di]) {
                bandsMap[di] = {
                    dayIndex: di,
                    label: di === 0 ? Translation.tr("Today") : Translation.tr(WL.weekdayShort(s.dt, root.tz)),
                    startIdx: i,
                    endIdx: i,
                    peakIdx: i,
                    peakVal: val
                };
            } else {
                bandsMap[di].endIdx = i;
                if (val > bandsMap[di].peakVal) {
                    bandsMap[di].peakVal = val;
                    bandsMap[di].peakIdx = i;
                }
            }
        }

        const bands = [];
        const keys = Object.keys(bandsMap).map(Number).sort((a, b) => a - b);
        for (let k = 0; k < keys.length; k++) {
            const b = bandsMap[keys[k]];
            let pText = "";
            if (root.metric === "rain") pText = Math.round(b.peakVal) + "%";
            else if (root.metric === "wind") pText = (root.windUnit === "ms" ? b.peakVal.toFixed(1) : Math.round(b.peakVal)) + " " + WL.windUnitLabel(root.windUnit);
            else if (root.metric === "humidity") pText = Math.round(b.peakVal) + "%";
            else pText = Math.round(b.peakVal) + "°";
            bands.push({
                dayIndex: b.dayIndex,
                label: b.label,
                startIdx: b.startIdx,
                endIdx: b.endIdx,
                peakIdx: b.peakIdx,
                peakText: pText
            });
        }

        if (pts.length === 0) { lo = 0; hi = 100; }
        let chartMin = lo;
        let chartMax = hi;
        if (root.metric === "rain" || root.metric === "humidity") {
            chartMin = 0;
            chartMax = 100;
        } else if (root.metric === "wind") {
            chartMin = 0;
            chartMax = Math.max(10, Math.ceil(hi * 1.15));
        } else {
            chartMin = Math.floor(lo - 2);
            chartMax = Math.ceil(hi + 2);
        }

        let loStr = "—";
        let hiStr = "—";
        if (pts.length > 0) {
            if (root.metric === "rain" || root.metric === "humidity") {
                loStr = Math.round(lo) + "%";
                hiStr = Math.round(hi) + "%";
            } else if (root.metric === "wind") {
                loStr = (root.windUnit === "ms" ? lo.toFixed(1) : Math.round(lo)) + " " + WL.windUnitLabel(root.windUnit);
                hiStr = (root.windUnit === "ms" ? hi.toFixed(1) : Math.round(hi)) + " " + WL.windUnitLabel(root.windUnit);
            } else {
                loStr = Math.round(lo) + "°";
                hiStr = Math.round(hi) + "°";
            }
        }

        return { points: pts, bands: bands, min: chartMin, max: chartMax, loStr: loStr, hiStr: hiStr };
    }

    StyledFlickable {
        id: flick
        anchors.fill: parent
        clip: true
        contentWidth: width
        contentHeight: mainCol.implicitHeight

        ColumnLayout {
            id: mainCol
            width: flick.width
            spacing: WeatherStyle.tileGap

            // Chart card (l1, radius 32, padding 20)
            WeatherTile {
                Layout.fillWidth: true
                implicitHeight: chartCol.implicitHeight + 40
                surface: "l1"
                tilePadding: 20

                ColumnLayout {
                    id: chartCol
                    anchors.fill: parent
                    spacing: 14

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            StyledText {
                                text: root.metricTitle
                                font.family: WeatherStyle.fontMain
                                font.pixelSize: WeatherStyle.textSectionTitle
                                font.weight: Font.DemiBold
                                color: WeatherStyle.colOnSurface
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: Translation.tr("%1 steps of 3 hours · low %2 · high %3")
                                    .arg(root.steps.length)
                                    .arg(root.chartModel.loStr)
                                    .arg(root.chartModel.hiStr)
                                font.family: WeatherStyle.fontMain
                                font.pixelSize: WeatherStyle.textCaption
                                color: WeatherStyle.colSubtext
                                elide: Text.ElideRight
                            }
                        }

                        WeatherSegmented {
                            currentId: root.metric
                            iconOnly: root.layoutWidth < 760
                            colUnselected: WeatherStyle.colLayer2
                            colUnselectedHover: WeatherStyle.colLayer2Hover
                            colOnUnselected: WeatherStyle.colOnSurface
                            items: [
                                { id: "temp",     label: Translation.tr("Temperature"), icon: "thermostat" },
                                { id: "rain",     label: Translation.tr("Rain chance"), icon: "water_drop" },
                                { id: "wind",     label: Translation.tr("Wind"),        icon: "air" },
                                { id: "humidity", label: Translation.tr("Humidity"),    icon: "humidity_percentage" }
                            ]
                            onSelected: id => WeatherAppService.setForecastMetric(id)
                        }
                    }

                    LineChart {
                        Layout.fillWidth: true
                        implicitHeight: 272
                        points: root.chartModel.points
                        dayBands: root.chartModel.bands
                        selectedDay: root.selectedDay
                        barMode: root.metric === "rain"
                        minValue: root.chartModel.min
                        maxValue: root.chartModel.max
                        onDayClicked: idx => root.selectedDay = idx
                    }
                }
            }

            // Up to 6 day cards (300 px height)
            GridLayout {
                Layout.fillWidth: true
                columns: root.layoutWidth >= 1020 ? Math.max(1, root.days.length)
                    : (root.layoutWidth >= 600 ? 3 : 2)
                columnSpacing: WeatherStyle.tileGap
                rowSpacing: WeatherStyle.tileGap
                uniformCellWidths: true

                Repeater {
                    model: root.days

                    delegate: WeatherTile {
                        id: dayCard
                        required property var modelData
                        required property int index

                        readonly property bool isSel: index === root.selectedDay
                        readonly property color fg: isSel ? WeatherStyle.colOnPrimaryContainer : WeatherStyle.colOnSurface
                        readonly property color subFg: isSel
                            ? WeatherStyle.tint(WeatherStyle.colOnPrimaryContainer, 0.8)
                            : WeatherStyle.colSubtext
                        readonly property color statBg: isSel
                            ? WeatherStyle.tint(WeatherStyle.colOnPrimaryContainer, 0.14)
                            : WeatherStyle.colLayer2

                        Layout.fillWidth: true
                        implicitHeight: 300
                        surface: isSel ? "pc" : "l1"
                        clickable: true
                        tilePadding: 16
                        onClicked: root.selectedDay = dayCard.index

                        ColumnLayout {
                            anchors.fill: parent
                            spacing: 8

                            // Day name + date
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 0

                                    StyledText {
                                        text: dayCard.index === 0
                                            ? Translation.tr("Today")
                                            : Translation.tr(WL.weekdayShort(dayCard.modelData.dt, root.tz))
                                        font.family: WeatherStyle.fontMain
                                        font.pixelSize: WeatherStyle.textCardTitle
                                        font.weight: Font.Bold
                                        color: dayCard.fg
                                    }

                                    StyledText {
                                        text: Translation.tr(WL.weekdayShort(dayCard.modelData.dt, root.tz)) + " " + WL.fmtShortDate(dayCard.modelData.dt, root.tz)
                                        font.family: WeatherStyle.fontMain
                                        font.pixelSize: 12
                                        color: dayCard.subFg
                                    }
                                }

                                WeatherShapeIcon {
                                    shape: dayCard.isSel ? MaterialShape.Shape.Cookie12Sided : MaterialShape.Shape.Cookie9Sided
                                    boxSize: 52
                                    iconSize: 26
                                    symbol: dayCard.modelData.icon ?? "clear_day"
                                    iconFill: 1
                                    colShape: dayCard.isSel ? WeatherStyle.colPrimary : WeatherStyle.colSecondaryContainer
                                    colIcon: dayCard.isSel ? WeatherStyle.colOnPrimary : WeatherStyle.colOnSecondaryContainer
                                }
                            }

                            // Max 34 bold + Min 18 + desc
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6

                                StyledText {
                                    text: WL.fmtTemp(dayCard.modelData.hi, root.tempUnit, false)
                                    font.family: WeatherStyle.fontNumbers
                                    font.variableAxes: WeatherStyle.axesDigitsBold
                                    font.pixelSize: 34
                                    font.weight: Font.Bold
                                    color: dayCard.fg
                                }

                                StyledText {
                                    Layout.alignment: Qt.AlignBaseline
                                    text: WL.fmtTemp(dayCard.modelData.lo, root.tempUnit, false)
                                    font.family: WeatherStyle.fontNumbers
                                    font.pixelSize: 18
                                    font.weight: Font.Medium
                                    color: dayCard.subFg
                                }
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: dayCard.modelData.desc ?? ""
                                font.family: WeatherStyle.fontMain
                                font.pixelSize: 13
                                color: dayCard.subFg
                                elide: Text.ElideRight
                            }

                            Item { Layout.fillHeight: true }

                            // 2x2 metric grid: Rain %, Volume mm, Wind, Humidity
                            GridLayout {
                                Layout.fillWidth: true
                                columns: 2
                                columnSpacing: 4
                                rowSpacing: 4
                                uniformCellWidths: true

                                Repeater {
                                    model: [
                                        { k: Translation.tr("Rain"),   v: dayCard.modelData.pop + "%" },
                                        { k: Translation.tr("Volume"), v: Number(dayCard.modelData.rain || 0).toFixed(1) + " mm" },
                                        { k: Translation.tr("Wind"),   v: WL.fmtWind(dayCard.modelData.windMax, root.windUnit, true) },
                                        { k: Translation.tr("Hum."),   v: dayCard.modelData.hum + "%" }
                                    ]

                                    delegate: Rectangle {
                                        required property var modelData
                                        required property int index
                                        Layout.fillWidth: true
                                        implicitHeight: 46
                                        topLeftRadius: index === 0 ? WeatherStyle.radiusSmall : 5
                                        topRightRadius: index === 1 ? WeatherStyle.radiusSmall : 5
                                        bottomLeftRadius: index === 2 ? WeatherStyle.radiusSmall : 5
                                        bottomRightRadius: index === 3 ? WeatherStyle.radiusSmall : 5
                                        color: dayCard.statBg

                                        ColumnLayout {
                                            anchors.verticalCenter: parent.verticalCenter
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.leftMargin: 8
                                            anchors.rightMargin: 6
                                            spacing: 0

                                            StyledText {
                                                text: modelData.k
                                                font.family: WeatherStyle.fontMain
                                                font.pixelSize: 10
                                                font.weight: Font.Bold
                                                color: dayCard.subFg
                                            }

                                            StyledText {
                                                Layout.fillWidth: true
                                                text: modelData.v
                                                font.family: WeatherStyle.fontNumbers
                                                font.pixelSize: 13
                                                font.weight: Font.Bold
                                                color: dayCard.fg
                                                elide: Text.ElideRight
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
