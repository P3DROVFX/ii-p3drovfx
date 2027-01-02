import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import Quickshell.Wayland
import qs.services

/**
 * The gaming mode's bar: workspaces, time, volume and battery. It opens no panel and starts
 * no service, and a game in full screen covers it.
 */
PanelWindow {
    id: root

    readonly property var monitor: Hyprland.monitorFor(root.screen)
    readonly property var sink: Pipewire.defaultAudioSink
    readonly property real volume: root.sink?.audio?.volume ?? 0
    readonly property bool muted: root.sink?.audio?.muted ?? false
    readonly property var battery: UPower.displayDevice

    signal home

    anchors {
        top: true
        left: true
        right: true
    }
    implicitHeight: Math.round(44 * HubTheme.u)
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "quickshell:gamesHubBar"

    PwObjectTracker {
        objects: [root.sink]
    }

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    component Pill: Rectangle {
        default property alias content: row.data
        anchors.verticalCenter: parent.verticalCenter
        width: row.width + Math.round(32 * HubTheme.u)
        height: Math.round(36 * HubTheme.u)
        radius: height / 2
        color: HubTheme.alpha(HubTheme.m3surfaceContainerLow, 0.92)

        Row {
            id: row
            anchors.centerIn: parent
            spacing: Math.round(12 * HubTheme.u)
        }
    }

    component Text: HubLabel {
        anchors.verticalCenter: parent.verticalCenter
        font.pixelSize: Math.round(17 * HubTheme.u)
        font.weight: Font.Medium
    }

    component Icon: HubIcon {
        anchors.verticalCenter: parent.verticalCenter
        size: 21
    }

    Pill {
        anchors.horizontalCenter: parent.horizontalCenter

        Icon {
            text: "stadia_controller"
            filled: true
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.home()
            }
        }
        Repeater {
            model: Hyprland.workspaces.values.filter(w => w.id > 0 && w.monitor === root.monitor)

            Rectangle {
                id: dot
                required property var modelData
                readonly property bool active: root.monitor?.activeWorkspace?.id === dot.modelData.id
                anchors.verticalCenter: parent.verticalCenter
                width: Math.round((dot.active ? 32 : 12) * HubTheme.u)
                height: Math.round(12 * HubTheme.u)
                radius: height / 2
                color: dot.active ? HubTheme.m3onSurface : HubTheme.m3onSurfaceVariant
                opacity: dot.active || dot.modelData.toplevels.values.length > 0 ? 1 : 0.5

                MouseArea {
                    anchors.fill: parent
                    anchors.margins: Math.round(-6 * HubTheme.u)
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Hyprland.dispatch(`hl.dsp.focus({ workspace = ${dot.modelData.id} })`)
                }
            }
        }
        Text {
            text: clock.date.toLocaleTimeString(Qt.locale(), Locale.ShortFormat)
        }
        Text {
            text: clock.date.toLocaleDateString(Qt.locale(HubText.language), "ddd, d MMM")
            color: HubTheme.m3onSurfaceVariant
        }
    }

    Pill {
        anchors {
            right: parent.right
            rightMargin: Math.round(16 * HubTheme.u)
        }

        Icon {
            text: root.muted || root.volume === 0 ? "volume_off" : root.volume < 0.5 ? "volume_down" : "volume_up"
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: if (root.sink?.audio)
                    root.sink.audio.muted = !root.muted
                onWheel: event => {
                    if (root.sink?.audio)
                        root.sink.audio.volume = Math.max(0, Math.min(1, root.volume + (event.angleDelta.y > 0 ? 0.05 : -0.05)));
                }
            }
        }
        Text {
            text: `${Math.round(root.volume * 100)}%`
        }
        Icon {
            visible: root.battery?.isLaptopBattery ?? false
            text: {
                if (!UPower.onBattery)
                    return "battery_charging_full";
                const bars = Math.round((root.battery?.percentage ?? 0) * 7);
                return bars >= 7 ? "battery_full" : `battery_${bars}_bar`;
            }
        }
        Text {
            visible: root.battery?.isLaptopBattery ?? false
            text: `${Math.round((root.battery?.percentage ?? 0) * 100)}%`
        }
    }
}
