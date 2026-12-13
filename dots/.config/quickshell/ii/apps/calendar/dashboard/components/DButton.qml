import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard

/**
 * The dashboard's pill button: icon + label, padding 0 22 0 18, radius full.
 * variant: "filled" (p) · "tonal" (sc) · "dashed" (transparent, ol dashes) ·
 * "custom" (bg/fg given). Hover 1.02 and press 0.95 come from RippleButton.
 */
RippleButton {
    id: root

    property string variant: "tonal"
    property string symbol: ""
    property string label: ""
    property real iconFill: 0
    property real fontSize: DashboardStyle.bodySize
    property real iconSize: 20
    property bool constrainLabel: false
    property color bg: "transparent"
    property color fg: DashboardStyle.tx
    property bool destructive: false
    property color dashedColor: DashboardStyle.sub
    property real leftPad: root.label.length > 0 ? 18 : 0
    property real rightPad: root.label.length > 0 ? 22 : 0

    readonly property color baseColor: root.variant === "filled" ? DashboardStyle.p
        : root.variant === "tonal" ? DashboardStyle.sc
        : root.variant === "dashed" ? "transparent" : root.bg
    readonly property color contentColor: root.destructive ? DashboardStyle.er
        : root.variant === "filled" ? DashboardStyle.onp
        : root.variant === "tonal" ? DashboardStyle.onsc
        : root.variant === "dashed" ? root.dashedColor : root.fg

    implicitHeight: DashboardStyle.controlHeight
    implicitWidth: row.implicitWidth + root.leftPad + root.rightPad
    buttonRadius: height / 2
    colBackground: root.baseColor
    colBackgroundHover: DashboardStyle.state(root.baseColor.a > 0 ? root.baseColor : DashboardStyle.tint(root.contentColor, 0), root.contentColor, true, false)
    colBackgroundToggled: root.baseColor
    colRipple: DashboardStyle.tint(root.contentColor, 16)
    Accessible.name: root.label

    DashedBorder {
        anchors.fill: parent
        visible: root.variant === "dashed" || (root.destructive && root.variant !== "filled")
        radius: root.buttonRadius
        borderWidth: 1.5
        color: root.destructive ? DashboardStyle.er : DashboardStyle.ol
    }

    // The content lays itself out over the whole control (Button pads 8 px by default).
    padding: 0
    contentItem: Item {
        Row {
            id: row
            // Centred; the 18/22 padding only shifts it when the button hugs its content.
            x: root.label.length > 0 ? Math.max(root.leftPad, (parent.width - width + root.leftPad - root.rightPad) / 2) : (parent.width - width) / 2
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8

            MaterialSymbol {
                anchors.verticalCenter: parent.verticalCenter
                visible: root.symbol.length > 0
                text: root.symbol
                iconSize: root.iconSize
                fill: root.iconFill
                color: root.contentColor
            }

            DText {
                anchors.verticalCenter: parent.verticalCenter
                visible: root.label.length > 0
                text: root.label
                size: root.fontSize
                weight: DashboardStyle.weightSemi
                color: root.contentColor
                width: root.constrainLabel ? Math.max(0, Math.min(implicitWidth, root.width - root.leftPad - root.rightPad - (root.symbol ? root.iconSize + row.spacing : 0))) : implicitWidth
                elide: root.constrainLabel ? Text.ElideRight : Text.ElideNone
            }
        }
    }
}
