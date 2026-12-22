pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs.services
import qs.clock.components
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

/** How much is installed, over the install types that filter the list. */
Item {
    id: root

    /// [{ id, label, icon, count }], "all" first.
    property var filters: []
    property string current: "all"
    property int count: 0
    property real totalSize: 0

    signal selected(string filterId)

    ColumnLayout {
        anchors.fill: parent
        spacing: ClockStyle.paneGap

        ClippingRectangle {
            id: hero
            Layout.fillWidth: true
            implicitHeight: 148
            radius: ClockStyle.radiusCard
            color: ClockStyle.colPrimaryContainer

            // Parked past the corner on purpose; the tile clips it.
            MaterialShape {
                x: hero.width - width * 0.62
                y: hero.height - height * 0.66
                implicitSize: 150
                shape: MaterialShape.Shape.Cookie9Sided
                color: ColorUtils.applyAlpha(ClockStyle.colOnPrimaryContainer, 0.09)
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: ClockStyle.cardPadding
                spacing: 0

                StyledText {
                    text: root.count
                    font.family: ClockStyle.fontMain
                    font.variableAxes: ClockStyle.axesDigitsBold
                    font.pixelSize: 76
                    lineHeight: 0.86
                    color: ClockStyle.colOnPrimaryContainer
                }

                Item {
                    Layout.fillHeight: true
                }

                StyledText {
                    Layout.fillWidth: true
                    text: root.totalSize > 0 ? Translation.tr("programs · %1").arg(ProgramsStyle.bytes(root.totalSize)) : Translation.tr("programs")
                    elide: Text.ElideRight
                    font.pixelSize: ClockStyle.textNormal
                    font.variableAxes: ProgramsStyle.axesBold
                    color: ClockStyle.colOnPrimaryContainer
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: ClockStyle.radiusLarge
            color: ClockStyle.colPane

            StyledFlickable {
                anchors.fill: parent
                anchors.margins: ClockStyle.panePadding
                contentWidth: width
                contentHeight: rows.implicitHeight
                clip: true

                Column {
                    id: rows
                    width: parent.width
                    spacing: 2

                    Repeater {
                        model: root.filters

                        ClockRailItem {
                            required property var modelData
                            required property int index

                            width: rows.width
                            rowHeight: 48
                            symbol: modelData.icon
                            label: modelData.label
                            badge: String(modelData.count)
                            current: root.current === modelData.id
                            isFirst: index === 0
                            isLast: index === root.filters.length - 1
                            prevIsCurrent: index > 0 && root.current === root.filters[index - 1]?.id
                            nextIsCurrent: root.current === root.filters[index + 1]?.id
                            // The pane clips, so the rail's hover growth would lose its edges.
                            scale: down ? 0.97 : 1
                            onTriggered: root.selected(modelData.id)
                        }
                    }
                }
            }
        }
    }
}
