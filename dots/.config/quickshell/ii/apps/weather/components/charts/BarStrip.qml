pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.weather.components

/**
 * Vertical bar strip matching Overview B Rain tile:
 * single soft colLayer2 container behind the bars, peak bar in colPrimary,
 * remaining bars in 45% alpha colPrimary, clean labels below.
 */
Item {
    id: root

    /// [{ value: number, label: string, highlight?: bool }]
    property var items: []
    property real maxValue: 100
    property real barRadius: 6
    property real barSpacing: 6
    property bool showLabels: true
    property color colHighlight: WeatherStyle.colPrimary
    property color colNormal: WeatherStyle.tint(WeatherStyle.colPrimary, 0.45)
    property color colBackdrop: WeatherStyle.colLayer2

    implicitHeight: 96
    implicitWidth: 220

    ColumnLayout {
        anchors.fill: parent
        spacing: 6

        // Single soft rounded container behind all bars (exact prototype look)
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 16
            color: root.colBackdrop

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                anchors.topMargin: 10
                anchors.bottomMargin: 6
                spacing: root.barSpacing

                Repeater {
                    model: root.items

                    delegate: Item {
                        id: slot
                        required property var modelData
                        readonly property real frac: Math.max(0, Math.min(1, Number(modelData.value || 0) / Math.max(1, root.maxValue)))
                        readonly property bool isPeak: Boolean(modelData.highlight)

                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            height: slot.frac > 0
                                ? Math.max(6, Math.round(parent.height * slot.frac))
                                : 4
                            radius: Math.min(root.barRadius, width / 2, height / 2)
                            color: slot.isPeak
                                ? root.colHighlight
                                : (slot.frac > 0 ? root.colNormal : WeatherStyle.tint(WeatherStyle.colPrimary, 0.16))
                        }
                    }
                }
            }
        }

        RowLayout {
            visible: root.showLabels
            Layout.fillWidth: true
            Layout.leftMargin: 4
            Layout.rightMargin: 4
            spacing: 2

            Repeater {
                model: root.items

                delegate: StyledText {
                    required property var modelData
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: modelData.label ?? ""
                    font.family: WeatherStyle.fontMain
                    font.pixelSize: 10
                    font.weight: modelData.highlight ? Font.Bold : Font.Medium
                    color: modelData.highlight ? WeatherStyle.colOnSurface : WeatherStyle.colSubtext
                }
            }
        }
    }
}
