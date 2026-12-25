pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.monitor

/// Last 7 days of network traffic with total at the top.
Rectangle {
    id: root
    property var part: null

    readonly property var days: {
        MonitorData.beat;
        return MonitorDevices.week(root.part);
    }
    readonly property real totalBytes: {
        let s = 0;
        for (let i = 0; i < root.days.length; i++)
            s += root.days[i].bytes || 0;
        return s;
    }
    readonly property real totalGb: root.totalBytes / 1e9
    readonly property var total: root.totalBytes > 0 ? MonitorFormat.space(root.totalBytes).split(" ") : [MonitorFormat.dash]
    readonly property real maxBytes: {
        let m = 0;
        for (let i = 0; i < root.days.length; i++)
            if ((root.days[i].bytes || 0) > m)
                m = root.days[i].bytes || 0;
        return m > 0 ? m : 1;
    }

    implicitWidth: MonitorStyle.aside
    implicitHeight: 292
    radius: 28
    color: MonitorStyle.l1

    ColumnLayout {
        anchors.fill: parent
        anchors.topMargin: 24
        anchors.leftMargin: 18
        anchors.rightMargin: 18
        anchors.bottomMargin: 16
        spacing: 0

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: false
            Layout.leftMargin: 4
            Layout.rightMargin: 4
            spacing: 8

            MLine {
                Layout.alignment: Qt.AlignBottom
                text: root.total[0]
                unit: root.total[1] ?? ""
                size: root.totalGb >= 100 ? 60 : 72
                unitSize: 28
                unitGap: 6
            }

            Item { Layout.fillWidth: true }

            MText {
                Layout.alignment: Qt.AlignBottom
                text: Translation.tr("in the last\n7 days")
                size: 20
                leading: 21
                axes: MonitorStyle.axesWide
                font.letterSpacing: 20 * -0.03
                horizontalAlignment: Text.AlignRight
            }
        }

        Item { Layout.fillHeight: true }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: false
            Layout.preferredHeight: 148
            spacing: 5

            Repeater {
                model: root.days.length

                ColumnLayout {
                    id: col
                    required property int index
                    readonly property var day: root.days[index] ?? ({ day: "", bytes: 0, today: false })
                    readonly property real gb: (day.bytes || 0) / 1e9
                    readonly property int barH: Math.max(26, Math.round((day.bytes || 0) / root.maxBytes * 118))

                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 7

                    Item { Layout.fillHeight: true }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: col.barH
                        radius: 14
                        color: col.day.today ? MonitorStyle.p : MonitorStyle.sc

                        Behavior on Layout.preferredHeight {
                            enabled: !MonitorStyle.still
                            NumberAnimation { duration: MonitorStyle.spatial; easing.type: Easing.OutBack; easing.overshoot: 1.2 }
                        }

                        MText {
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.top: parent.top
                            anchors.topMargin: 9
                            text: col.day.bytes === null ? "" : col.gb < 1 ? "<1" : MonitorFormat.f0(col.gb)
                            size: 14
                            axes: MonitorStyle.axesValue
                            color: col.day.today ? MonitorStyle.onp : MonitorStyle.onsc
                        }
                    }

                    MText {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: col.day.day ?? ""
                        size: 13
                        axes: col.day.today ? MonitorStyle.axesValue : MonitorStyle.axesText
                        color: col.day.today ? MonitorStyle.tx : MonitorStyle.sub
                    }
                }
            }
        }
    }
}
