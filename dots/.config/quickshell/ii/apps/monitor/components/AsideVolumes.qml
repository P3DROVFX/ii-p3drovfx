pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.monitor
import "../MonitorShapes.js" as Shapes

/// Disk volumes with progress fills. More than four scroll inside the block.
Item {
    id: root
    property var part: null

    readonly property var volumes: root.part?.volumes ?? []
    readonly property int totalCount: root.volumes.length
    readonly property int shownCount: Math.max(1, Math.min(4, root.totalCount))
    readonly property real pctSize: [92, 64, 46, 38][root.shownCount - 1] ?? 38
    readonly property bool scrolls: root.totalCount > 4
    readonly property real rowH: root.scrolls ? (292 - 9) / 4 : (292 - Math.max(0, root.totalCount - 1) * 3) / Math.max(1, root.totalCount)

    implicitWidth: MonitorStyle.aside
    implicitHeight: 292

    Flickable {
        anchors.fill: parent
        contentWidth: width
        contentHeight: col.implicitHeight
        clip: root.scrolls
        interactive: root.scrolls
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: col
            width: parent.width
            spacing: 3

            Repeater {
                model: root.totalCount

                DynCard {
                    id: row
                    required property int index
                    readonly property var vol: root.volumes[index] ?? ({ name: "", free: 0, used: 0 })
                    readonly property int pct: Math.max(0, Math.min(100, vol.used ?? 0))
                    readonly property bool hot: pct > 75
                    readonly property var rowRadii: Shapes.columnRadii(index, root.totalCount, -1, 94, 28)

                    width: col.width
                    height: root.rowH
                    base: MonitorStyle.l1
                    radii: row.rowRadii

                    // Progress fill with its own rounded corners so it matches the row cleanly without clipping.
                    Rectangle {
                        id: bar
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: parent.width * fill.value
                        color: row.hot ? MonitorStyle.tc : MonitorStyle.sc
                        topLeftRadius: Math.min(row.rowRadii[0], height / 2)
                        bottomLeftRadius: Math.min(row.rowRadii[3], height / 2)
                        topRightRadius: Math.min(23, height / 2)
                        bottomRightRadius: Math.min(23, height / 2)

                        Glide {
                            id: fill
                            to: Math.max(0, Math.min(1, row.pct / 100))
                            span: row.width
                        }
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 22
                        anchors.rightMargin: 22
                        spacing: 12

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: false
                            spacing: 5

                            MText {
                                Layout.fillWidth: true
                                text: row.vol.name ?? ""
                                size: 22
                                leading: 24.2
                                axes: MonitorStyle.axesWide
                                font.letterSpacing: 22 * -0.03
                                color: row.hot ? MonitorStyle.ontc : MonitorStyle.onsc
                            }

                            MText {
                                Layout.fillWidth: true
                                text: Translation.tr("%1 free").arg(MonitorFormat.space(row.vol.free))
                                size: 14
                                leading: 18
                                axes: MonitorStyle.axesStrong
                                color: row.hot ? MonitorStyle.ontc : MonitorStyle.onsc
                            }
                        }

                        MLine {
                            text: row.pct + "%"
                            size: root.pctSize
                            tightness: 1
                            color: MonitorStyle.tx
                        }
                    }
                }
            }
        }
    }
}
