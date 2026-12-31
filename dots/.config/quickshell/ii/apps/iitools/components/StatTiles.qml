import QtQuick
import qs.modules.common.widgets
import qs.monitor
import qs.monitor.components

/// Two by two: what is measured, its value, and what that means.
Grid {
    id: root
    property var tiles: []
    property color base: MonitorStyle.l2
    property bool icons: false
    property real tileHeight: 112
    columns: 2
    spacing: 8
    Repeater {
        model: root.tiles
        Rectangle {
            id: tile
            required property var modelData
            width: (root.width - 8) / 2
            height: root.tileHeight
            radius: 20
            color: root.base
            MaterialSymbol { visible: root.icons; anchors { right: parent.right; top: parent.top; margins: 12 } text: tile.modelData.icon; iconSize: 20; fill: 1; color: MonitorStyle.sub }
            Column {
                x: 14
                width: parent.width - 28
                anchors.verticalCenter: parent.verticalCenter
                MText { width: parent.width - (root.icons ? 24 : 0); text: tile.modelData.name; size: 13; leading: 18; axes: MonitorStyle.axesStrong; color: MonitorStyle.sub }
                MText { width: parent.width; text: tile.modelData.value; size: root.icons ? 25 : 21; leading: root.icons ? 34 : 25; tabular: false; axes: MonitorStyle.axesValue }
                MText { width: parent.width; text: tile.modelData.detail; visible: text !== "" && root.tileHeight >= 76; size: 13; leading: 18; tabular: false; color: MonitorStyle.sub }
            }
        }
    }
}
