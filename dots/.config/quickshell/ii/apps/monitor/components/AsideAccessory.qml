pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.monitor
import "../MonitorShapes.js" as Shapes

/// A Bluetooth accessory over time: hours of use in the last seven days, and what each past charge gave.
Item {
    id: root
    property var part: null

    readonly property var record: MonitorDevices.record(root.part)
    readonly property bool audio: root.record?.icon?.startsWith("audio-") ?? false
    /// Seconds of use a day, oldest first: of sound where there is any, else of being connected.
    readonly property var days: (root.record?.days ?? []).map(d => root.audio ? d[0] : d[1])
    readonly property real total: root.days.reduce((a, b) => a + b, 0)
    readonly property real most: Math.max(3600, ...root.days) // an hour, so that minutes do not fill the bar
    // The present charge is on the card; here are the ones before it, latest first.
    readonly property var charges: (root.record?.cycles ?? []).slice(0, -1).filter(c => c.from > c.to).reverse()

    implicitWidth: MonitorStyle.aside
    implicitHeight: 676

    function short(seconds: real): string {
        return seconds < 60 ? "" : seconds < 3600 ? Math.round(seconds / 60) + "m" : (seconds < 36000 ? MonitorFormat.f1(seconds / 3600) : MonitorFormat.f0(seconds / 3600)) + "h";
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: MonitorStyle.tight

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 292
            radius: 28
            color: MonitorStyle.l1

            Item {
                anchors.fill: parent
                anchors.topMargin: 24
                anchors.bottomMargin: 16
                anchors.leftMargin: 18
                anchors.rightMargin: 18

                MLine {
                    id: sum
                    x: 4
                    text: root.total < 60 ? MonitorFormat.dash : root.total < 3600 ? String(Math.round(root.total / 60)) : root.total < 36000 ? MonitorFormat.f1(root.total / 3600) : MonitorFormat.f0(root.total / 3600)
                    unit: root.total < 60 ? "" : root.total < 3600 ? "min" : "h"
                    size: 72
                    unitSize: 28
                    unitGap: 6
                }
                MText {
                    anchors.right: parent.right
                    anchors.rightMargin: 4
                    anchors.left: sum.right
                    anchors.leftMargin: 10
                    anchors.bottom: sum.bottom
                    text: root.audio ? Translation.tr("playing in the\nlast 7 days") : Translation.tr("connected in the\nlast 7 days")
                    size: 20
                    leading: 21
                    axes: MonitorStyle.axesWide
                    font.letterSpacing: 20 * -0.03
                    horizontalAlignment: Text.AlignRight
                }

                Row {
                    id: week
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 148
                    spacing: 5

                    Repeater {
                        model: 7
                        Item {
                            id: day
                            required property int index
                            readonly property real used: root.days[day.index] ?? 0
                            readonly property bool today: day.index === 6
                            width: (week.width - 30) / 7
                            height: week.height

                            Rectangle {
                                anchors.bottom: dayName.top
                                anchors.bottomMargin: 7
                                width: parent.width
                                height: Math.max(26, Math.round(day.used / root.most * 118))
                                radius: 14
                                color: day.today ? MonitorStyle.p : MonitorStyle.sc
                                Behavior on height {
                                    enabled: !MonitorStyle.still
                                    NumberAnimation { duration: MonitorStyle.spatial; easing.type: Easing.OutBack; easing.overshoot: 1.2 }
                                }
                                MText {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    y: 6
                                    text: root.short(day.used)
                                    size: 12
                                    axes: MonitorStyle.axesValue
                                    color: day.today ? MonitorStyle.onp : MonitorStyle.onsc
                                }
                            }
                            MText {
                                id: dayName
                                anchors.bottom: parent.bottom
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: MonitorDevices.dayName(6 - day.index)
                                size: 13
                                axes: day.today ? MonitorStyle.axesValue : MonitorStyle.axesText
                                color: day.today ? MonitorStyle.tx : MonitorStyle.sub
                            }
                        }
                    }
                }
            }
        }

        MText {
            Layout.fillWidth: true
            Layout.topMargin: 23
            Layout.bottomMargin: 10
            Layout.leftMargin: 8
            text: Translation.tr("Past charges")
            size: 22
            leading: 28
            axes: MonitorStyle.axesWide
            font.letterSpacing: 22 * -0.03
        }

        Repeater {
            model: Math.min(5, root.charges.length)
            Rectangle {
                id: charge
                required property int index
                readonly property var item: root.charges[charge.index]
                readonly property var radii: Shapes.columnRadii(charge.index, Math.min(5, root.charges.length), -1, 60)
                Layout.fillWidth: true
                Layout.preferredHeight: 60
                topLeftRadius: charge.radii[0]
                topRightRadius: charge.radii[1]
                bottomRightRadius: charge.radii[2]
                bottomLeftRadius: charge.radii[3]
                color: MonitorStyle.l1

                // What the charge went from and to.
                Rectangle {
                    x: 16
                    anchors.verticalCenter: parent.verticalCenter
                    width: 8
                    height: 36
                    radius: 4
                    color: MonitorStyle.hst
                    Rectangle {
                        y: parent.height * (1 - charge.item.from / 100)
                        width: parent.width
                        height: Math.max(8, parent.height * (charge.item.from - charge.item.to) / 100)
                        radius: 4
                        color: MonitorStyle.p
                    }
                }
                Column {
                    anchors.left: parent.left
                    anchors.leftMargin: 38
                    anchors.right: chargeUse.left
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 1
                    MText {
                        width: parent.width
                        text: MonitorDevices.date(charge.item.since)
                        size: 15
                        axes: MonitorStyle.axesStrong
                    }
                    MText {
                        width: parent.width
                        text: Translation.tr("from %1% to %2%").arg(charge.item.from).arg(charge.item.to)
                        size: 13
                        color: MonitorStyle.sub
                    }
                }
                MText {
                    id: chargeUse
                    anchors.right: parent.right
                    anchors.rightMargin: 18
                    anchors.verticalCenter: parent.verticalCenter
                    text: MonitorFormat.duration(root.audio ? charge.item.played : charge.item.connected)
                    size: 15
                    axes: MonitorStyle.axesValue
                }
            }
        }

        MText {
            visible: root.charges.length === 0
            Layout.fillWidth: true
            Layout.leftMargin: 8
            Layout.rightMargin: 8
            text: Translation.tr("After the next charge, how long this one lasted shows up here.")
            size: 16
            leading: 23
            color: MonitorStyle.sub
            wrapMode: Text.WordWrap
        }

        Item { Layout.fillHeight: true }
    }
}
