import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common.widgets
import qs.weather.components
import qs.weather.components.charts
import "../logic/WeatherLogic.js" as WL

/**
 * Rain tile: left column (118 px) shows last-hour mm (or snow) + peak pop time,
 * right side shows BarStrip with 8 pop bars (peak highlighted in colPrimary).
 */
WeatherTile {
    id: root

    property var bundle: null
    property var settings: ({})

    readonly property var cur: root.bundle?.current ?? null
    readonly property int tz: Number(root.bundle?.tz ?? 0)
    readonly property var steps: (root.bundle?.steps ?? []).slice(0, 8)
    readonly property bool isSnow: Number(root.cur?.snow1h ?? 0) > 0 && Number(root.cur?.rain1h ?? 0) === 0
    readonly property real lastHourMm: root.isSnow ? Number(root.cur?.snow1h ?? 0) : Number(root.cur?.rain1h ?? 0)

    readonly property var peakInfo: {
        let bestIdx = -1;
        let bestPop = 0;
        for (let i = 0; i < root.steps.length; i++) {
            const p = Number(root.steps[i].pop || 0);
            if (p > bestPop) {
                bestPop = p;
                bestIdx = i;
            }
        }
        return { idx: bestIdx, pop: bestPop, dt: bestIdx >= 0 ? root.steps[bestIdx].dt : 0 };
    }

    readonly property var barItems: {
        const out = [];
        for (let i = 0; i < root.steps.length; i++) {
            const s = root.steps[i];
            out.push({
                value: Number(s.pop || 0),
                label: i === 0 ? Translation.tr("Now") : WL.fmtHour(s.dt, root.tz).slice(0, 2),
                highlight: i === root.peakInfo.idx && root.peakInfo.pop > 0
            });
        }
        return out;
    }

    surface: "l1"
    tilePadding: 16

    RowLayout {
        anchors.fill: parent
        spacing: 14

        // Left stats (118 px)
        ColumnLayout {
            Layout.preferredWidth: 118
            Layout.fillHeight: true
            spacing: 2

            WeatherCaption {
                text: root.isSnow ? Translation.tr("Snow") : Translation.tr("Rain")
            }

            Item { Layout.fillHeight: true }

            RowLayout {
                spacing: 3

                StyledText {
                    text: root.cur ? root.lastHourMm.toFixed(1) : "—"
                    font.family: WeatherStyle.fontNumbers
                    font.variableAxes: WeatherStyle.axesDigitsBold
                    font.pixelSize: 28
                    font.weight: Font.Bold
                    color: WeatherStyle.colOnSurface
                }

                StyledText {
                    visible: root.cur !== null
                    Layout.alignment: Qt.AlignBaseline
                    text: "mm"
                    font.family: WeatherStyle.fontMain
                    font.pixelSize: 14
                    font.weight: Font.Bold
                    color: WeatherStyle.colOnSurface
                }
            }

            StyledText {
                Layout.fillWidth: true
                text: Translation.tr("Last hour")
                font.family: WeatherStyle.fontMain
                font.pixelSize: 12
                color: WeatherStyle.colSubtext
                elide: Text.ElideRight
            }

            StyledText {
                Layout.fillWidth: true
                text: root.peakInfo.pop > 0
                    ? Translation.tr("%1% at %2").arg(Math.round(root.peakInfo.pop)).arg(WL.fmtHour(root.peakInfo.dt, root.tz))
                    : Translation.tr("Dry all day")
                font.family: WeatherStyle.fontMain
                font.pixelSize: 12
                font.weight: Font.DemiBold
                color: root.peakInfo.pop > 0 ? WeatherStyle.colPrimary : WeatherStyle.colSubtext
                elide: Text.ElideRight
            }
        }

        // Right 8-bar strip
        BarStrip {
            Layout.fillWidth: true
            Layout.fillHeight: true
            items: root.barItems
            maxValue: 100
            barSpacing: 6
            barRadius: 6
        }
    }
}
