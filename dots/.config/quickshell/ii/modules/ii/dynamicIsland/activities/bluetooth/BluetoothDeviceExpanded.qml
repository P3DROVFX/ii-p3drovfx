pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.dynamicIsland.activities.parts

/**
 * A connected Bluetooth device, expanded inside the auxiliary bubble's card.
 *
 * As little as it can be: which device, how much battery, the noise control where there is
 * one, and the way out. The battery of each part is in the number's tooltip, and everything
 * else a headset can do is in its own settings, a click on its picture away.
 *
 * Nothing here is headset-specific: EarbudsControlService falls back to the BlueZ battery
 * and reports no noise control for a device it has no provider for, so a phone gets the
 * same card less the modes. One file serves both bubbles: the bubble hands it the
 * activity it opened for, and the device is whatever that bubble's glance draws, so a
 * card and its ring are never about two different devices.
 *
 * Like every expanded face: the face declares its own box from its content and never
 * from the card it is given; the descriptor in IslandRegistry is the fallback.
 */
Item {
    id: root

    // ── Content ──────────────────────────────────────────────────────────────
    /** Set by AuxiliaryBubble: "earbuds" or "btPhone". */
    property string activityId: ""
    property var device: root.activityId === "earbuds" ? EarbudsControlService.glanceDevice
        : root.activityId === "btPhone" ? BluetoothStatus.phoneDevice : null
    readonly property string deviceName: root.device ? (root.device.name || root.device.alias || "") : ""
    property var battery: EarbudsControlService.batteryInfo(root.device)
    readonly property var parts: {
        const info = root.battery;
        if (!info || !info.available)
            return [];
        return Array.from(info.components).filter(c => c && c.available && c.level !== null && c.level !== undefined);
    }
    property var noise: EarbudsControlService.noiseControl(root.device)
    readonly property bool hasNoise: (root.noise?.available ?? false) && root.noise.modes.length > 0
    /** The portrait the glance's ring lands on (see AuxiliaryBubble's heroes). */
    readonly property var heroItems: [portrait]

    /** Pressed, and the device has not let go yet. */
    property bool leaving: false
    onDeviceChanged: root.leaving = false

    /** The number the bubble shows as well: the lower bud, not the case. */
    readonly property int level: Math.round(root.battery?.aggregate ?? -1)
    readonly property bool charging: root.parts.some(part => part.id !== "case" && part.charging === true)
    function partLabel(part) {
        return (part.id === "left" ? Translation.tr("L") : part.id === "right" ? Translation.tr("R")
            : part.id === "case" ? Translation.tr("Case") : Translation.tr("Battery")) + " " + Math.round(part.level) + "%";
    }
    function openSettings() {
        if (EarbudsControlService.providerForDevice(root.device) === "budslink")
            EarbudsControlService.openDeviceSettings(root.device);
        else
            Quickshell.execDetached(["blueman-manager"]);
    }

    // ── Geometry: declared, so the box answers to the content and not to the card ──
    readonly property real margin: 22
    readonly property real preferredExpandedWidth: 400
    readonly property real preferredExpandedRadius: Math.round(1.4 * Appearance.rounding.large)
    readonly property real preferredExpandedHeight: root.margin + portrait.size + root.margin
        + (root.hasNoise ? noiseControl.implicitHeight + 16 : 0) + 16 + disconnectButton.height
    implicitHeight: root.preferredExpandedHeight
    readonly property real inner: root.preferredExpandedWidth - 2 * root.margin

    // ── The device ───────────────────────────────────────────────────────────
    DevicePortrait {
        id: portrait
        x: root.margin
        y: root.margin
        size: 88
        device: root.device
        connected: !root.leaving
        // The mode it is in, in its shape: open to the room, closed to it, or in between.
        shape: !root.hasNoise ? MaterialShape.Shape.Cookie9Sided
            : noiseControl.shown === "anc" ? MaterialShape.Shape.Cookie4Sided
            : noiseControl.shown === "transparency" ? MaterialShape.Shape.Sunny
            : noiseControl.shown === "adaptive" ? MaterialShape.Shape.Clover4Leaf : MaterialShape.Shape.Cookie9Sided

        Accessible.role: Accessible.Button
        Accessible.name: Translation.tr("Device settings")
        TapHandler {
            cursorShape: Qt.PointingHandCursor
            onTapped: {
                portrait.nudge();
                root.openSettings();
            }
        }
        StyledToolTip {
            text: Translation.tr("Device settings")
        }
    }

    Column {
        id: about
        anchors.verticalCenter: portrait.verticalCenter
        x: portrait.x + portrait.size + 18
        width: root.margin + root.inner - x
        spacing: root.leaving || !number.visible ? 2 : -2

        StyledText {
            width: parent.width
            text: root.deviceName !== "" ? root.deviceName : Translation.tr("Bluetooth device")
            font.family: Appearance.font.family.title
            font.pixelSize: Appearance.font.pixelSize.large
            font.variableAxes: Object.assign({}, Appearance.font.variableAxes.titleRounded, { wght: 700, wdth: 104 })
            color: Appearance.colors.colSubtext
            elide: Text.ElideRight
        }
        BatteryNumber {
            id: number
            visible: root.level >= 0 && !root.leaving
            level: Math.max(0, root.level)
            charging: root.charging
            size: 40
            readonly property bool hovered: numberHover.hovered

            HoverHandler {
                id: numberHover
            }
            StyledToolTip {
                text: root.parts.map(part => root.partLabel(part)).join("  ·  ")
                extraVisibleCondition: root.parts.length > 1
            }
        }
        StyledText {
            visible: !number.visible
            text: root.leaving ? Translation.tr("Disconnecting…") : Translation.tr("Connected")
            font.pixelSize: Appearance.font.pixelSize.normal
            color: Appearance.colors.colOnLayer0
        }
    }

    // ── Noise control ────────────────────────────────────────────────────────
    SlideSelector {
        id: noiseControl
        visible: root.hasNoise
        x: root.margin
        y: root.margin + portrait.size + 16
        width: root.inner
        // Vendors name ANC in full ("Noise Cancellation"), more than the thumb can say.
        modes: root.hasNoise ? Array.from(root.noise.modes).map(mode => ({
            key: mode.key, icon: mode.icon, label: mode.key === "anc" ? Translation.tr("ANC") : mode.label
        })) : []
        current: root.noise?.currentMode ?? ""
        onShownChanged: portrait.nudge()
        onPicked: key => EarbudsControlService.setNoiseMode(root.device, key)
    }

    // ── The way out ──────────────────────────────────────────────────────────
    NeuralButton {
        id: disconnectButton
        x: root.margin
        y: root.preferredExpandedHeight - root.margin - height
        width: root.inner
        height: 52
        tone: NeuralButton.Tone.Danger
        busy: root.leaving
        enabled: root.device !== null
        materialIcon: "bluetooth_disabled"
        iconSize: 22
        mainText: Translation.tr("Disconnect")
        textSize: Appearance.font.pixelSize.large
        onClicked: {
            root.leaving = true;
            stayed.restart();
            root.device?.disconnect();
        }
    }
    // It never let go: the button comes back.
    Timer {
        id: stayed
        interval: 8000
        onTriggered: root.leaving = false
    }
}
