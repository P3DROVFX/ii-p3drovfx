import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard

/**
 * Tinted label pill (height 32, radius 16, icon 17, 13/600): the hero chips,
 * link chips on a surface, "Ctrl K"-style badges. Clickable when `interactive`.
 */
RippleButton {
    id: root

    property string symbol: ""
    property string label: ""
    property color bg: DashboardStyle.tint(DashboardStyle.onpc, 18)
    property color fg: DashboardStyle.onpc
    property real pillHeight: DashboardStyle.pillHeight
    property real iconSize: 17
    property real fontSize: DashboardStyle.metaSize
    property int fontWeight: DashboardStyle.weightSemi
    property bool interactive: false
    property bool struck: false
    property real maxLabelWidth: 260

    implicitHeight: root.pillHeight
    implicitWidth: row.implicitWidth + (root.symbol.length > 0 ? 9 : 12) + 12
    buttonRadius: root.pillHeight / 2
    enabled: true
    hoverEnabled: root.interactive
    rippleEnabled: root.interactive
    scaleBehaviorEnabled: root.interactive
    pointingHandCursor: root.interactive
    colBackground: root.bg
    colBackgroundHover: root.interactive ? Qt.tint(root.bg, DashboardStyle.tint(root.fg, 8)) : root.bg
    colRipple: DashboardStyle.tint(root.fg, 16)
    Accessible.name: root.label

    // The content lays itself out over the whole control (Button pads 8 px by default).
    padding: 0
    contentItem: Item {
        Row {
            id: row
            x: root.symbol.length > 0 ? 9 : 12
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6

            MaterialSymbol {
                anchors.verticalCenter: parent.verticalCenter
                visible: root.symbol.length > 0
                text: root.symbol
                iconSize: root.iconSize
                color: root.fg
            }

            DText {
                anchors.verticalCenter: parent.verticalCenter
                text: root.label
                size: root.fontSize
                weight: root.fontWeight
                color: root.fg
                font.strikeout: root.struck
                width: Math.min(implicitWidth, root.maxLabelWidth)
            }
        }
    }
}
