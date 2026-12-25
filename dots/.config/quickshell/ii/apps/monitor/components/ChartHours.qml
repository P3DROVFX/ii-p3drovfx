import QtQuick
import qs.services
import qs.monitor
import qs.monitor.components

/// 24-hour battery chart: recorded past, current hour, and projected remaining charge.
Item {
    id: root
    property var part: null

    readonly property var hours: {
        MonitorData.beat;
        if (!root.visible || !root.part || root.part.kind !== "bat" || !MonitorData.machine)
            return [];
        return MonitorDevices.batteryHours(root.part);
    }
    readonly property var words: {
        MonitorData.beat;
        if (!root.visible || !root.part || root.part.kind !== "bat" || !MonitorData.machine)
            return ({ title: "", text: "" });
        return MonitorDevices.batteryWords(root.part);
    }
    readonly property real pct: {
        MonitorData.beat;
        return (root.part?.accessory ? root.part.percent : MonitorDevices.now(root.part)?.percent) ?? 0;
    }

    ChartHead {
        id: head
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.leftMargin: 36
        anchors.rightMargin: 36
        anchors.topMargin: 32
        number: MonitorFormat.f0(root.pct)
        unit: "%"
        word: root.words.title ?? ""
        sub: root.words.text ?? ""
    }

    Item {
        id: bars
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.leftMargin: 32
        anchors.rightMargin: 32
        anchors.bottomMargin: 16
        height: 200

        readonly property int count: 24
        readonly property real gap: 6
        readonly property real colW: (bars.width - bars.gap * (bars.count - 1)) / bars.count
        readonly property real trackH: bars.height - 16 - 8

        Repeater {
            model: bars.count
            Item {
                id: col
                required property int index
                readonly property var entry: root.hours[index] ?? ({ hour: index, value: null, when: "past" })
                readonly property bool isNow: col.entry.when === "now"
                readonly property bool isNext: col.entry.when === "next"
                readonly property real val: col.entry.value === null || col.entry.value === undefined ? -1 : col.entry.value
                readonly property bool hasVal: col.val > 0
                readonly property string label: col.isNow ? Translation.tr("now") : (index % 6 === 0 || index === 23) ? String(index).padStart(2, "0") + "h" : ""

                x: index * (bars.colW + bars.gap)
                width: Math.max(1, bars.colW)
                height: bars.height

                Rectangle {
                    id: track
                    width: parent.width
                    height: bars.trackH
                    radius: 14
                    color: col.isNext ? MonitorStyle.l2 : MonitorStyle.hst

                    Rectangle {
                        visible: col.hasVal
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        height: Math.max(22, Math.min(1, col.val / 100) * track.height)
                        radius: 14
                        color: col.isNow ? MonitorStyle.p : col.isNext ? MonitorStyle.mix(MonitorStyle.t, MonitorStyle.l1, 0.34) : MonitorStyle.t

                        Behavior on height {
                            enabled: !MonitorStyle.still
                            NumberAnimation {
                                duration: 500
                                easing.type: Easing.OutBack
                                easing.overshoot: 1.2
                            }
                        }
                    }
                }

                MText {
                    anchors.bottom: parent.bottom
                    anchors.horizontalCenter: parent.horizontalCenter
                    height: 16
                    text: col.label
                    size: 13
                    leading: 16
                    axes: col.isNow ? MonitorStyle.axesValue : MonitorStyle.axesStrong
                    color: col.isNow ? MonitorStyle.tx : MonitorStyle.sub
                }
            }
        }
    }
}
