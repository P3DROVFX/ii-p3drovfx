pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.quickToggles.androidStyle.neural
import qs.modules.ii.background.widgets

NeuralDesktopCard {
    id: root

    configEntryName: "neural_devices_levels"
    designHeight: 492
    neuralCard.lights: Qt.vector4d(1.00, 0.33, 0.00, 0.90)
    onCardTapped: if (canAct) GlobalStates.openSettingsPage("network", "", "Bluetooth")

    readonly property var devices: {
        const list = [];
        if (Battery.available)
            list.push({ key: "laptop", name: Translation.tr("Laptop"), icon: "laptop",
                level: Battery.percent, charging: Battery.isCharging });
        const phone = KdeConnectService.activeDevice;
        if (phone?.reachable)
            list.push({ key: "phone", name: KdeConnectService.activeDeviceDisplayName || Translation.tr("Phone"),
                icon: "smartphone", level: Number.isFinite(phone.charge) && phone.charge >= 0 && phone.charge <= 100 ? phone.charge : null,
                charging: phone.isCharging });
        for (const device of BluetoothStatus.connectedDevices) {
            const info = EarbudsControlService.batteryInfo(device);
            list.push({ key: device.address || device.name, name: device.name || Translation.tr("Bluetooth Device"),
                icon: Icons.getBluetoothDeviceMaterialSymbol(device.icon || ""),
                level: info.available ? info.aggregate : null, charging: info.components.some(c => c.available && c.charging) });
        }
        return list;
    }
    // Keep the selected device when the system reorders the Bluetooth list.
    property string focusKey: ""
    readonly property int current: Math.max(0, devices.findIndex(d => d.key === focusKey))
    readonly property var device: devices[current] ?? null
    readonly property var others: devices.slice(current + 1).concat(devices.slice(0, current)).slice(0, 3)
    readonly property bool measured: device?.level != null

    TileLabel {
        x: 18
        y: 16
        height: 40
        width: 154
        color: root.colText
        display: true
        text: Translation.tr("Batteries")
    }
    TileAction {
        x: 186
        y: 18
        width: 36
        objectName: "cycleBattery"
        materialIcon: root.devices.length > 1 ? "swap_vert" : "settings"
        label: root.devices.length > 1 ? Translation.tr("Next device") : Translation.tr("Bluetooth settings")
        onClicked: {
            if (!root.canAct)
                return;
            if (root.devices.length > 1)
                root.focusKey = root.devices[(root.current + 1) % root.devices.length].key;
            else
                GlobalStates.openSettingsPage("network", "", "Bluetooth");
        }
    }

    Item {
        id: gauge
        x: 18
        y: 66 + (3 - root.others.length) * 27
        width: 204
        height: 216

        Repeater {
            model: 33
            delegate: Rectangle {
                required property int index
                readonly property int angle: index * 9 - 144
                readonly property bool filled: root.measured && index < Math.round(33 * root.device.level / 100)
                width: 8
                height: filled && root.lifted ? 25 : 18
                x: 102 + Math.sin(angle * Math.PI / 180) * 87 - width / 2
                y: 96 - Math.cos(angle * Math.PI / 180) * 87 - height / 2
                radius: 4
                rotation: angle
                color: filled ? root.colAccent : Qt.alpha(root.colTag, 0.16)
                Behavior on height {
                    enabled: root.animate
                    NumberAnimation { duration: 165; easing.type: Easing.OutCubic }
                }
            }
        }
        NeuralInset {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 38
            width: 56
            height: 56
            highlighted: true
            fill: root.colAccent
            light: root.colOnAccent
            ink: root.colOnAccent
            MaterialSymbol {
                anchors.centerIn: parent
                text: root.device?.icon ?? "devices"
                iconSize: 35
                color: root.colOnAccent
            }
        }
        TileLabel {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 95
            width: 135
            height: 57
            color: root.colText
            display: true
            horizontalAlignment: Text.AlignHCenter
            text: root.measured ? root.device.level + "%" : root.device ? Translation.tr("Connected") : "—"
        }
        MaterialSymbol {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 151
            text: "bolt"
            visible: root.device?.charging ?? false
            fill: 1
            iconSize: 28
            color: root.colTag
        }
        TileLabel {
            y: 179
            width: parent.width
            height: 34
            color: root.colText
            display: true
            horizontalAlignment: Text.AlignHCenter
            text: root.device?.name || Translation.tr("No devices connected")
        }
    }

    Column {
        x: 14
        y: gauge.y + gauge.height + 9
        spacing: 7
        Repeater {
            model: root.others
            delegate: AbstractButton {
                id: row
                required property var modelData
                width: 212
                height: 57
                hoverEnabled: true
                Accessible.name: modelData.name + " · " + reading.text
                onClicked: if (root.canAct) root.focusKey = modelData.key
                background: Rectangle {
                    color: Qt.alpha(root.colTag, row.hovered || row.visualFocus ? 0.22 : 0.095)
                    radius: 19
                }
                MaterialSymbol {
                    x: 11
                    anchors.verticalCenter: parent.verticalCenter
                    iconSize: 25
                    text: row.modelData.icon
                    color: root.colTag
                }
                TileLabel {
                    x: 44
                    y: row.modelData.level == null ? 14 : 7
                    height: 28
                    width: 105
                    text: row.modelData.name
                    color: root.colText
                }
                TileLabel {
                    id: reading
                    x: 151
                    y: row.modelData.level == null ? 14 : 7
                    height: 28
                    width: 48
                    horizontalAlignment: Text.AlignRight
                    color: root.colTag
                    text: row.modelData.level == null ? "—" : row.modelData.level + "%"
                }
                Rectangle {
                    visible: row.modelData.level != null
                    x: 44
                    y: 37
                    width: 155
                    height: 6
                    radius: 3
                    color: Qt.alpha(root.colTag, 0.14)
                    Rectangle {
                        height: parent.height
                        width: parent.width * (row.modelData.level ?? 0) / 100
                        radius: 3
                        color: root.colAccent
                    }
                }
            }
        }
    }
}
