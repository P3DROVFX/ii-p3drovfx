import QtQuick
import qs.monitor
import qs.monitor.components

/// A card's name, with its small buttons at the right.
Item {
    id: root
    property string text: ""
    default property alias buttons: row.data
    width: parent?.width ?? 0
    height: 36
    MText {
        x: 4
        width: row.x - 8
        anchors.verticalCenter: parent.verticalCenter
        text: root.text
        size: 18
        axes: MonitorStyle.axesStrong
    }
    Row {
        id: row
        anchors.right: parent.right
        spacing: 2
    }
}
