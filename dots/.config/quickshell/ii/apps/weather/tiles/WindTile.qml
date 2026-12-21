pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common.widgets
import qs.weather.components
import qs.weather.components.charts
import "../logic/WeatherLogic.js" as WL

/**
 * Wind tile: secondaryContainer surface, WIND caption + Beaufort primary chip,
 * WindCompass (220x220), 3 stacked stat blocks (FROM, GUSTS, BEAUFORT), and
 * 0-60 km/h gust/steady wind bar at bottom.
 */
WeatherTile {
    id: root

    property var bundle: null
    property var settings: ({})

    readonly property var cur: root.bundle?.current ?? null
    readonly property string windUnit: root.settings?.units?.wind ?? "kmh"
    readonly property real speedMs: Number(root.cur?.windMs ?? 0)
    readonly property real gustMs: Number(root.cur?.gustMs ?? root.speedMs)
    readonly property real deg: Number(root.cur?.deg ?? 0)
    readonly property var bf: WL.beaufort(root.speedMs)
    readonly property real steadyFrac: Math.min(1.0, (root.speedMs * 3.6) / 60.0)
    readonly property real gustFrac: Math.min(1.0, (root.gustMs * 3.6) / 60.0)

    surface: "sc"
    tilePadding: 18

    ColumnLayout {
        anchors.fill: parent
        spacing: 10

        // Header: WIND caption + Beaufort primary pill chip
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            WeatherCaption {
                text: Translation.tr("Wind")
                colText: WeatherStyle.tint(WeatherStyle.colOnSecondaryContainer, 0.78)
            }

            Item { Layout.fillWidth: true }

            Rectangle {
                implicitHeight: 28
                implicitWidth: bfText.implicitWidth + 20
                radius: WeatherStyle.pill(28)
                color: WeatherStyle.colPrimary

                StyledText {
                    id: bfText
                    anchors.centerIn: parent
                    text: Translation.tr(root.bf.label)
                    font.family: WeatherStyle.fontMain
                    font.pixelSize: 12
                    font.weight: Font.Bold
                    color: WeatherStyle.colOnPrimary
                }
            }
        }

        // Main row: Compass on left (guaranteed large), 3 stacked stat cards on right
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 12

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumWidth: 130

                WindCompass {
                    anchors.centerIn: parent
                    width: Math.round(Math.max(110, Math.min(210, parent.width, parent.height)))
                    height: width
                    deg: root.deg
                    speedText: root.cur ? WL.fmtWind(root.speedMs, root.windUnit, false) : "—"
                    unitText: WL.windUnitLabel(root.windUnit)
                }
            }

            ColumnLayout {
                Layout.preferredWidth: Math.round(Math.min(138, Math.max(100, root.width * 0.34)))
                Layout.maximumWidth: 148
                Layout.fillHeight: true
                spacing: 4

                Repeater {
                    model: [
                        {
                            caption: Translation.tr("From"),
                            value: root.cur ? (WL.compassLabel(root.deg) + " · " + Math.round(root.deg) + "°") : "—",
                            isFirst: true,
                            isLast: false
                        },
                        {
                            caption: Translation.tr("Gusts"),
                            value: root.cur ? WL.fmtWind(root.gustMs, root.windUnit, true) : "—",
                            isFirst: false,
                            isLast: false
                        },
                        {
                            caption: Translation.tr("Beaufort"),
                            value: Translation.tr("Force %1").arg(root.bf.force),
                            isFirst: false,
                            isLast: true
                        }
                    ]

                    delegate: Rectangle {
                        required property var modelData

                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        topLeftRadius: modelData.isFirst ? WeatherStyle.radiusSmall : WeatherStyle.radiusJoin
                        topRightRadius: topLeftRadius
                        bottomLeftRadius: modelData.isLast ? WeatherStyle.radiusSmall : WeatherStyle.radiusJoin
                        bottomRightRadius: bottomLeftRadius
                        color: WeatherStyle.tint(WeatherStyle.colOnSecondaryContainer, 0.09)

                        ColumnLayout {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: 12
                            anchors.rightMargin: 10
                            spacing: 1

                            WeatherCaption {
                                text: modelData.caption
                                colText: WeatherStyle.tint(WeatherStyle.colOnSecondaryContainer, 0.72)
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: modelData.value
                                font.family: WeatherStyle.fontMain
                                font.pixelSize: 15
                                font.weight: Font.Bold
                                color: WeatherStyle.colOnSecondaryContainer
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
            }
        }

        // Bottom: 0-60 km/h steady + gust bar
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 10
                radius: 5
                color: WeatherStyle.tint(WeatherStyle.colOnSecondaryContainer, 0.12)

                // Gust bar (40% alpha)
                Rectangle {
                    height: parent.height
                    width: Math.max(height, Math.round(parent.width * root.gustFrac))
                    radius: height / 2
                    color: WeatherStyle.tint(WeatherStyle.colPrimary, 0.40)
                }

                // Steady wind bar
                Rectangle {
                    height: parent.height
                    width: Math.max(height, Math.round(parent.width * root.steadyFrac))
                    radius: height / 2
                    color: WeatherStyle.colPrimary
                }
            }

            RowLayout {
                Layout.fillWidth: true

                StyledText {
                    text: Translation.tr("Steady %1").arg(WL.fmtWind(root.speedMs, root.windUnit, false))
                    font.family: WeatherStyle.fontMain
                    font.pixelSize: 12
                    font.weight: Font.Bold
                    color: WeatherStyle.colOnSecondaryContainer
                }

                Item { Layout.fillWidth: true }

                StyledText {
                    text: root.windUnit === "mph" ? "0–37 mph"
                        : (root.windUnit === "ms" ? "0–17 m/s" : "0–60 km/h")
                    font.family: WeatherStyle.fontMain
                    font.pixelSize: 12
                    font.weight: Font.Bold
                    color: WeatherStyle.tint(WeatherStyle.colOnSecondaryContainer, 0.78)
                }
            }
        }
    }
}
