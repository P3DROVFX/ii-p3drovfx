pragma ComponentBehavior: Bound

import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.quickToggles.androidStyle.neural
import qs.modules.ii.background.widgets

NeuralDesktopCard {
    id: root

    configEntryName: "neural_bluetooth_wave"
    designWidth: 492
    neuralCard.lights: Qt.vector4d(0.21, 1.00, 0.95, 0.00)
    onCardTapped: if (canAct) GlobalStates.openSettingsPage("network", "", "Bluetooth")

    property string focusAddress: ""
    readonly property var devices: BluetoothStatus.enabled ? BluetoothStatus.connectedDevices : []
    readonly property int current: Math.max(0, devices.findIndex(d => d.address === focusAddress))
    readonly property var device: devices[current] ?? null
    readonly property var battery: EarbudsControlService.batteryInfo(device)
    readonly property var parts: battery.components.filter(c => c.available && c.id !== "device")
    readonly property string status: !BluetoothStatus.available ? Translation.tr("No Bluetooth adapter")
        : !BluetoothStatus.enabled ? Translation.tr("Bluetooth is off")
        : !device ? Translation.tr("No devices connected") : Translation.tr("Connected")

    // Open arcs leave space around the icon and widen as the pointer arrives.
    Item {
        x: 10
        y: 21
        width: 198
        height: 198
        Repeater {
            model: 6
            delegate: GaugeArc {
                required property int index
                readonly property int band: Math.floor(index / 2)
                anchors.centerIn: parent
                width: 136 + band * 26 + (root.lifted ? 10 : 0)
                height: width
                fraction: 1
                span: 102 - band * 19
                start: (index % 2) * 180 - span / 2
                thickness: 7
                trackOpacity: 0
                tint: Qt.alpha(root.colAccent, (root.device ? 1 : 0.35) * (0.93 - band * 0.32))
                Behavior on width {
                    enabled: root.animate
                    NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                }
            }
        }
        NeuralInset {
            anchors.centerIn: parent
            width: 106
            height: 106
            fill: root.colAccent
            ink: root.colOnAccent
            light: root.colOnAccent
            highlighted: !!root.device
            MaterialSymbol {
                anchors.centerIn: parent
                text: root.device ? Icons.getBluetoothDeviceMaterialSymbol(root.device.icon || "")
                    : BluetoothStatus.enabled ? "bluetooth" : "bluetooth_disabled"
                iconSize: 61
                color: root.colOnAccent
                rotation: root.lifted ? -11 : 0
                Behavior on rotation {
                    enabled: root.animate
                    NumberAnimation { duration: 210; easing.type: Easing.OutCubic }
                }
            }
        }
    }
    NeuralPill {
        x: 218
        y: 25
        width: Math.min(implicitWidth, root.devices.length > 1 ? 149 : 196)
        label: Translation.tr("Bluetooth")
        icon: root.device ? "bluetooth_connected" : "bluetooth"
        foreground: root.colTag
        color: Qt.alpha(root.colTag, 0.14)
    }
    TileAction {
        x: 390
        y: 21
        objectName: "cycleBluetooth"
        visible: root.devices.length > 1
        width: 36
        label: Translation.tr("Next device")
        materialIcon: "swap_horiz"
        onClicked: if (root.canAct && root.devices.length > 1)
            root.focusAddress = root.devices[(root.current + 1) % root.devices.length].address
    }
    TileAction {
        x: 434
        y: 21
        width: 36
        label: Translation.tr("Bluetooth settings")
        materialIcon: "settings"
        onClicked: if (root.canAct) GlobalStates.openSettingsPage("network", "", "Bluetooth")
    }

    TileLabel {
        x: 218
        y: root.device ? 67 : 77
        width: 252
        height: root.device ? 39 : 64
        minimumPixelSize: 15
        text: root.device ? root.device.name || Translation.tr("Bluetooth Device") : root.status
        display: true
        color: root.colText
    }
    TileLabel {
        x: 218
        y: 103
        width: 251
        height: 68
        visible: !!root.device
        text: root.battery.aggregate != null ? root.battery.aggregate + "%" : root.status
        display: true
        color: root.colTag
    }
    Row {
        x: 218
        y: 181
        spacing: 5
        Repeater {
            model: root.parts
            delegate: Rectangle {
                id: part
                required property var modelData
                readonly property bool isCase: modelData.id === "case"
                readonly property string label: modelData.id === "left" ? Translation.tr("L")
                    : modelData.id === "right" ? Translation.tr("R") : Translation.tr("Case")
                width: isCase ? 102 : root.parts.length === 3 ? 70 : 82
                height: 30
                radius: 15
                color: Qt.alpha(root.colTag, 0.12)
                TileLabel {
                    anchors.centerIn: parent
                    width: parent.width - 10
                    height: parent.height
                    fontSizeMode: Text.HorizontalFit
                    horizontalAlignment: Text.AlignHCenter
                    text: part.label + " " + part.modelData.level + "%"
                    color: root.colText
                }
            }
        }
    }
    TileLabel {
        visible: root.device && !root.parts.length
        x: 218
        y: 179
        width: 252
        height: 30
        text: root.battery.aggregate != null ? root.status : Translation.tr("Battery unavailable")
        color: root.colText
    }
    TileAction {
        objectName: "connectDevices"
        visible: !root.device && BluetoothStatus.available
        x: 218
        y: 158
        width: 247
        height: 48
        materialIcon: BluetoothStatus.enabled ? "add" : "bluetooth"
        showLabel: true
        label: BluetoothStatus.enabled ? Translation.tr("Bluetooth settings") : Translation.tr("Turn on Bluetooth")
        onClicked: {
            if (!root.canAct)
                return;
            if (BluetoothStatus.enabled)
                GlobalStates.openSettingsPage("network", "", "Bluetooth");
            else
                BluetoothStatus.toggle();
        }
    }
}
