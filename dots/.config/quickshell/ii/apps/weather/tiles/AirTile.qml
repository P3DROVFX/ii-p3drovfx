pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common.widgets
import qs.weather.components
import "../logic/WeatherLogic.js" as WL

/**
 * Air quality tile: clickable tertiaryContainer surface that opens Air page.
 * Caption + arrow_outward, 28 px bold level name, "N of 5 · dominant pollutants",
 * and 5 segments with the current level 1.6x wider in colTertiary.
 */
WeatherTile {
    id: root

    property var bundle: null
    property var settings: ({})

    signal airRequested()

    readonly property var air: root.bundle?.air ?? null
    readonly property int aqi: Number(root.air?.aqi ?? 0)
    readonly property var dominant: WL.dominantPollutants(root.air?.comps ?? null)
    readonly property string detailLine: {
        if (root.aqi <= 0) return "—";
        const base = Translation.tr("%1 of 5").arg(root.aqi);
        if (root.dominant.length > 0) return base + " · " + root.dominant.slice(0, 2).join(", ");
        return base;
    }

    surface: "tc"
    clickable: true
    tilePadding: 16
    onClicked: root.airRequested()

    ColumnLayout {
        anchors.fill: parent
        spacing: 4

        RowLayout {
            Layout.fillWidth: true

            WeatherCaption {
                text: Translation.tr("Air quality")
                colText: WeatherStyle.tint(WeatherStyle.colOnTertiaryContainer, 0.78)
            }

            Item { Layout.fillWidth: true }

            MaterialSymbol {
                text: "arrow_outward"
                iconSize: 18
                color: WeatherStyle.colOnTertiaryContainer
            }
        }

        Item { Layout.fillHeight: true }

        StyledText {
            Layout.fillWidth: true
            text: root.aqi > 0 ? Translation.tr(WL.aqiLabel(root.aqi)) : "—"
            font.family: WeatherStyle.fontMain
            font.pixelSize: WeatherStyle.textTileValue
            font.weight: Font.Bold
            color: WeatherStyle.colOnTertiaryContainer
            elide: Text.ElideRight
        }

        StyledText {
            Layout.fillWidth: true
            text: root.detailLine
            font.family: WeatherStyle.fontMain
            font.pixelSize: 12
            font.weight: Font.Medium
            color: WeatherStyle.tint(WeatherStyle.colOnTertiaryContainer, 0.8)
            elide: Text.ElideRight
        }

        // 5 connected segments; active segment is 1.6x wider in colTertiary
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 6
            spacing: 3

            Repeater {
                model: 5

                delegate: Rectangle {
                    required property int index
                    readonly property bool isCurrent: (index + 1) === root.aqi

                    Layout.fillWidth: true
                    Layout.preferredWidth: isCurrent ? 16 : 10
                    implicitHeight: 10
                    radius: isCurrent ? 5 : 3
                    color: isCurrent
                        ? WeatherStyle.colTertiary
                        : WeatherStyle.tint(WeatherStyle.colOnTertiaryContainer, 0.18)
                }
            }
        }
    }
}
