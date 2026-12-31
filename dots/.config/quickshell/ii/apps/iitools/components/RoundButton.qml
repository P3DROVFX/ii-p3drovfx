import QtQuick
import qs.modules.common.widgets
import qs.monitor
import qs.monitor.components

/// A round button with one symbol and its name in a tooltip. `quiet` has no fill until hovered.
DynCard {
    id: root
    property string icon: ""
    property string text: ""
    property real size: 44
    property real iconSize: root.size < 40 ? 20 : 22
    property bool quiet: false
    property bool checked: false
    property bool filled: root.checked
    property bool spinning: false
    property color ink: root.checked ? MonitorStyle.p : root.quiet ? MonitorStyle.sub : MonitorStyle.onsc

    implicitWidth: root.size
    implicitHeight: root.size
    radii: root.pressed ? root.size * 0.32 : root.size / 2
    clickable: root.enabled
    label: root.text
    opacity: root.enabled ? 1 : 0.4
    base: root.quiet ? "transparent" : MonitorStyle.sc
    color: root.quiet ? (root.hovered ? MonitorStyle.alpha(root.ink, 0.12) : MonitorStyle.alpha(root.ink, 0)) : root.hovered ? MonitorStyle.mix(root.base, root.ink, 0.88) : root.base

    MaterialSymbol {
        id: glyph
        anchors.centerIn: parent
        text: root.icon
        iconSize: root.iconSize
        color: root.ink
        fill: root.filled ? 1 : 0
        RotationAnimation on rotation {
            running: root.spinning && root.visible && !MonitorStyle.still
            from: 0
            to: 360
            duration: 1000
            loops: Animation.Infinite
            onRunningChanged: if (!running) glyph.rotation = 0
        }
    }
    Tip {
        text: root.text
        shown: root.text !== "" && root.hovered
    }
}
