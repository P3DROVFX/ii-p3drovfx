import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard

/**
 * Filter chip of the design: dashed ol outline when off; sc with a check and
 * a primary count badge when on. Radius 14, padding 0 14.
 */
RippleButton {
    id: root

    property string label: ""
    property string symbol: ""
    property string count: ""
    property bool selected: false
    property real chipHeight: DashboardStyle.controlHeight
    property real fontSize: DashboardStyle.bodySize

    readonly property color fg: root.selected ? DashboardStyle.onsc : DashboardStyle.sub

    implicitHeight: root.chipHeight
    implicitWidth: row.implicitWidth + 28
    buttonRadius: DashboardStyle.radiusChip
    toggled: root.selected
    colBackground: "transparent"
    colBackgroundHover: DashboardStyle.tint(DashboardStyle.tx, 6)
    colBackgroundToggled: DashboardStyle.sc
    colBackgroundToggledHover: DashboardStyle.scHover
    colRipple: DashboardStyle.tint(DashboardStyle.tx, 12)
    colRippleToggled: DashboardStyle.scActive
    Accessible.role: Accessible.CheckBox
    Accessible.checkable: true
    Accessible.checked: root.selected
    Accessible.name: root.label

    DashedBorder {
        anchors.fill: parent
        visible: !root.selected
        radius: root.buttonRadius
        borderWidth: 1.5
        color: DashboardStyle.ol
    }

    // The content lays itself out over the whole control (Button pads 8 px by default).
    padding: 0
    contentItem: Item {
        Row {
            id: row
            anchors.centerIn: parent
            spacing: 8

            MaterialSymbol {
                anchors.verticalCenter: parent.verticalCenter
                visible: root.selected || root.symbol.length > 0
                text: root.selected ? "check" : root.symbol
                iconSize: 18
                color: root.fg
            }

            DText {
                anchors.verticalCenter: parent.verticalCenter
                text: root.label
                size: root.fontSize
                weight: DashboardStyle.weightMedium
                color: root.fg
                elide: Text.ElideNone
            }

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                visible: root.count.length > 0
                implicitHeight: 22
                implicitWidth: Math.max(22, countText.implicitWidth + 12)
                radius: 11
                color: root.selected ? DashboardStyle.p : DashboardStyle.hst

                DText {
                    id: countText
                    anchors.centerIn: parent
                    text: root.count
                    size: DashboardStyle.smallSize
                    weight: DashboardStyle.weightBold
                    color: root.selected ? DashboardStyle.onp : DashboardStyle.sub
                    elide: Text.ElideNone
                }
            }
        }
    }
}
