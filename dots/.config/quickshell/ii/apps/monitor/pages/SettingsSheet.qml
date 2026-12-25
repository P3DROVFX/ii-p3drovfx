import QtQuick
import QtQuick.Layouts
import qs.services
import qs.monitor
import qs.monitor.components

/// Settings side sheet: update speed, temperature unit, heavy-CPU alert, close confirmation.
SideSheet {
    id: root
    shape: MonitorStyle.shapes.cookie9
    icon: "settings"
    title: Translation.tr("Monitor settings")
    subtitle: Translation.tr("Only for this app")

    readonly property var speedModel: [
        { id: 500, label: Translation.tr("0.5 s") },
        { id: 1000, label: Translation.tr("1 s") },
        { id: 3000, label: Translation.tr("3 s") }
    ]
    readonly property var unitModel: [
        { id: false, label: Translation.tr("Celsius") },
        { id: true, label: Translation.tr("Fahrenheit") }
    ]

    MText {
        Layout.topMargin: 26
        Layout.bottomMargin: 8
        Layout.leftMargin: 6
        text: Translation.tr("Refresh every")
        size: 14
        axes: MonitorStyle.axesStrong
        color: MonitorStyle.tx
    }

    Segments {
        Layout.fillWidth: true
        Layout.fillHeight: false
        fill: true
        model: root.speedModel
        current: MonitorStore.settings.interval
        onPicked: id => MonitorStore.settings.interval = id
    }

    MText {
        Layout.topMargin: 24
        Layout.bottomMargin: 8
        Layout.leftMargin: 6
        text: Translation.tr("Temperature in")
        size: 14
        axes: MonitorStyle.axesStrong
        color: MonitorStyle.tx
    }

    Segments {
        Layout.fillWidth: true
        Layout.fillHeight: false
        fill: true
        model: root.unitModel
        current: MonitorStore.settings.fahrenheit
        onPicked: id => MonitorStore.settings.fahrenheit = id
    }

    ColumnLayout {
        Layout.fillWidth: true
        Layout.fillHeight: false
        Layout.topMargin: 28
        spacing: 6

        component SwitchRow: DynCard {
            id: sw
            property bool checked: false
            property string heading: ""
            property string detail: ""
            signal toggled

            Layout.fillWidth: true
            Layout.fillHeight: false
            Layout.minimumHeight: 72
            implicitHeight: Math.max(72, swRow.implicitHeight + 20)
            radii: sw.checked ? 23 : 12
            base: sw.checked ? MonitorStyle.sc : MonitorStyle.hst
            clickable: true
            label: sw.heading
            onClicked: sw.toggled()

            RowLayout {
                id: swRow
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                anchors.topMargin: 10
                anchors.bottomMargin: 10
                spacing: 14

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: false
                    spacing: 2

                    MText {
                        Layout.fillWidth: true
                        text: sw.heading
                        size: 16
                        leading: 21
                        axes: MonitorStyle.axesStrong
                        color: sw.checked ? MonitorStyle.onsc : MonitorStyle.tx
                    }
                    MText {
                        Layout.fillWidth: true
                        text: sw.detail
                        size: 14
                        leading: 18
                        axes: MonitorStyle.axesText
                        wrapMode: Text.WordWrap
                        color: sw.checked ? MonitorStyle.onsc : MonitorStyle.tx
                    }
                }

                Rectangle {
                    Layout.fillWidth: false
                    Layout.preferredWidth: 52
                    Layout.preferredHeight: 32
                    radius: 16
                    color: sw.checked ? MonitorStyle.onsc : MonitorStyle.l1

                    Behavior on color { enabled: !MonitorStyle.still; ColorAnimation { duration: MonitorStyle.fast } }

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: sw.checked ? 24 : 16
                        height: sw.checked ? 24 : 16
                        x: sw.checked ? 24 : 8
                        radius: width / 2
                        color: sw.checked ? MonitorStyle.sc : MonitorStyle.sub

                        Behavior on x { enabled: !MonitorStyle.still; NumberAnimation { duration: MonitorStyle.fast; easing.type: Easing.OutBack; easing.overshoot: 1.2 } }
                        Behavior on width { enabled: !MonitorStyle.still; NumberAnimation { duration: MonitorStyle.fast } }
                        Behavior on height { enabled: !MonitorStyle.still; NumberAnimation { duration: MonitorStyle.fast } }
                        Behavior on color { enabled: !MonitorStyle.still; ColorAnimation { duration: MonitorStyle.fast } }
                    }
                }
            }
        }

        SwitchRow {
            checked: MonitorStore.settings.alert
            heading: Translation.tr("Warn when it is heavy")
            detail: Translation.tr("CPU above 90% for 1 minute")
            onToggled: MonitorStore.settings.alert = !MonitorStore.settings.alert
        }

        SwitchRow {
            checked: MonitorStore.settings.confirm
            heading: Translation.tr("Confirm when closing")
            detail: Translation.tr("Asks before closing a process")
            onToggled: MonitorStore.settings.confirm = !MonitorStore.settings.confirm
        }
    }

    footer: [
        DynCard {
            Layout.fillWidth: true
            Layout.fillHeight: false
            Layout.preferredHeight: 52
            radii: pressed ? 14 : 26
            base: MonitorStyle.p
            clickable: true
            label: Translation.tr("Ready")
            onClicked: MonitorStore.closeSheet()

            MText {
                anchors.centerIn: parent
                text: Translation.tr("Ready")
                size: 15
                axes: MonitorStyle.axesStrong
                color: MonitorStyle.onp
            }
        }
    ]
}
