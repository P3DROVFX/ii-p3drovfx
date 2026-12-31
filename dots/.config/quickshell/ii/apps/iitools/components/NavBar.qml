import QtQuick
import QtQuick.Effects
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.monitor
import qs.monitor.components

/// The floating bar: five places and the settings, like the gallery's.
Row {
    id: root
    property real room: 1200
    readonly property bool narrow: root.room < 860
    readonly property var tabs: [
        { id: "home", icon: "home", name: Translation.tr("Home") },
        { id: "screen", icon: "smart_display", name: Translation.tr("Screen and apps") },
        { id: "camera", icon: "videocam", name: Translation.tr("Camera and mic") },
        { id: "gallery", icon: "photo_library", name: Translation.tr("Gallery") },
        { id: "people", icon: "contacts", name: Translation.tr("Contacts") }
    ]
    readonly property int index: root.tabs.findIndex(t => t.id === ToolsStore.page)
    readonly property real tabWidth: root.room <= 520 ? Math.max(44, (root.room - 96) / 5) : root.narrow ? 64 : 148
    readonly property int alerts: ToolsStore.connected ? PhoneLink.notifs.groups.reduce((n, g) => n + g.items.length, 0) : 0
    function live(id: string): bool {
        return ToolsStore.connected && (id === "screen" ? ToolsStore.mirrorState === "live" || PhoneLink.apps.running.length > 0
            : id === "camera" ? ToolsStore.cameraOn || ToolsStore.micOn : false);
    }
    spacing: 8

    component Shade: RectangularShadow {
        z: -1
        anchors.fill: parent
        offset.y: 6
        blur: 20
        spread: -6
        color: Qt.rgba(0, 0, 0, 0.34)
    }

    Rectangle {
        width: root.tabWidth * root.tabs.length + 14
        height: 66
        radius: 33
        color: MonitorStyle.hi
        Shade { radius: 33 }
        Accessible.role: Accessible.PageTabList

        Rectangle {
            x: 7 + Math.max(0, root.index) * root.tabWidth
            y: 7
            width: root.tabWidth
            height: 52
            radius: 26
            color: MonitorStyle.p
            opacity: root.index < 0 ? 0 : 1
            scale: root.index < 0 ? 0.7 : 1
            Behavior on x { enabled: !MonitorStyle.still; NumberAnimation { duration: 2 * MonitorStyle.fast; easing.type: Easing.OutBack; easing.overshoot: 1.1 } }
            Behavior on opacity { enabled: !MonitorStyle.still; NumberAnimation { duration: MonitorStyle.fast } }
            Behavior on scale { enabled: !MonitorStyle.still; NumberAnimation { duration: MonitorStyle.fast } }
        }
        Row {
            x: 7
            y: 7
            Repeater {
                model: root.tabs
                DynCard {
                    id: tab
                    required property var modelData
                    required property int index
                    readonly property bool here: tab.index === root.index
                    readonly property color ink: tab.here ? MonitorStyle.onp : tab.hovered ? MonitorStyle.tx : MonitorStyle.sub
                    width: root.tabWidth
                    height: 52
                    radii: 26
                    base: "transparent"
                    color: tab.hovered && !tab.here ? MonitorStyle.alpha(MonitorStyle.tx, 0.08) : "transparent"
                    clickable: true
                    label: tab.modelData.name
                    Accessible.role: Accessible.PageTab
                    onClicked: ToolsStore.go(tab.modelData.id)
                    Row {
                        anchors.centerIn: parent
                        spacing: 7
                        MaterialSymbol {
                            anchors.verticalCenter: parent.verticalCenter
                            text: tab.modelData.icon
                            iconSize: 20
                            fill: tab.here ? 1 : 0
                            color: tab.ink
                            Rectangle {
                                visible: root.live(tab.modelData.id)
                                x: parent.width - 6
                                y: -3
                                width: 9
                                height: 9
                                radius: 5
                                color: tab.here ? MonitorStyle.onp : MonitorStyle.p
                            }
                        }
                        MText {
                            visible: !root.narrow
                            anchors.verticalCenter: parent.verticalCenter
                            text: tab.modelData.name
                            axes: tab.here ? MonitorStyle.axesValue : MonitorStyle.axesText
                            color: tab.ink
                        }
                        Rectangle {
                            visible: !root.narrow && tab.modelData.id === "home" && root.alerts > 0
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(20, count.implicitWidth + 12)
                            height: 20
                            radius: 10
                            color: tab.here ? MonitorStyle.onp : MonitorStyle.t
                            MText {
                                id: count
                                anchors.centerIn: parent
                                text: root.alerts
                                size: 11
                                axes: MonitorStyle.axesValue
                                color: tab.here ? MonitorStyle.p : MonitorStyle.ont
                            }
                        }
                    }
                    Tip {
                        text: tab.modelData.name
                        shown: tab.hovered && root.narrow
                    }
                }
            }
        }
    }
    DynCard {
        id: gear
        readonly property bool here: ToolsStore.page === "settings"
        width: 66
        height: 66
        radii: gear.here ? 22 : 33
        base: gear.here ? MonitorStyle.p : MonitorStyle.hi
        clickable: true
        label: Translation.tr("Settings")
        onClicked: ToolsStore.go("settings")
        Shade { radius: gear.topLeftRadius }
        MaterialSymbol {
            anchors.centerIn: parent
            text: "settings"
            iconSize: 24
            fill: gear.here ? 1 : 0
            color: gear.here ? MonitorStyle.onp : MonitorStyle.tx
        }
        Tip {
            text: gear.label
            shown: gear.hovered
        }
    }
}
