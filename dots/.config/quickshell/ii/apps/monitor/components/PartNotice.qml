import QtQuick
import QtQuick.Layouts
import qs.monitor
import qs.services

/**
 * The state panel shown instead of a chart when a part cannot be measured: sleeping GPU, driver
 * without readings, disconnected network, or unplugged cable.
 */
DynCard {
    id: root
    property var part: null
    readonly property var info: {
        MonitorData.beat;
        return root.part ? MonitorDevices.notice(root.part) : null;
    }

    visible: root.info !== null
    base: MonitorStyle.l1
    radii: MonitorStyle.radiusCard
    Accessible.name: Translation.tr("State")

    RowLayout {
        anchors.fill: parent
        anchors.topMargin: 36
        anchors.bottomMargin: 36
        anchors.leftMargin: 44
        anchors.rightMargin: 56
        spacing: 40

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: false
            Layout.maximumWidth: 640
            Layout.alignment: Qt.AlignVCenter
            spacing: 0

            MText {
                Layout.fillWidth: true
                text: root.info?.title ?? ""
                size: 62
                leading: Math.round(62 * 0.94)
                axes: MonitorStyle.axesWide
                color: MonitorStyle.tx
                wrapMode: Text.WordWrap
                font.letterSpacing: 62 * -0.03
            }
            MText {
                Layout.fillWidth: true
                Layout.topMargin: 22
                text: root.info?.text ?? ""
                size: 20
                leading: 29
                axes: MonitorStyle.axesText
                color: MonitorStyle.sub
                wrapMode: Text.WordWrap
            }
            DynCard {
                visible: !!(root.info?.networks)
                Layout.topMargin: 28
                implicitHeight: 56
                implicitWidth: btnLabel.implicitWidth + 52
                base: MonitorStyle.p
                radii: 28
                clickable: true
                label: Translation.tr("Choose a network")
                onClicked: MonitorStore.openNetworks()

                MText {
                    id: btnLabel
                    anchors.centerIn: parent
                    text: Translation.tr("Choose a network")
                    size: 17
                    axes: MonitorStyle.axesStrong
                    color: MonitorStyle.onp
                }
            }
        }

        Item { Layout.fillWidth: true }

        ShapeBadge {
            Layout.fillWidth: false
            Layout.fillHeight: false
            Layout.alignment: Qt.AlignVCenter
            size: 230
            iconSize: 96
            shape: MonitorStyle.shapes[root.info?.shape ?? "circle"] ?? MonitorStyle.shapes.circle
            icon: root.info?.icon ?? ""
            color: MonitorStyle.sc
            iconColor: MonitorStyle.onsc
            filled: true
        }
    }
}
