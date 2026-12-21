pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common.widgets
import qs.weather.components
import "../logic/WeatherLogic.js" as WL

/**
 * Visibility tile: caption + icon, distance (km/mi or "—" if missing), word
 * (Clear/Good/Hazy/Foggy), 4 connected level segments, and Fog · Haze · Clear labels.
 */
WeatherTile {
    id: root

    property var bundle: null
    property var settings: ({})

    readonly property var cur: root.bundle?.current ?? null
    readonly property string windUnit: root.settings?.units?.wind ?? "kmh"
    readonly property var visMeters: root.cur ? root.cur.vis : null
    readonly property int level: WL.visibilityLevel(root.visMeters)

    surface: "l1"
    tilePadding: 16

    ColumnLayout {
        anchors.fill: parent
        spacing: 4

        RowLayout {
            Layout.fillWidth: true

            WeatherCaption {
                text: Translation.tr("Visibility")
            }

            Item { Layout.fillWidth: true }

            MaterialSymbol {
                text: "visibility"
                iconSize: 18
                color: WeatherStyle.colSubtext
            }
        }

        Item { Layout.fillHeight: true }

        StyledText {
            text: root.visMeters !== null && root.visMeters !== undefined
                ? WL.fmtVisibility(root.visMeters, root.windUnit)
                : "—"
            font.family: WeatherStyle.fontNumbers
            font.variableAxes: WeatherStyle.axesDigitsBold
            font.pixelSize: WeatherStyle.textTileValue
            font.weight: Font.Bold
            color: WeatherStyle.colOnSurface
        }

        StyledText {
            Layout.fillWidth: true
            text: root.level > 0 ? Translation.tr(WL.visibilityWord(root.visMeters)) : "—"
            font.family: WeatherStyle.fontMain
            font.pixelSize: WeatherStyle.textCaption
            font.weight: Font.Medium
            color: WeatherStyle.colSubtext
            elide: Text.ElideRight
        }

        // 4 connected segments
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 4
            spacing: 3

            Repeater {
                model: 4

                delegate: Rectangle {
                    required property int index
                    readonly property bool filled: (index + 1) <= root.level

                    Layout.fillWidth: true
                    implicitHeight: 8
                    topLeftRadius: index === 0 ? 4 : 2
                    bottomLeftRadius: topLeftRadius
                    topRightRadius: index === 3 ? 4 : 2
                    bottomRightRadius: topRightRadius
                    color: filled ? WeatherStyle.colPrimary : WeatherStyle.colLayer2
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true

            StyledText {
                text: Translation.tr("Fog")
                font.family: WeatherStyle.fontMain
                font.pixelSize: 10
                color: WeatherStyle.colSubtext
            }
            Item { Layout.fillWidth: true }
            StyledText {
                text: Translation.tr("Haze")
                font.family: WeatherStyle.fontMain
                font.pixelSize: 10
                color: WeatherStyle.colSubtext
            }
            Item { Layout.fillWidth: true }
            StyledText {
                text: Translation.tr("Clear")
                font.family: WeatherStyle.fontMain
                font.pixelSize: 10
                color: WeatherStyle.colSubtext
            }
        }
    }
}
