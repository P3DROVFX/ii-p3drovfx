import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.UPower
import Quickshell.Wayland
import Quickshell.Widgets
import qs.modules.common
import qs.services

/**
 * The gaming mode's bar: workspaces, time, the programs of the tray, volume and battery. It
 * opens no panel, and a game in full screen covers it.
 */
PanelWindow {
    id: root

    readonly property var monitor: Hyprland.monitorFor(root.screen)
    readonly property var workspaces: Hyprland.workspaces.values.filter(w => w.id > 0 && w.monitor === root.monitor)
    /// The workspaces, the tray and then the volume, or -1 while the focus is in the hub.
    readonly property int focused: HubState.zone === "bar" && !root.monitor?.activeWorkspace?.toplevels?.values?.length ? HubState.bar : -1
    readonly property var controllerBattery: UPower.devices.values.find(d => d.type === UPowerDeviceType.GamingInput) ?? null
    readonly property var battery: UPower.displayDevice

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

    Binding {
        target: HubState
        property: "barCount"
        value: root.workspaces.length + HubTray.items.length + 1
    }
    Binding {
        target: HubState
        property: "barPlace"
        value: HubState.bar < root.workspaces.length ? "workspace" : HubState.bar < HubState.barCount - 1 ? "tray" : "volume"
    }
    // A program that closed takes its place with it.
    Connections {
        target: HubTray
        function onItemsChanged(): void {
            HubState.bar = Math.max(0, Math.min(HubState.bar, HubState.barCount - 1));
        }
    }
    Component.onDestruction: {
        HubState.barCount = 0;
        if (HubState.zone === "bar")
            HubState.zone = "nav";
    }

    Connections {
        target: HubState
        function onBarPressed(name: string): void {
            const workspace = root.workspaces[HubState.bar], item = HubTray.items[HubState.bar - root.workspaces.length];
            if (!workspace && item)
                name === "menu" ? HubTray.openMenu(item) : HubTray.press(item);
            else if (name === "menu")
                return;
            else if (workspace)
                root.visit(workspace);
            else
                HubAudio.toggleMute();
        }
    }

    function visit(workspace: var): void {
        Hyprland.dispatch(`hl.dsp.focus({ workspace = ${workspace.id} })`);
    }

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    // It comes down with the hub.
    property real shown: 0
    Component.onCompleted: root.shown = 1
    Behavior on shown {
        HubMove {
            motion: Appearance.animation.elementMoveEnter
        }
    }

    component Pill: Rectangle {
        opacity: root.shown
        transform: Translate {
            y: -root.height * (1 - root.shown)
        }
        Behavior on width {
            enabled: root.shown === 1
            HubMove {
                motion: Appearance.animation.elementMoveSmall
            }
        }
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
        weight: Font.Medium
    }

    component Icon: HubIcon {
        anchors.verticalCenter: parent.verticalCenter
        size: 21
    }

    Pill {
        anchors.horizontalCenter: parent.horizontalCenter

        Repeater {
            model: root.workspaces

            Rectangle {
                id: dot
                required property var modelData
                required property int index
                readonly property bool active: root.monitor?.activeWorkspace?.id === dot.modelData.id
                anchors.verticalCenter: parent.verticalCenter
                width: Math.round((dot.active ? 32 : 12) * HubTheme.u)
                height: Math.round(12 * HubTheme.u)
                radius: height / 2
                color: dot.active ? HubTheme.m3onSurface : HubTheme.m3onSurfaceVariant
                Behavior on width {
                    HubMove {
                        motion: Appearance.animation.elementMoveSmall
                    }
                }
                Behavior on color {
                    HubTint {}
                }
                Behavior on opacity {
                    HubMove {}
                }

                // Around it, since what is inside says whether there is something there.
                Rectangle {
                    z: -1
                    opacity: root.focused === dot.index ? 1 : 0
                    visible: opacity > 0
                    scale: 0.6 + 0.4 * opacity
                    Behavior on opacity {
                        HubMove {}
                    }
                    anchors.fill: parent
                    anchors.margins: Math.round(-7 * HubTheme.u)
                    radius: height / 2
                    color: HubTheme.m3primary
                }
                opacity: dot.active || dot.modelData.toplevels.values.length > 0 ? 1 : 0.5

                MouseArea {
                    anchors.fill: parent
                    anchors.margins: Math.round(-6 * HubTheme.u)
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.visit(dot.modelData)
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
        visible: HubTray.items.length > 0
        anchors {
            right: state.left
            rightMargin: Math.round(8 * HubTheme.u)
        }

        Repeater {
            model: HubTray.items

            Item {
                id: program
                required property var modelData
                required property int index
                readonly property bool focused: root.focused === root.workspaces.length + program.index
                anchors.verticalCenter: parent.verticalCenter
                width: Math.round(22 * HubTheme.u)
                height: width

                Rectangle {
                    opacity: program.focused ? 1 : over.containsMouse ? 0.3 : 0
                    visible: opacity > 0
                    scale: 0.6 + 0.4 * opacity
                    Behavior on opacity {
                        HubMove {}
                    }
                    anchors.fill: parent
                    anchors.margins: Math.round(-5 * HubTheme.u)
                    radius: height / 2
                    color: HubTheme.m3primary
                }
                IconImage {
                    anchors.fill: parent
                    source: program.modelData.icon
                }
                MouseArea {
                    id: over
                    anchors.fill: parent
                    anchors.margins: Math.round(-5 * HubTheme.u)
                    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: event => {
                        if (event.button === Qt.RightButton)
                            HubTray.openMenu(program.modelData);
                        else if (event.button === Qt.MiddleButton)
                            program.modelData.secondaryActivate();
                        else
                            HubTray.press(program.modelData);
                    }
                    onWheel: event => program.modelData.scroll(event.angleDelta.y, false)
                }
            }
        }
    }

    Pill {
        id: state
        anchors {
            right: parent.right
            rightMargin: Math.round(16 * HubTheme.u)
        }

        Rectangle {
            id: sound
            readonly property bool focused: root.focused === HubState.barCount - 1
            anchors.verticalCenter: parent.verticalCenter
            width: soundRow.width + Math.round(16 * HubTheme.u)
            height: Math.round(30 * HubTheme.u)
            radius: height / 2
            color: HubTheme.alpha(HubTheme.m3primary, sound.focused ? 1 : 0)
            Behavior on color {
                HubTint {}
            }

            Row {
                id: soundRow
                anchors.centerIn: parent
                height: parent.height
                spacing: Math.round(8 * HubTheme.u)

                Icon {
                    text: HubAudio.icon
                    color: sound.focused ? HubTheme.m3onPrimary : HubTheme.m3onSurface
                }
                Text {
                    text: `${Math.round(HubAudio.volume * 100)}%`
                    color: sound.focused ? HubTheme.m3onPrimary : HubTheme.m3onSurface
                }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: HubAudio.toggleMute()
                onWheel: event => HubAudio.change(event.angleDelta.y > 0 ? 0.05 : -0.05)
            }
        }
        // Only while there is a controller.
        Icon {
            visible: HubPad.connected
            text: "sports_esports"
        }
        Text {
            visible: root.controllerBattery !== null
            text: `${Math.round((root.controllerBattery?.percentage ?? 0) * 100)}%`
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
