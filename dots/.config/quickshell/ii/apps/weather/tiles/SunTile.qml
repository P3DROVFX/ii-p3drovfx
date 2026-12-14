import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common.widgets
import qs.weather.components
import qs.weather.components.charts
import "../logic/WeatherLogic.js" as WL

/**
 * Sun tile: SunArc (170x99) on left + sunrise/sunset labels; on right: UNTIL SUNSET
 * (or UNTIL SUNRISE at night), 28 px bold duration, Daylight duration, Clouds %.
 */
WeatherTile {
    id: root

    property var bundle: null
    property var settings: ({})

    readonly property var cur: root.bundle?.current ?? null
    readonly property int tz: Number(root.bundle?.tz ?? 0)
    readonly property real nowSec: Number(root.cur?.dt ?? Math.floor(Date.now() / 1000))
    readonly property real sunrise: Number(root.cur?.sunrise ?? 0)
    readonly property real sunset: Number(root.cur?.sunset ?? 0)
    readonly property bool isNightNow: WL.isNight(root.nowSec, root.sunrise, root.sunset)
    readonly property real prog: WL.sunProgress(root.nowSec, root.sunrise, root.sunset)
    readonly property var nextEv: WL.untilNextSunEvent(root.nowSec, root.sunrise, root.sunset)
    readonly property int daylightMin: WL.daylight(root.sunrise, root.sunset)

    surface: "l1"
    tilePadding: 16

    RowLayout {
        anchors.fill: parent
        spacing: 14

        // Left: SunArc + sunrise/sunset times tightly aligned to arc width
        ColumnLayout {
            Layout.alignment: Qt.AlignVCenter
            Layout.preferredWidth: sunArcItem.implicitWidth
            spacing: 2

            SunArc {
                id: sunArcItem
                Layout.alignment: Qt.AlignHCenter
                implicitWidth: Math.round(Math.min(180, Math.max(130, root.width * 0.44)))
                implicitHeight: Math.round(implicitWidth * 99 / 170)
                progress: root.prog
                night: root.isNightNow
            }

            RowLayout {
                Layout.preferredWidth: sunArcItem.implicitWidth
                Layout.alignment: Qt.AlignHCenter

                StyledText {
                    text: root.sunrise > 0 ? WL.fmtHour(root.sunrise, root.tz) : "—"
                    font.family: WeatherStyle.fontNumbers
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    color: WeatherStyle.colSubtext
                }

                Item { Layout.fillWidth: true }

                StyledText {
                    text: root.sunset > 0 ? WL.fmtHour(root.sunset, root.tz) : "—"
                    font.family: WeatherStyle.fontNumbers
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    color: WeatherStyle.colSubtext
                }
            }
        }

        // Right: Until sunset/sunrise + Daylight + Clouds
        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            spacing: 4

            WeatherCaption {
                text: root.nextEv.kind === "sunrise"
                    ? Translation.tr("Until sunrise")
                    : Translation.tr("Until sunset")
            }

            StyledText {
                text: root.sunrise > 0 ? WL.fmtDuration(root.nextEv.minutes) : "—"
                font.family: WeatherStyle.fontNumbers
                font.variableAxes: WeatherStyle.axesDigitsBold
                font.pixelSize: WeatherStyle.textTileValue
                font.weight: Font.Bold
                color: WeatherStyle.colOnSurface
            }

            StyledText {
                Layout.fillWidth: true
                text: Translation.tr("Daylight %1").arg(root.daylightMin > 0 ? WL.fmtDuration(root.daylightMin) : "—")
                font.family: WeatherStyle.fontMain
                font.pixelSize: WeatherStyle.textCaption
                color: WeatherStyle.colSubtext
                elide: Text.ElideRight
            }

            StyledText {
                Layout.fillWidth: true
                text: Translation.tr("Clouds %1%").arg(root.cur ? Math.round(root.cur.clouds) : 0)
                font.family: WeatherStyle.fontMain
                font.pixelSize: WeatherStyle.textCaption
                color: WeatherStyle.colSubtext
                elide: Text.ElideRight
            }
        }
    }
}
