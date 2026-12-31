import QtQuick
import QtQuick.Effects
import Quickshell
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.monitor
import qs.monitor.components

/// What the phone's lock screen would show: the time, what is live and who wrote. Sizes follow
/// the drawing (`unit` is a hundredth of its height).
Item {
    id: root
    property real unit: 4.8
    readonly property var live: PhoneLink.notifs.lives[0] ?? null
    readonly property var apps: PhoneLink.notifs.groups.slice(0, 4)

    SystemClock { id: now; precision: SystemClock.Minutes }
    component Digits: MText {
        anchors.horizontalCenter: parent.horizontalCenter
        size: 18.5 * root.unit
        leading: 15.4 * root.unit
        axes: MonitorStyle.axesDigits
        color: "white"
    }
    Column {
        width: parent.width
        y: 9 * root.unit
        MText {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(implicitWidth, parent.width - 4 * root.unit)
            text: now.date.toLocaleDateString(Qt.locale(Translation.languageCode), Translation.tr("ddd, MMM d"))
            size: 3.4 * root.unit
            leading: 4.4 * root.unit
            axes: MonitorStyle.axesStrong
            color: "white"
        }
        Item { width: 1; height: 2 * root.unit }
        Digits { text: Qt.formatDateTime(now.date, "hh") }
        Digits { text: Qt.formatDateTime(now.date, "mm") }
    }
    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        width: parent.width * 0.86
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 5.4 * root.unit
        spacing: 2.2 * root.unit
        Rectangle {
            visible: root.live !== null
            width: parent.width
            height: 11 * root.unit
            radius: height / 2
            color: Qt.rgba(0.08, 0.05, 0.13, 0.62)
            Rectangle {
                id: dot
                x: 1.6 * root.unit
                anchors.verticalCenter: parent.verticalCenter
                width: 7.8 * root.unit
                height: width
                radius: width / 2
                color: "white"
                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "bolt"
                    iconSize: 4.6 * root.unit
                    fill: 1
                    color: "#2a1a45"
                }
            }
            Column {
                anchors {
                    left: dot.right; leftMargin: 2 * root.unit
                    right: parent.right; rightMargin: 4 * root.unit
                    verticalCenter: parent.verticalCenter
                }
                spacing: root.unit
                MText {
                    width: parent.width
                    text: root.live?.chipValue || root.live?.status || ""
                    size: 3.5 * root.unit
                    leading: 4 * root.unit
                    axes: MonitorStyle.axesStrong
                    color: "white"
                }
                Rectangle {
                    visible: (root.live?.progress ?? -1) >= 0
                    width: parent.width
                    height: root.unit
                    radius: height / 2
                    color: Qt.rgba(1, 1, 1, 0.3)
                    Rectangle {
                        width: parent.width * Math.min(1, root.live?.progress ?? 0)
                        height: parent.height
                        radius: parent.radius
                        color: "white"
                    }
                }
            }
        }
        Row {
            visible: root.apps.length > 0
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 2.2 * root.unit
            Repeater {
                model: root.apps
                AppIcon {
                    required property var modelData
                    source: modelData.icon
                    size: 4.6 * root.unit
                    cut: false
                }
            }
        }
    }
}
