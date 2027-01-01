import QtQuick
import QtQuick.Effects
import Quickshell.Widgets
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.monitor
import qs.monitor.components

/// The floating bar: five places and the settings, translucent with its own frosted backdrop blur.
Row {
    id: root
    property real room: 1200
    property Item backdrop: null
    readonly property bool narrow: root.room < 860
    readonly property var tabs: [
        { id: "home", icon: "home", name: Translation.tr("Home") },
        { id: "screen", icon: "smart_display", name: Translation.tr("Screen & apps") },
        { id: "camera", icon: "videocam", name: Translation.tr("Camera & mic") },
        { id: "gallery", icon: "photo_library", name: Translation.tr("Gallery") },
        { id: "people", icon: "contacts", name: Translation.tr("Contacts") }
    ]
    readonly property int index: root.tabs.findIndex(t => t.id === ToolsStore.page)
    readonly property real tabGap: root.narrow ? 2 : 4
    readonly property real tabWidth: root.room <= 520 ? Math.max(44, (root.room - 104) / 5) : root.narrow ? 64 : 154
    readonly property color pillBase: MonitorStyle.m3.m3surfaceContainerHigh
    readonly property color pillTint: Qt.rgba(pillBase.r, pillBase.g, pillBase.b, 0.42)
    readonly property int alerts: ToolsStore.connected ? PhoneLink.notifs.groups.reduce((n, g) => n + g.items.length, 0) : 0
    function live(id: string): bool {
        return ToolsStore.connected && (id === "screen" ? ToolsStore.mirrorState === "live" || PhoneLink.apps.running.length > 0
            : id === "camera" ? ToolsStore.cameraOn || ToolsStore.micOn : false);
    }
    spacing: 10

    component GlassBackdrop: Item {
        id: glass
        property real offsetX: 0
        anchors.fill: parent
        // Opaque surface base blocks the sharp content underneath when shellTransparent is on,
        // so only the blurred copy is visible inside the pill.
        Rectangle {
            anchors.fill: parent
            color: root.pillBase
        }
        ShaderEffectSource {
            id: cap
            anchors.fill: parent
            sourceItem: root.backdrop
            sourceRect: Qt.rect(root.x + glass.offsetX, root.y, glass.width, glass.height)
            textureSize: Qt.size(Math.max(16, Math.round(glass.width / 2.5)), Math.max(16, Math.round(glass.height / 2.5)))
            smooth: true
            visible: false
        }
        MultiEffect {
            anchors.fill: parent
            visible: root.backdrop !== null && GraphicsInfo.api !== GraphicsInfo.Software
            source: cap
            autoPaddingEnabled: false
            blurEnabled: true
            blurMax: 64
            blurMultiplier: 1.0
            blur: 1.0
            saturation: 0.35
            opacity: 0.65
        }
        Rectangle {
            anchors.fill: parent
            color: root.pillTint
        }
    }

    ClippingRectangle {
        id: pill
        width: root.tabWidth * root.tabs.length + root.tabGap * (root.tabs.length - 1) + 16
        height: 68
        radius: 34
        color: "transparent"
        contentUnderBorder: true
        Accessible.role: Accessible.PageTabList

        GlassBackdrop { offsetX: pill.x }

        Rectangle {
            x: 8 + Math.max(0, root.index) * (root.tabWidth + root.tabGap)
            y: 8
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
            x: 8
            y: 8
            spacing: root.tabGap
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
    ClippingRectangle {
        id: gearWrap
        readonly property bool here: ToolsStore.page === "settings"
        width: 68
        height: 68
        radius: here ? 22 : 34
        color: "transparent"
        contentUnderBorder: true
        Behavior on radius { enabled: !MonitorStyle.still; NumberAnimation { duration: MonitorStyle.fast; easing.type: Easing.OutCubic } }

        GlassBackdrop {
            visible: !gearWrap.here
            offsetX: gearWrap.x
        }
        DynCard {
            id: gear
            anchors.fill: parent
            radii: gearWrap.radius
            base: gearWrap.here ? MonitorStyle.p : "transparent"
            color: gearWrap.here ? MonitorStyle.p : gear.hovered ? MonitorStyle.alpha(MonitorStyle.tx, 0.08) : "transparent"
            clickable: true
            label: Translation.tr("Settings")
            onClicked: ToolsStore.go("settings")
            MaterialSymbol {
                anchors.centerIn: parent
                text: "settings"
                iconSize: 24
                fill: gearWrap.here ? 1 : 0
                color: gearWrap.here ? MonitorStyle.onp : MonitorStyle.tx
                rotation: gearWrap.here ? 60 : 0
                Behavior on rotation { enabled: !MonitorStyle.still; NumberAnimation { duration: MonitorStyle.spatial; easing.type: Easing.OutBack; easing.overshoot: 1.2 } }
            }
            Tip {
                text: gear.label
                shown: gear.hovered
            }
        }
    }
}
