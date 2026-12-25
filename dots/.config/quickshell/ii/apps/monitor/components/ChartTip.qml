import QtQuick
import qs.monitor
import qs.monitor.components

/// Hover readout over a chart: pill label, plus vertical line and dot for curve charts.
Item {
    id: root
    property bool active: false
    property bool isBar: false
    /// 0..1 horizontal position within the plot area.
    property real fx: 0
    /// 0..1 vertical position from top within the plot area.
    property real fy: 0
    property string valueText: ""
    property string agoText: ""
    property real edgePad: 70

    anchors.fill: parent
    visible: root.active

    readonly property real px: root.fx * root.width
    readonly property real py: root.fy * root.height
    readonly property real clampedX: Math.max(root.edgePad, Math.min(root.width - root.edgePad, root.px))

    Rectangle {
        visible: !root.isBar
        x: root.px - 2
        y: 0
        width: 4
        height: root.height
        radius: 2
        color: MonitorStyle.tx
    }
    Rectangle {
        visible: !root.isBar
        x: root.px - 10
        y: root.py - 10
        width: 20
        height: 20
        radius: 10
        color: MonitorStyle.tx
    }
    Rectangle {
        id: pill
        width: pillRow.implicitWidth + 32
        height: 40
        radius: 20
        color: MonitorStyle.tx
        x: Math.max(0, Math.min(root.width - width, root.clampedX - width / 2))
        y: Math.max(-24, Math.min(root.height - height, root.py + (root.isBar ? -48 : -56)))

        Row {
            id: pillRow
            anchors.centerIn: parent
            spacing: 8
            MText {
                text: root.valueText
                size: 15
                axes: MonitorStyle.axesStrong
                color: MonitorStyle.bg
            }
            MText {
                text: root.agoText
                size: 15
                axes: MonitorStyle.axesText
                color: MonitorStyle.bg
            }
        }
    }
}
