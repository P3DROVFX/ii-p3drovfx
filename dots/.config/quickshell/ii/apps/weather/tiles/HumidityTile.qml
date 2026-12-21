import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common.widgets
import qs.weather.components
import "../logic/WeatherLogic.js" as WL

/**
 * Humidity tile: vertical 30 px tube (colLayer2, filled from bottom in colPrimary),
 * caption, 30 px bold percentage, comfort word, and Magnus dew point.
 */
WeatherTile {
    id: root

    property var bundle: null
    property var settings: ({})

    readonly property var cur: root.bundle?.current ?? null
    readonly property string tempUnit: root.settings?.units?.temp ?? "C"
    readonly property real hum: Number(root.cur?.hum ?? 0)
    readonly property real dewC: root.cur ? WL.dewPoint(root.cur.temp, root.cur.hum) : 0

    surface: "l1"
    tilePadding: 16

    RowLayout {
        anchors.fill: parent
        spacing: 14

        // Vertical 30 px tube
        Rectangle {
            Layout.preferredWidth: 30
            Layout.fillHeight: true
            radius: 15
            color: WeatherStyle.colLayer2
            clip: true

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: Math.max(12, Math.round(parent.height * Math.max(0, Math.min(1, root.hum / 100.0))))
                radius: 15
                color: WeatherStyle.colPrimary
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 2

            WeatherCaption {
                text: Translation.tr("Humidity")
            }

            Item { Layout.fillHeight: true }

            RowLayout {
                spacing: 2

                StyledText {
                    text: root.cur ? String(Math.round(root.hum)) : "—"
                    font.family: WeatherStyle.fontNumbers
                    font.variableAxes: WeatherStyle.axesDigitsBold
                    font.pixelSize: WeatherStyle.textTileValueLg
                    font.weight: Font.Bold
                    color: WeatherStyle.colOnSurface
                }

                StyledText {
                    visible: root.cur !== null
                    Layout.alignment: Qt.AlignBaseline
                    text: "%"
                    font.family: WeatherStyle.fontMain
                    font.pixelSize: 16
                    font.weight: Font.Bold
                    color: WeatherStyle.colOnSurface
                }
            }

            StyledText {
                Layout.fillWidth: true
                text: root.cur ? Translation.tr(WL.humidityWord(root.hum)) : "—"
                font.family: WeatherStyle.fontMain
                font.pixelSize: WeatherStyle.textCaption
                font.weight: Font.DemiBold
                color: WeatherStyle.colOnSurfaceVariant
                elide: Text.ElideRight
            }

            StyledText {
                Layout.fillWidth: true
                text: root.cur ? Translation.tr("Dew %1").arg(WL.fmtTemp(root.dewC, root.tempUnit, false)) : "—"
                font.family: WeatherStyle.fontMain
                font.pixelSize: 12
                color: WeatherStyle.colSubtext
                elide: Text.ElideRight
            }
        }
    }
}
