pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Bluetooth
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.modules.ii.dynamicIsland.activities.parts

/**
 * A device connecting or disconnecting, as one strip across the island.
 *
 * The announcement only says what happened: the photo, the name, the state and the
 * battery. Controls live in the device's bubble, which stays for as long as a headset or a
 * phone is connected; a mouse just announces itself and goes.
 *
 * The state line reads the device itself rather than the event that brought the strip
 * up, so a disconnect can never say "Connected", and a Reconnect pressed here shows
 * "Connecting…" and then the result without a second announcement (a device returning
 * inside BluetoothSource's flap window would not get one).
 */
Item {
    id: root
    anchors.fill: parent

    /**
     * The device and the event, held through the fade-out: BluetoothSource clears both the
     * moment it dismisses, and the strip would blank while it is still leaving.
     */
    property var device: null
    property string action: "connected"

    function capture() {
        if (!GlobalStates.floatingNotchBtDevice)
            return;
        root.device = GlobalStates.floatingNotchBtDevice;
        root.action = GlobalStates.floatingNotchBtAction;
    }
    Component.onCompleted: root.capture()
    Connections {
        target: GlobalStates
        function onFloatingNotchBtDeviceChanged() {
            root.capture();
        }
        function onFloatingNotchBtActionChanged() {
            root.capture();
        }
    }

    readonly property string deviceName: root.device ? (root.device.name || root.device.alias || "") : ""
    readonly property bool connecting: root.device !== null && root.device.state === BluetoothDeviceState.Connecting
    readonly property bool isConnected: root.device ? root.device.connected : root.action === "connected"

    readonly property var percent: root.isConnected ? EarbudsControlService.primaryBatteryPercent(root.device) : null
    readonly property bool hasBattery: root.percent !== null

    // ── How it arrives: the portrait lands first, then the words, then the battery ──
    property real arrival: Appearance.reducedMotion ? 1 : 0
    NumberAnimation {
        running: !Appearance.reducedMotion
        target: root
        property: "arrival"
        from: 0
        to: 1
        duration: Appearance.animation.elementMoveEnter.duration * 1.3
        easing.type: Easing.OutQuint
    }
    function entering(from) {
        return Math.max(0, Math.min(1, (root.arrival - from) / (1 - from)));
    }
    onIsConnectedChanged: portrait.nudge()

    DevicePortrait {
        id: portrait
        x: 9
        anchors.verticalCenter: parent.verticalCenter
        size: 54
        device: root.device
        connected: root.isConnected
        shape: root.isConnected ? MaterialShape.Shape.Cookie9Sided : MaterialShape.Shape.Circle
        scale: 0.5 + 0.5 * root.arrival
    }

    Column {
        id: words
        x: portrait.x + portrait.size + 13 + 14 * (1 - root.entering(0.15))
        anchors.verticalCenter: parent.verticalCenter
        width: root.width - x - (side.width > 0 ? side.width + 24 : 18)
        opacity: root.entering(0.15)

        StyledText {
            width: parent.width
            text: root.deviceName !== "" ? root.deviceName : Translation.tr("Bluetooth device")
            font.family: Appearance.font.family.title
            font.pixelSize: Appearance.font.pixelSize.large
            font.variableAxes: Object.assign({}, Appearance.font.variableAxes.titleRounded, { wght: 740, wdth: 104 })
            color: Appearance.colors.colOnSurface
            elide: Text.ElideRight
        }
        Row {
            spacing: 5
            MaterialSymbol {
                anchors.verticalCenter: parent.verticalCenter
                text: root.isConnected ? "bluetooth_connected"
                    : root.connecting ? "bluetooth_searching" : "bluetooth_disabled"
                iconSize: 16
                color: root.isConnected ? Appearance.colors.colPrimary : Appearance.colors.colOnSurfaceVariant
            }
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, words.width - 21)
                elide: Text.ElideRight
                text: root.isConnected ? Translation.tr("Connected")
                    : root.connecting ? Translation.tr("Connecting…") : Translation.tr("Disconnected")
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.colors.colOnSurfaceVariant
            }
        }
    }

    // Connected: the battery. Gone: a way back.
    Item {
        id: side
        anchors.right: parent.right
        anchors.rightMargin: reconnect.visible ? 14 : 22
        anchors.verticalCenter: parent.verticalCenter
        width: reconnect.visible ? reconnect.width : battery.visible ? battery.width : 0
        height: 46
        opacity: root.entering(0.3)

        BatteryNumber {
            id: battery
            visible: root.isConnected && root.hasBattery
            anchors.verticalCenter: parent.verticalCenter
            level: Math.round(root.percent ?? 0)
            size: 28
        }
        NeuralButton {
            id: reconnect
            visible: !root.isConnected && root.device !== null
            enabled: !root.connecting
            busy: root.connecting
            height: 46
            tone: NeuralButton.Tone.Primary
            textSize: Appearance.font.pixelSize.normal
            textWidth: 108
            horizontalPadding: 16
            minimumWidth: 0
            mainText: Translation.tr("Reconnect")
            onClicked: root.device?.connect()
        }
    }
}
