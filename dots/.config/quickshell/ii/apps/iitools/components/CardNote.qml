import QtQuick
import qs.modules.common.widgets
import qs.monitor
import qs.monitor.components

/// What a card says while it has nothing to show.
Item {
    id: root
    property string icon: ""
    property string text: ""
    property string shape: MonitorStyle.shapes.flower
    Column {
        anchors.centerIn: parent
        width: Math.min(parent.width - 16, 300)
        spacing: 8
        ShapeBadge {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.height >= words.implicitHeight + 72
            size: 56
            icon: root.icon
            shape: root.shape
        }
        MText {
            id: words
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: root.text
            size: 13
            leading: 18
            wrapMode: Text.Wrap
            maximumLineCount: 4
            color: MonitorStyle.sub
        }
    }
}
