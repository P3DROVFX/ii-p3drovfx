import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Bluetooth
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.settings.configs.network
import qs.modules.settings.configs.sounds

/**
 * Bluetooth tab of the Network page: the radio as the hero, its two options as tiles,
 * then what is connected, what is nearby and what is paired, each on a pane of its own.
 *
 * Pairing questions are never asked here. They arrive whether or not this page
 * is open, so they are always put to the user in the shell-wide prompt instead
 * of appearing halfway down a settings page they may not be looking at.
 *
 * Scanning runs only while this tab is on screen, and for at most
 * `scanLimit.interval` at a time. Discovery keeps the radio busy, drains
 * battery and can make Bluetooth audio stutter, so it starts when the tab
 * loads, stops on its own, and the Scan button starts another round.
 */
ContentPage {
    id: root
    forceWidth: false

    // Sub-pages belong to NetworkConfig so the tab bar slides away cleanly.
    signal openSubPage(url page)

    function openEarbudsSettings(mac: string): void {
        if (!mac || mac.length === 0)
            return;
        EarbudsControlService.activeSettingsMac = mac;
        root.openSubPage(Qt.resolvedUrl("BudsLinkDeviceSettingsPage.qml"));
    }

    // Settings can stay loaded, hidden, after it is closed; discovery only
    // runs while the window is actually open.
    readonly property bool discoveryWanted: GlobalStates.settingsOpen
    onDiscoveryWantedChanged: {
        if (root.discoveryWanted) {
            root.scan();
        } else {
            scanLimit.stop();
            BluetoothStatus.stopDiscovery();
        }
    }
    Component.onCompleted: {
        if (root.discoveryWanted)
            root.scan();
    }

    function scan(): void {
        BluetoothStatus.startDiscovery();
        scanLimit.restart();
    }

    Timer {
        id: scanLimit
        interval: 30000
        onTriggered: BluetoothStatus.stopDiscovery()
    }
    Component.onDestruction: BluetoothStatus.stopDiscovery()

    // The adapter may still have been powering on when the tab appeared, in
    // which case the scan above was refused and has to be started again.
    Connections {
        target: BluetoothStatus
        function onEnabledChanged() {
            if (BluetoothStatus.enabled && root.discoveryWanted)
                root.scan();
        }
    }

    readonly property bool discoverable: BluetoothStatus.adapter?.discoverable ?? false
    readonly property string adapterLabel: {
        const id = BluetoothStatus.adapterId;
        const name = BluetoothStatus.adapterName;
        if (id.length === 0)
            return name;
        return name.length > 0 ? `${name} (${id})` : id;
    }

    NetworkMainPane {
        Layout.fillWidth: true
        symbol: "bluetooth"
        offSymbol: "bluetooth_disabled"
        title: Translation.tr("Bluetooth")
        subtitle: {
            if (!BluetoothStatus.available)
                return Translation.tr("No Bluetooth adapter");
            if (!BluetoothStatus.enabled)
                return Translation.tr("Off");
            const count = connectedRepeater.count;
            if (count === 0)
                return Translation.tr("On · nothing connected");
            return count === 1 ? Translation.tr("On · 1 device connected")
                : Translation.tr("On · %1 devices connected").arg(count);
        }
        checked: BluetoothStatus.enabled
        switchEnabled: BluetoothStatus.available && !BluetoothStatus.hardBlocked
        onToggled: value => BluetoothStatus.setEnabled(value)

        NoticeBox {
            Layout.fillWidth: true
            visible: !BluetoothStatus.available
            materialIcon: "bluetooth_disabled"
            text: Translation.tr("No Bluetooth adapter is available. Either the machine has none, or its driver did not load.")
        }

        NoticeBox {
            Layout.fillWidth: true
            visible: BluetoothStatus.available && BluetoothStatus.hardBlocked
            materialIcon: "airplanemode_active"
            text: Translation.tr("Bluetooth is blocked in hardware — by a physical switch, a keyboard toggle, or airplane mode. Software cannot lift that block.")
        }

        NoticeBox {
            Layout.fillWidth: true
            visible: BluetoothStatus.available && BluetoothAgent.lastError.length > 0
            materialIcon: "key_off"
            text: Translation.tr("The pairing helper could not start, so devices that ask for a code cannot be paired from here. %1").arg(BluetoothAgent.lastError)
        }

        NoticeBox {
            Layout.fillWidth: true
            visible: BluetoothAgent.ready && !BluetoothAgent.isDefaultAgent
            materialIcon: "info"
            text: Translation.tr("Another program is already handling pairing requests. Codes may be asked for there instead of by the shell.")
        }

        // Contextual BudsLink notices (Plan Section 35). Never nag about an
        // integration the user turned off.
        NoticeBox {
            Layout.fillWidth: true
            visible: Config.options.bluetooth.budsLink.enabled
                && BudsLinkService.hasAudioCandidate && !BudsLinkService.serviceAvailable &&
                (!Config.ready || !Config.options?.bluetooth?.budsLink || Config.options.bluetooth.budsLink.showIntegrationNotices !== false)
            materialIcon: "headphones"
            text: Translation.tr("Enhanced earbud controls are available with BudsLink. Install BudsLink to see individual earbud battery and supported audio controls.")
        }

        NoticeBox {
            Layout.fillWidth: true
            visible: BudsLinkService.serviceAvailable && !BudsLinkService.serviceCompatible
            materialIcon: "warning"
            text: Translation.tr("BudsLink was detected, but its desktop-integration interface is not compatible with this version of ii. Generic Bluetooth controls will continue to work.")
        }

        NoticeBox {
            Layout.fillWidth: true
            visible: BudsLinkService.lastErrorCode === "serviceDisconnected" || BudsLinkService.lastErrorCode === "bridgeFailed"
            materialIcon: "sync_problem"
            text: Translation.tr("BudsLink stopped responding. ii is temporarily using standard Bluetooth information for this device.")
        }

        NetworkInfoGrid {
            entries: [
                { label: Translation.tr("Adapter"), value: root.adapterLabel },
                { label: Translation.tr("Hardware address"), value: BluetoothStatus.adapterAddress }
            ]
        }
    }

    // ── the radio's two options, as tiles: 2 / 1 columns ──
    Grid {
        id: tiles
        Layout.fillWidth: true
        spacing: 12
        columns: tiles.width >= 2 * 300 + tiles.spacing ? 2 : 1
        readonly property real tileWidth: (tiles.width - tiles.spacing * (tiles.columns - 1)) / tiles.columns

        SoundTile {
            width: tiles.tileWidth
            enabled: BluetoothStatus.enabled
            symbol: "visibility"
            title: Translation.tr("Visible to other devices")
            checked: root.discoverable
            summary: !BluetoothStatus.enabled ? Translation.tr("Bluetooth is off")
                : root.discoverable ? Translation.tr("Shown as %1 in their scans").arg(BluetoothStatus.adapterName)
                : Translation.tr("Hidden from scans; paired devices still connect")
            onToggled: value => {
                if (BluetoothStatus.adapter)
                    BluetoothStatus.adapter.discoverable = value;
            }
        }

        // Master switch for the whole BudsLink integration. Off (the default)
        // means BudsLinkService.shouldBridgeRun is always false: the ~35 MB
        // gjs bridge process never spawns, its D-Bus hold is released, and
        // every surface (EarbudsControlService, battery breakdown, popups)
        // falls back to the generic BlueZ controls.
        SoundTile {
            width: tiles.tileWidth
            symbol: "earbuds"
            title: Translation.tr("BudsLink earbud integration")
            checked: Config.options.bluetooth.budsLink.enabled
            summary: checked ? Translation.tr("Galaxy Buds battery and controls through BudsLink")
                : Translation.tr("Off · generic Bluetooth controls")
            onToggled: value => Config.options.bluetooth.budsLink.enabled = value
        }
    }

    NetworkListPane {
        Layout.fillWidth: true
        visible: connectedRepeater.count > 0
        symbol: "bluetooth_connected"
        title: Translation.tr("Connected")
        subtitle: connectedRepeater.count === 1 ? Translation.tr("1 device")
            : Translation.tr("%1 devices").arg(connectedRepeater.count)

        Repeater {
            id: connectedRepeater
            model: ScriptModel {
                values: BluetoothStatus.connectedDevices
            }

            delegate: BluetoothConnectedDeviceDelegate {
                isFirst: index === 0
                isLast: index === connectedRepeater.count - 1
                onOpenHardwareSettings: mac => root.openEarbudsSettings(mac)
            }
        }
    }

    // ── nearby and paired: side by side when there is room ──
    GridLayout {
        id: lists
        Layout.fillWidth: true
        columns: lists.width >= 1000 ? 2 : 1
        columnSpacing: 12
        rowSpacing: 12
        readonly property real paneWidth: (lists.width - lists.columnSpacing * (lists.columns - 1)) / lists.columns

        NetworkListPane {
            Layout.fillWidth: true
            Layout.preferredWidth: lists.paneWidth
            Layout.alignment: Qt.AlignTop
            visible: BluetoothStatus.enabled
            symbol: "bluetooth_searching"
            title: Translation.tr("Nearby devices")
            subtitle: BluetoothStatus.discovering ? Translation.tr("Scanning…")
                : nearbyRepeater.count === 1 ? Translation.tr("1 device in range")
                : Translation.tr("%1 devices in range").arg(nearbyRepeater.count)
            empty: nearbyRepeater.count === 0
            emptyText: Translation.tr("Nothing new found yet. Put the other device in pairing mode.")
            actions: SoundPaneAction {
                symbol: BluetoothStatus.discovering ? "stop" : "refresh"
                label: BluetoothStatus.discovering ? Translation.tr("Stop") : Translation.tr("Scan")
                onClicked: {
                    if (BluetoothStatus.discovering) {
                        scanLimit.stop();
                        BluetoothStatus.stopDiscovery();
                    } else {
                        root.scan();
                    }
                }
            }

            Repeater {
                id: nearbyRepeater
                model: ScriptModel {
                    values: BluetoothStatus.unpairedDevices
                }

                delegate: BluetoothDeviceRow {
                    required property BluetoothDevice modelData
                    required property int index

                    device: modelData
                    isFirst: index === 0
                    isLast: index === nearbyRepeater.count - 1
                }
            }
        }

        NetworkListPane {
            Layout.fillWidth: true
            Layout.preferredWidth: lists.paneWidth
            Layout.alignment: Qt.AlignTop
            symbol: "devices"
            title: Translation.tr("Paired devices")
            subtitle: pairedRepeater.count === 0 ? Translation.tr("None waiting")
                : Translation.tr("%1 not connected").arg(pairedRepeater.count)
            empty: pairedRepeater.count === 0
            emptyText: connectedRepeater.count > 0 ? Translation.tr("Everything paired is connected.")
                : Translation.tr("No devices are paired yet.")

            Repeater {
                id: pairedRepeater
                model: ScriptModel {
                    values: BluetoothStatus.pairedButNotConnectedDevices
                }

                delegate: BluetoothDeviceRow {
                    required property BluetoothDevice modelData
                    required property int index

                    device: modelData
                    isFirst: index === 0
                    isLast: index === pairedRepeater.count - 1
                }
            }
        }
    }
}
