import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard

/** Round icon-only button (44). Always carries a tooltip and an accessible name. */
RippleButton {
    id: root

    property string symbol: ""
    property string tooltip: ""
    property real size: DashboardStyle.controlHeight
    property real iconSize: 22
    property real iconFill: 0
    property color bg: "transparent"
    property color fg: DashboardStyle.tx

    implicitWidth: root.size
    implicitHeight: root.size
    buttonRadius: root.size / 2
    colBackground: root.bg
    colBackgroundHover: DashboardStyle.state(root.bg.a > 0 ? root.bg : DashboardStyle.tint(root.fg, 0), root.fg, true, false)
    colBackgroundToggled: root.bg
    colRipple: DashboardStyle.tint(root.fg, 16)
    Accessible.name: root.tooltip
    Accessible.role: Accessible.Button

    // The content lays itself out over the whole control (Button pads 8 px by default).
    padding: 0
    contentItem: Item {
        MaterialSymbol {
            anchors.centerIn: parent
            text: root.symbol
            iconSize: root.iconSize
            fill: root.iconFill
            color: root.enabled ? root.fg : DashboardStyle.tint(root.fg, 38)
        }
    }

    StyledToolTip {
        extraVisibleCondition: root.hovered && root.tooltip.length > 0
        text: root.tooltip
    }
}
