import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.services.network
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.settings.configs.network
import qs.modules.settings.configs.sounds

/**
 * Wi-Fi tab of the Network page. The radio and the network in use lead as the hero, with
 * its addressing and actions; the scan list and the saved profiles follow as panes (side
 * by side on wide pages); a hidden network is joined through the profile editor.
 */
ContentPage {
    id: root
    forceWidth: false

    // The network in use is the hero, so the list is everything except it. Read through
    // Array.from: the service hands out a QML list, which does not reliably answer to the
    // JS array methods.
    readonly property var otherNetworks: Array.from(Network.friendlyWifiNetworks)
        .filter(network => network && !network.active)

    readonly property bool connected: Network.wifiStatus === "connected" || Network.wifiStatus === "limited"
    readonly property var activeNetwork: Network.active
    readonly property string activeSsid: root.activeNetwork?.ssid ?? ""
    readonly property var activeProfile: Network.savedConnections
        .find(entry => entry.type === "802-11-wireless" && entry.name === root.activeSsid) ?? null
    readonly property bool activeSaved: (root.activeNetwork?.known ?? false) || root.activeProfile !== null

    // Sub-pages belong to the page that owns the tab bar, not to a tab that is
    // unloaded the moment someone switches away from it.
    signal openSubPage(url page)

    // The tab is built when it is opened and destroyed when another one is.
    // Settings can also stay loaded, hidden, after it is closed; the radio has
    // nothing to show then, so the scan follows the window being open too.
    readonly property bool scanWanted: GlobalStates.settingsOpen
    onScanWantedChanged: Network.setWifiScanHolder("settingsWifi", root.scanWanted)
    Component.onCompleted: Network.setWifiScanHolder("settingsWifi", root.scanWanted)
    Component.onDestruction: Network.setWifiScanHolder("settingsWifi", false)

    function editProfile(uuid: string, hidden: bool): void {
        NetworkProfiles.editUuid = uuid;
        NetworkProfiles.editHidden = hidden;
        root.openSubPage(Qt.resolvedUrl("WifiProfileEditor.qml"));
    }

    NetworkMainPane {
        Layout.fillWidth: true
        symbol: "wifi"
        offSymbol: "wifi_off"
        title: Translation.tr("Wi-Fi")
        subtitle: {
            if (!NetworkState.managerAvailable)
                return Translation.tr("NetworkManager is not running");
            if (!NetworkState.hasWifiDevice)
                return Translation.tr("No Wi-Fi adapter");
            if (!Network.wifiEnabled)
                return Translation.tr("Off");
            if (Network.wifiStatus === "connecting")
                return Translation.tr("On · connecting…");
            if (Network.wifiStatus === "limited")
                return Translation.tr("On · %1 has no internet access").arg(root.activeSsid);
            if (root.connected)
                return Translation.tr("On · connected to %1").arg(root.activeSsid);
            return Translation.tr("On · not connected");
        }
        checked: Network.wifiEnabled
        switchEnabled: NetworkState.hasWifiDevice && NetworkState.wifiHardwareEnabled
        onToggled: value => Network.enableWifi(value)

        NoticeBox {
            Layout.fillWidth: true
            visible: !NetworkState.managerAvailable
            materialIcon: "error"
            text: Translation.tr("NetworkManager is not running, so none of this page can act. Start it with `systemctl enable --now NetworkManager`.")
        }

        NoticeBox {
            Layout.fillWidth: true
            visible: NetworkState.managerAvailable && !NetworkState.hasWifiDevice
            materialIcon: "wifi_off"
            text: Translation.tr("No Wi-Fi adapter is available. Either the machine has none, or its driver did not load.")
        }

        NoticeBox {
            Layout.fillWidth: true
            visible: NetworkState.hasWifiDevice && !NetworkState.wifiHardwareEnabled
            materialIcon: "airplanemode_active"
            text: Translation.tr("Wi-Fi is blocked in hardware — by a physical switch, a keyboard toggle, or airplane mode. Software cannot lift that block.")
        }

        // ── the network in use: its name in the title face, the signal as the one number ──
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 4
            visible: root.connected && root.activeNetwork !== null
            spacing: 16

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("Connected network")
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    font.weight: Font.Bold
                    color: Appearance.colors.colOnSurfaceVariant
                }

                StyledText {
                    Layout.fillWidth: true
                    text: root.activeSsid
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    font.family: Appearance.font.family.title
                    font.variableAxes: Appearance.font.variableAxes.titleRounded
                    font.pixelSize: Math.round(Appearance.font.pixelSize.huge * 1.4)
                    color: Appearance.colors.colOnLayer1
                }

                StyledText {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: [root.activeNetwork?.security ?? "", root.activeNetwork?.bandLabel ?? "",
                        root.activeSaved ? Translation.tr("Saved") : ""]
                        .filter(part => part.length > 0).join("  •  ")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }
            }

            ColumnLayout {
                spacing: 0

                StyledText {
                    Layout.alignment: Qt.AlignRight
                    text: Translation.tr("Signal")
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    font.weight: Font.Bold
                    color: Appearance.colors.colOnSurfaceVariant
                }

                StyledText {
                    Layout.alignment: Qt.AlignRight
                    text: `${Network.networkStrength}%`
                    font.family: Appearance.font.family.main
                    font.variableAxes: ({ "wght": 760, "wdth": 40, "ROND": 100 })
                    font.pixelSize: 56
                    color: Appearance.colors.colPrimary
                }
            }
        }

        NoticeBox {
            Layout.fillWidth: true
            visible: root.connected && Network.captivePortal
            materialIcon: "captive_portal"
            text: Translation.tr("This network wants you to sign in before it lets any traffic through.")

            RippleButtonWithIcon {
                materialIcon: "open_in_new"
                mainText: Translation.tr("Open sign-in page")
                onClicked: Network.openPublicWifiPortal()
            }
        }

        StyledText {
            Layout.fillWidth: true
            Layout.topMargin: 4
            text: root.connected ? Translation.tr("Connection details") : Translation.tr("Adapter")
            font.pixelSize: Appearance.font.pixelSize.smallest
            font.weight: Font.Bold
            color: Appearance.colors.colOnSurfaceVariant
            visible: infoGrid.visible
        }

        NetworkInfoGrid {
            id: infoGrid
            entries: {
                const list = [];
                if (root.connected) {
                    const frequency = root.activeNetwork?.frequency ?? 0;
                    list.push({ label: Translation.tr("IPv4 address"), value: Network.ipAddress },
                        { label: Translation.tr("Gateway"), value: Network.gateway },
                        { label: Translation.tr("Subnet mask"), value: Network.subnetMask },
                        { label: Translation.tr("DNS"), value: Network.dns },
                        { label: Translation.tr("Band"), value: frequency > 0
                            ? Translation.tr("%1 (%2 MHz)").arg(root.activeNetwork?.bandLabel ?? "").arg(frequency) : "" },
                        { label: Translation.tr("Access point"), value: root.activeNetwork?.bssid ?? "" },
                        { label: Translation.tr("IPv6 address"), value: Network.ipAddress6 });
                }
                list.push({ label: Translation.tr("Adapter"), value: NetworkState.wifiInterface },
                    { label: Translation.tr("Hardware address"), value: NetworkState.wifiMac });
                return list;
            }
        }

        // The actions wrap and the autoconnect switch drops to its own line on narrow
        // pages, so neither ever pushes the pane wider than the page.
        GridLayout {
            id: actionGrid
            Layout.fillWidth: true
            Layout.topMargin: 4
            visible: root.connected
            columns: actionGrid.width >= 620 ? 2 : 1
            columnSpacing: 8
            rowSpacing: 10

            Flow {
                Layout.fillWidth: true
                spacing: 8

                SoundPaneAction {
                    symbol: "link_off"
                    label: Translation.tr("Disconnect")
                    onClicked: Network.disconnectWifiNetwork()
                }

                SoundPaneAction {
                    symbol: "content_copy"
                    label: Translation.tr("Copy address")
                    enabled: Network.ipAddress.length > 0
                    onClicked: Quickshell.clipboardText = Network.ipAddress
                }

                SoundPaneAction {
                    visible: root.activeSaved
                    danger: true
                    symbol: "delete"
                    label: Translation.tr("Forget")
                    onClicked: Network.forgetWifiNetwork(root.activeSsid)
                }
            }

            RowLayout {
                Layout.alignment: Qt.AlignVCenter
                visible: root.activeProfile !== null
                spacing: 8

                StyledText {
                    text: Translation.tr("Connect automatically")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colOnLayer1
                }

                StyledSwitch {
                    id: autoconnectSwitch
                    checked: root.activeProfile?.autoconnect ?? false
                    Accessible.name: Translation.tr("Connect automatically")
                    onToggled: {
                        NetworkCommands.setAutoconnect(root.activeSsid, autoconnectSwitch.checked,
                            () => Network.refreshSaved());
                        autoconnectSwitch.checked = Qt.binding(() => root.activeProfile?.autoconnect ?? false);
                    }
                }
            }
        }
    }

    // ── what is in range, and what is remembered: side by side when there is room ──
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
            visible: Network.wifiEnabled
            symbol: "wifi_find"
            title: Translation.tr("Available networks")
            subtitle: Network.wifiScanning ? Translation.tr("Scanning…")
                : root.otherNetworks.length === 1 ? Translation.tr("1 network in range")
                : Translation.tr("%1 networks in range").arg(root.otherNetworks.length)
            empty: networkRepeater.count === 0
            emptyText: Network.wifiScanning ? Translation.tr("Looking for networks…") : Translation.tr("No networks found.")
            actions: SoundPaneAction {
                enabled: !Network.wifiScanning
                symbol: "refresh"
                label: Translation.tr("Scan")
                onClicked: Network.rescanWifi()
            }

            Repeater {
                id: networkRepeater
                model: ScriptModel {
                    values: root.otherNetworks
                }

                delegate: WifiNetworkRow {
                    required property WifiAccessPoint modelData
                    required property int index

                    accessPoint: modelData
                    isFirst: index === 0
                    isLast: index === networkRepeater.count - 1
                }
            }
        }

        NetworkListPane {
            id: savedPane
            Layout.fillWidth: true
            Layout.preferredWidth: lists.paneWidth
            Layout.alignment: Qt.AlignTop
            symbol: "bookmark"
            title: Translation.tr("Saved networks")
            subtitle: NetworkProfiles.wifiProfiles.length === 0 ? Translation.tr("Nothing saved yet")
                : Translation.tr("%1 saved").arg(NetworkProfiles.wifiProfiles.length)
            empty: NetworkProfiles.loadedOnce && NetworkProfiles.wifiProfiles.length === 0
            emptyText: Translation.tr("Networks you join are saved here so they can be edited later.")
            actions: [
                SoundPaneAction {
                    symbol: "add"
                    label: Translation.tr("Add network")
                    onClicked: root.editProfile("", false)
                },
                SoundPaneAction {
                    compact: true
                    enabled: !NetworkProfiles.loading
                    symbol: "refresh"
                    label: Translation.tr("Refresh")
                    onClicked: NetworkProfiles.refresh()
                }
            ]

            // Held here rather than in the row: the list is rebuilt after every
            // write, and an open row should survive that.
            property string expandedUuid: ""

            Repeater {
                id: savedRepeater
                model: ScriptModel {
                    values: NetworkProfiles.wifiProfiles
                    objectProp: "uuid"
                }

                delegate: SavedNetworkRow {
                    required property var modelData
                    required property int index

                    profile: modelData
                    isFirst: index === 0
                    isLast: index === savedRepeater.count - 1
                    expanded: savedPane.expandedUuid === modelData.uuid
                    onToggleRequested: {
                        savedPane.expandedUuid = savedPane.expandedUuid === modelData.uuid
                            ? "" : modelData.uuid;
                    }
                    onEditRequested: root.editProfile(modelData.uuid, false)
                }
            }
        }
    }

    SoundTile {
        Layout.fillWidth: true
        enabled: NetworkState.hasWifiDevice
        symbol: "visibility_off"
        title: Translation.tr("Hidden network")
        summary: Translation.tr("Join a network that does not broadcast its name")
        switchable: false
        configurable: true
        onConfigureRequested: root.editProfile("", true)
    }
}
