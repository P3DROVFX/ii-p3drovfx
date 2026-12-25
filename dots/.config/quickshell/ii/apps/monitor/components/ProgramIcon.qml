import QtQuick
import Quickshell.Widgets
import qs.modules.common.widgets
import qs.monitor

/// A program's own icon. Those without one (daemons, kernel threads) show a symbol, in a shape
/// where the design has one (`badge`).
Item {
    id: root
    /// What MonitorNames.of() says of it.
    property var who: null
    property real size: 24
    property bool badge: false
    property real badgeSize: root.size
    property real symbolSize: root.badge ? Math.round(root.badgeSize * 0.52) : root.size
    property color color: MonitorStyle.tx
    property color badgeColor: MonitorStyle.sc
    property bool filled: root.badge
    property string shape: root.who?.shape || MonitorStyle.shapes.circle

    readonly property string source: root.who?.image ?? ""
    readonly property bool drawn: root.source.length > 0 && image.status !== Image.Error

    implicitWidth: root.badge ? root.badgeSize : root.size
    implicitHeight: implicitWidth

    IconImage {
        id: image
        anchors.centerIn: parent
        implicitSize: root.size
        visible: root.drawn
        source: root.source
        mipmap: true
    }
    ShapeBadge {
        visible: root.badge && !root.drawn
        anchors.centerIn: parent
        size: root.badgeSize
        iconSize: root.symbolSize
        shape: root.shape
        icon: root.who?.icon ?? ""
        color: root.badgeColor
        iconColor: root.color
    }
    MaterialSymbol {
        visible: !root.badge && !root.drawn
        anchors.centerIn: parent
        text: root.who?.icon ?? ""
        iconSize: root.symbolSize
        fill: root.filled ? 1 : 0
        color: root.color
    }
}
