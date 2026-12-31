import QtQuick
import qs.iitools
import qs.monitor
import qs.monitor.components

/// One thing ii tools does, on or off.
DynCard {
    id: root
    property var spec // [icon, name, what it is, path]
    property int turn: 0
    readonly property bool on: ToolsOptions.on(root.spec[3])
    height: 128
    radii: 23
    clickable: true
    base: root.on ? MonitorStyle.sc : MonitorStyle.l1
    label: root.spec[1]
    Accessible.role: Accessible.CheckBox
    Accessible.checked: root.on
    onClicked: PhoneLink.setOption(root.spec[3], !root.on)
    ShapeBadge {
        x: 14
        y: 14
        size: 44
        icon: root.spec[0]
        shape: root.on ? ToolsShapes.turn(root.turn) : MonitorStyle.shapes.circle
        color: root.on ? MonitorStyle.p : MonitorStyle.alpha(MonitorStyle.tx, 0.1)
        iconColor: root.on ? MonitorStyle.onp : MonitorStyle.tx
    }
    ToggleSwitch {
        anchors.right: parent.right
        anchors.rightMargin: 14
        y: 14
        enabled: false // the whole tile is the switch
        activeFocusOnTab: false
        checked: root.on
    }
    Column {
        x: 14
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 12
        width: parent.width - 28
        spacing: 1
        MText { width: parent.width; text: root.spec[1]; leading: 21; tabular: false; axes: MonitorStyle.axesStrong; color: root.on ? MonitorStyle.onsc : MonitorStyle.tx }
        MText { width: parent.width; text: root.spec[2]; size: 13; leading: 17; tabular: false; color: root.on ? MonitorStyle.onsc : MonitorStyle.sub }
    }
}
