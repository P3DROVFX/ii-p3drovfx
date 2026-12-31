import QtQuick
import qs.modules.common.widgets
import qs.monitor
import qs.monitor.components

/// One on/off choice as a pill that squares up when on.
DynCard {
    id: root
    property string icon: ""
    property string text: ""
    property string tip: ""
    property bool checked: false
    implicitHeight: 52
    radii: root.checked || root.pressed ? 16 : root.height / 2
    clickable: root.enabled
    label: root.text
    opacity: root.enabled ? 1 : 0.4
    base: root.checked ? MonitorStyle.sc : MonitorStyle.l2
    Accessible.role: Accessible.CheckBox
    Accessible.checked: root.checked

    MaterialSymbol {
        id: glyph
        x: 14
        anchors.verticalCenter: parent.verticalCenter
        text: root.icon
        iconSize: 20
        fill: root.checked ? 1 : 0
        color: root.checked ? MonitorStyle.onsc : MonitorStyle.sub
    }
    MText {
        anchors {
            left: glyph.right; leftMargin: 9
            right: parent.right; rightMargin: 10
            verticalCenter: parent.verticalCenter
        }
        text: root.text
        size: 14
        leading: 17
        wrapMode: Text.Wrap
        maximumLineCount: 2
        axes: MonitorStyle.axesStrong
        color: root.checked ? MonitorStyle.onsc : MonitorStyle.tx
    }
    Tip {
        text: root.tip
        shown: root.tip !== "" && root.hovered
    }
}
