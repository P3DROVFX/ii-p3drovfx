import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.monitor

/// One row of the services, startup or users list.
DynCard {
    id: root
    property string title: ""
    property string subtitle: ""
    property string icon: ""
    property string image: "" // a program's own icon, instead of the symbol
    property string shape: MonitorStyle.shapes.circle
    property color badgeColor: MonitorStyle.sc
    property color badgeIconColor: MonitorStyle.onsc
    property color subtitleColor: MonitorStyle.sub
    property string valueText: ""
    property bool bad: false

    property bool hasAction: false
    property string actionIcon: ""
    property string actionLabel: ""
    property bool confirming: false
    property string confirmText: ""
    property string confirmLabel: root.confirmText
    signal actionClicked

    property bool hasSwitch: false
    property bool checked: false
    property string switchLabel: ""
    signal switched(bool on)

    base: root.bad ? MonitorStyle.erc : MonitorStyle.l1
    clickable: false
    label: root.title

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 14
        spacing: 14

        ProgramIcon {
            Layout.preferredWidth: 44
            Layout.preferredHeight: 44
            Layout.fillWidth: false
            Layout.fillHeight: false
            who: ({ image: root.image, icon: root.icon, shape: root.shape })
            badge: true
            badgeSize: 44
            size: 36
            symbolSize: 22
            badgeColor: root.badgeColor
            color: root.badgeIconColor
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: false
            spacing: 1

            MText {
                Layout.fillWidth: true
                text: root.title
                size: 17
                leading: 22
                axes: MonitorStyle.axesStrong
                color: MonitorStyle.tx
            }
            MText {
                Layout.fillWidth: true
                text: root.subtitle
                size: 14
                leading: 18
                axes: MonitorStyle.axesText
                color: root.subtitleColor
            }
        }

        MText {
            visible: root.valueText.length > 0
            Layout.fillWidth: false
            Layout.rightMargin: 8
            text: root.valueText
            size: 15
            axes: MonitorStyle.axesStrong
            color: MonitorStyle.tx
            tabular: true
        }

        IconButton {
            visible: root.hasAction && !root.confirming
            Layout.preferredWidth: 44
            Layout.preferredHeight: 44
            Layout.fillWidth: false
            Layout.fillHeight: false
            icon: root.actionIcon
            iconColor: MonitorStyle.tx
            base: "transparent"
            label: root.actionLabel
            onClicked: root.actionClicked()
        }

        DynCard {
            visible: root.hasAction && root.confirming
            Layout.preferredWidth: confirmRow.implicitWidth + 28
            Layout.preferredHeight: 44
            Layout.fillWidth: false
            Layout.fillHeight: false
            radii: pressed ? 14 : 22
            base: MonitorStyle.erc
            clickable: true
            label: root.confirmLabel
            onClicked: root.actionClicked()

            RowLayout {
                id: confirmRow
                anchors.centerIn: parent
                spacing: 8

                MaterialSymbol {
                    text: root.actionIcon
                    iconSize: 20
                    color: MonitorStyle.tx
                }
                MText {
                    text: root.confirmText
                    size: 14
                    axes: MonitorStyle.axesStrong
                    color: MonitorStyle.tx
                }
            }
        }

        ToggleSwitch {
            visible: root.hasSwitch
            Layout.preferredWidth: 52
            Layout.preferredHeight: 44
            Layout.fillWidth: false
            Layout.fillHeight: false
            checked: root.checked
            label: root.switchLabel
            onToggled: on => root.switched(on)
        }
    }
}
