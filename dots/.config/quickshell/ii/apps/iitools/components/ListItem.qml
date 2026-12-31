import QtQuick
import qs.modules.common.widgets
import qs.monitor
import qs.monitor.components

/// A row of a sheet: a shape with a symbol, two lines, and a mark at the end.
DynCard {
    id: root
    property bool first: false
    property bool last: false
    property bool on: false
    property bool dim: false
    property string icon: ""
    property string shape: MonitorStyle.shapes.cookie9
    property string title: ""
    property string line: ""
    property string mark: ""
    readonly property color ink: root.on ? MonitorStyle.onpc : MonitorStyle.tx
    height: Math.max(64, words.height + 20)
    radii: root.on ? 32 : [root.first ? 23 : 6, root.first ? 23 : 6, root.last ? 23 : 6, root.last ? 23 : 6]
    base: root.on ? MonitorStyle.pc : MonitorStyle.hst
    clickable: true
    label: root.title
    ShapeBadge {
        id: badge
        x: 12
        anchors.verticalCenter: parent.verticalCenter
        size: 44
        iconSize: 22
        icon: root.icon
        shape: root.shape
        color: root.on ? MonitorStyle.p : root.dim ? MonitorStyle.alpha(MonitorStyle.tx, 0.1) : MonitorStyle.sc
        iconColor: root.on ? MonitorStyle.onp : root.dim ? MonitorStyle.tx : MonitorStyle.onsc
    }
    Column {
        id: words
        anchors { left: badge.right; leftMargin: 12; right: glyph.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
        MText { width: parent.width; text: root.title; leading: 21; tabular: false; axes: MonitorStyle.axesStrong; color: root.ink }
        MText { width: parent.width; text: root.line; size: 13; leading: 18; wrapMode: Text.Wrap; maximumLineCount: 2; tabular: false; color: root.on ? root.ink : MonitorStyle.sub }
    }
    MaterialSymbol { id: glyph; anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter } text: root.mark; iconSize: 22; fill: root.on ? 1 : 0; color: root.on ? root.ink : root.dim ? MonitorStyle.sub : MonitorStyle.p }
}
