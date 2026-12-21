pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common.widgets
import qs.weather.components
import "../logic/WeatherLogic.js" as WL

/**
 * Next 24 hours tile matching Overview B prototype literally:
 * - Bold 18 px title + 13 px "3-hour steps"
 * - 8 equal columns (gap 4 px), first in colSecondaryContainer, others in colLayer2
 * - Each cell vertically centered (gap 4 px, padding 6px 10px):
 *   1) Hour label (12 px bold)
 *   2) [icon 22 px FILL 1] + [temp 17 px bold] side by side (gap 4 px)
 *   3) 4 px pop progress bar + pop % (12 px bold)
 */
WeatherTile {
    id: root

    property var bundle: null
    property var settings: ({})
    property bool compact: false

    readonly property int tz: Number(root.bundle?.tz ?? 0)
    readonly property string tempUnit: root.settings?.units?.temp ?? "C"
    readonly property var steps: (root.bundle?.steps ?? []).slice(0, 8)

    surface: "l1"
    tilePadding: 14

    ColumnLayout {
        anchors.fill: parent
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 4
            spacing: 10

            StyledText {
                text: Translation.tr("Next 24 hours")
                font.family: WeatherStyle.fontTitle
                font.variableAxes: ({ "wght": 700, "ROND": 100 })
                font.pixelSize: WeatherStyle.textCardTitle
                font.weight: Font.Bold
                color: WeatherStyle.colOnSurface
            }

            StyledText {
                Layout.alignment: Qt.AlignBaseline
                text: Translation.tr("3-hour steps")
                font.family: WeatherStyle.fontMain
                font.pixelSize: WeatherStyle.textCaption
                color: WeatherStyle.colSubtext
            }

            Item { Layout.fillWidth: true }
        }

        Flickable {
            id: hourlyFlick
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            interactive: root.compact && contentWidth > width
            contentWidth: root.compact ? Math.max(width, 8 * 92 + 7 * 4) : width
            contentHeight: height
            boundsBehavior: Flickable.StopAtBounds

            RowLayout {
                width: hourlyFlick.contentWidth
                height: hourlyFlick.height
                spacing: 4

                Repeater {
                    model: root.steps

                    delegate: Rectangle {
                        id: stepCell
                        required property var modelData
                        required property int index

                        readonly property bool isNow: index === 0
                        readonly property bool isFirst: index === 0
                        readonly property bool isLast: index === (root.steps.length - 1)
                        readonly property color fg: isNow ? WeatherStyle.colOnSecondaryContainer : WeatherStyle.colOnSurface

                        Layout.minimumWidth: 0
                        Layout.preferredWidth: 0
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        topLeftRadius: isFirst ? WeatherStyle.radiusLarge : WeatherStyle.radiusJoin
                        bottomLeftRadius: topLeftRadius
                        topRightRadius: isLast ? WeatherStyle.radiusLarge : WeatherStyle.radiusJoin
                        bottomRightRadius: topRightRadius
                        color: isNow ? WeatherStyle.colSecondaryContainer : WeatherStyle.colLayer2

                        ColumnLayout {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 4

                            StyledText {
                                Layout.fillWidth: true
                                text: stepCell.isNow ? Translation.tr("Now") : WL.fmtHour(stepCell.modelData.dt, root.tz)
                                font.family: WeatherStyle.fontMain
                                font.pixelSize: 12
                                font.weight: Font.Bold
                                color: stepCell.fg
                            }

                            RowLayout {
                                spacing: 4

                                MaterialSymbol {
                                    Layout.alignment: Qt.AlignVCenter
                                    text: stepCell.modelData.icon ?? "clear_day"
                                    iconSize: 22
                                    fill: 1
                                    color: stepCell.fg
                                }

                                StyledText {
                                    Layout.alignment: Qt.AlignVCenter
                                    text: WL.fmtTemp(stepCell.modelData.temp, root.tempUnit, false)
                                    font.family: WeatherStyle.fontNumbers
                                    font.variableAxes: WeatherStyle.axesDigitsBold
                                    font.pixelSize: 17
                                    font.weight: Font.Bold
                                    color: stepCell.fg
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 4

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 4
                                    radius: 2
                                    color: stepCell.isNow
                                        ? WeatherStyle.tint(WeatherStyle.colOnSecondaryContainer, 0.22)
                                        : WeatherStyle.colSecondaryContainer

                                    Rectangle {
                                        height: parent.height
                                        width: stepCell.modelData.pop > 0
                                            ? Math.max(4, Math.round(parent.width * Math.max(0, Math.min(1, Number(stepCell.modelData.pop || 0) / 100.0))))
                                            : 0
                                        radius: 2
                                        color: WeatherStyle.colPrimary
                                    }
                                }

                                StyledText {
                                    text: Math.round(Number(stepCell.modelData.pop || 0)) + "%"
                                    font.family: WeatherStyle.fontMain
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    color: stepCell.fg
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
