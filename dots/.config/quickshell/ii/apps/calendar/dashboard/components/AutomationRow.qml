import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard

/**
 * An automation with its switch. On: sc, shape (cut) on tc. Off: hst with a
 * circle on l1. Min height 60, radius 12, padding 8 16 8 12.
 */
RippleButton {
    id: root

    property string caption: ""
    property string value: ""
    property string symbol: "bolt"
    property bool active: false
    signal switched(bool active)

    implicitHeight: Math.max(DashboardStyle.automationRowHeight, row.implicitHeight + 16)
    buttonRadius: DashboardStyle.radiusField
    colBackground: root.active ? DashboardStyle.sc : DashboardStyle.hst
    colBackgroundHover: root.active ? DashboardStyle.scHover : DashboardStyle.hstHover
    colRipple: root.active ? DashboardStyle.scActive : DashboardStyle.hstActive
    Accessible.role: Accessible.CheckBox
    Accessible.checkable: true
    Accessible.checked: root.active
    Accessible.name: root.caption + ": " + root.value
    onClicked: root.switched(!root.active)

    contentItem: RowLayout {
        id: row
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 16
        anchors.topMargin: 8
        anchors.bottomMargin: 8
        spacing: 12

        ShapeIcon {
            size: 40
            shape: root.active ? DashboardStyle.shapeActive : DashboardStyle.shapeIdle
            morphable: true
            color: root.active ? DashboardStyle.tc : DashboardStyle.l1
            symbol: root.symbol
            iconSize: 20
            fill: root.active ? 1 : 0
            iconColor: root.active ? DashboardStyle.ontc : DashboardStyle.sub
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0

            DText {
                Layout.fillWidth: true
                text: root.caption.toUpperCase()
                size: DashboardStyle.captionSize
                weight: DashboardStyle.weightBold
                tracking: 0.2
                color: root.active ? DashboardStyle.onsc : DashboardStyle.sub
            }

            DText {
                Layout.fillWidth: true
                text: root.value
                size: DashboardStyle.bodySize
                lineHeightPx: 20
                weight: DashboardStyle.weightBold
                color: root.active ? DashboardStyle.onsc : DashboardStyle.tx
                wrapMode: Text.Wrap
                elide: Text.ElideNone
            }
        }

        StyledSwitch {
            id: toggle
            checked: root.active
            focusPolicy: Qt.NoFocus
            activeColor: DashboardStyle.onsc
            activeThumbColor: DashboardStyle.sc

            // The row owns the state: the switch only shows it.
            MouseArea {
                anchors.fill: parent
                enabled: root.enabled
                cursorShape: Qt.PointingHandCursor
                onClicked: root.switched(!root.active)
            }
        }
    }
}
