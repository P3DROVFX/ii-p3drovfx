import QtQuick
import qs.modules.common.widgets
import qs.monitor
import qs.monitor.components

/// A pill with an icon and a word. `tone`: tonal | primary | danger | ghost | dashed | inherit.
DynCard {
    id: root
    property string text: ""
    property string icon: ""
    property string tone: "tonal"
    property bool small: false
    property bool compact: false // only the icon
    property color ink: ({ tonal: MonitorStyle.onsc, primary: MonitorStyle.onp, danger: MonitorStyle.onerc, ghost: MonitorStyle.p, dashed: MonitorStyle.tx })[root.tone] ?? MonitorStyle.tx
    readonly property bool _wordless: root.compact || root.text === ""

    implicitHeight: root.small ? 36 : 44
    implicitWidth: root._wordless ? root.implicitHeight : row.implicitWidth + (root.icon && !root.small ? 36 : root.icon ? 24 : root.small ? 28 : 40)
    radii: root.pressed ? 14 : root.height / 2
    clickable: root.enabled
    label: root.text
    opacity: root.enabled ? 1 : 0.4
    base: ({ tonal: MonitorStyle.sc, primary: MonitorStyle.p, danger: MonitorStyle.erc, ghost: "transparent", dashed: "transparent" })[root.tone] ?? MonitorStyle.alpha(root.ink, 0.16)
    color: root.tone === "ghost" && root.hovered ? MonitorStyle.alpha(MonitorStyle.p, 0.1) : root.tone === "dashed" && root.hovered ? MonitorStyle.alpha(MonitorStyle.tx, 0.07)
        : root.hovered && root.clickable ? MonitorStyle.mix(root.base, root.ink, 0.9) : root.base

    DashedBorder {
        anchors.fill: parent
        visible: root.tone === "dashed"
        color: MonitorStyle.m3.m3outlineVariant
        borderWidth: 1.5
        dashLength: 4
        gapLength: 3
        radius: root.height / 2
    }
    Row {
        id: row
        anchors.centerIn: parent
        spacing: root.small ? 6 : 8
        MaterialSymbol {
            visible: root.icon !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: root.icon
            iconSize: root.small ? 18 : 20
            fill: root.tone === "danger" ? 1 : 0
            color: root.ink
        }
        MText {
            visible: !root._wordless
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, Math.max(0, root.width - (root.icon ? 44 : 20)))
            text: root.text
            size: root.small ? 14 : 15
            tabular: false
            axes: MonitorStyle.axesStrong
            color: root.ink
        }
    }
    Tip {
        text: root.text
        shown: root.compact && root.hovered
    }
}
