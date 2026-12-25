import QtQuick
import qs.modules.common.widgets
import qs.monitor

/// Round 44 px button with one symbol.
DynCard {
    id: root
    property string icon: ""
    property color iconColor: MonitorStyle.tx
    property real iconSize: 22
    property bool filled: false
    implicitWidth: 44
    implicitHeight: 44
    radii: root.pressed ? 14 : 22
    lift: false
    clickable: true
    MaterialSymbol {
        anchors.centerIn: parent
        text: root.icon
        iconSize: root.iconSize
        color: root.iconColor
        fill: root.filled ? 1 : 0
    }
}
