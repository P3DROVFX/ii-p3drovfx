import QtQuick
import qs.modules.common
import qs.modules.common.widgets

/** The place a file held over the dock will take, as wide as the gap is open. */
Item {
    id: root
    property bool mirrorIcon: false
    transform: Scale { origin.x: root.width / 2; xScale: root.mirrorIcon ? -1 : 1 }
    property string symbol: ""
    property real slotSize: 48
    /** The file is about to go into an app instead. */
    property bool dimmed: false
    readonly property real open: Math.max(0, Math.min(1, (root.width < root.height ? root.width : root.height) / Math.max(1, root.slotSize)))

    Rectangle {
        anchors.centerIn: parent
        width: Appearance.sizes.dockButtonSize * 0.92
        height: width
        scale: root.open
        radius: Appearance.rounding.normal
        color: Appearance.colors.colSecondaryContainer
        property real strength: root.dimmed ? 0.3 : 1
        opacity: root.open * strength
        Behavior on strength {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
        }
        MaterialSymbol {
            anchors.centerIn: parent
            text: root.symbol
            iconSize: parent.width * 0.5
            color: Appearance.colors.colOnSecondaryContainer
        }
    }
}
