import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.settings.configs.network
import qs.modules.settings.configs.sounds

/**
 * Wired tab of the Network page: the Ethernet ports and the addressing of whichever one
 * is up as the hero, then the profiles saved for them.
 *
 * The tab only exists while a wired device does, so nothing here has to explain
 * a machine with no socket. What it does have to explain is a socket that is
 * present and still carrying nothing, which is the normal wired failure.
 */
ContentPage {
    id: root
    forceWidth: false

    // Sub-pages belong to the page that owns the tab bar, not to a tab that is
    // unloaded the moment someone switches away from it.
    signal openSubPage(url page)

    property var ipConfig: ({})

    readonly property string ifname: NetworkState.wiredInterface
    readonly property bool anyLink: NetworkState.wiredHasLink
    readonly property bool anyUnmanaged: NetworkState.wiredDevices.some(device => !device.nmManaged)

    function editProfile(uuid: string): void {
        NetworkProfiles.editUuid = uuid;
        root.openSubPage(Qt.resolvedUrl("WiredProfileEditor.qml"));
    }

    function refreshIp(): void {
        if (!NetworkState.wiredConnected) {
            root.ipConfig = ({});
            return;
        }
        NetworkCommands.readIpConfig(root.ifname, config => root.ipConfig = config);
    }

    Connections {
        target: NetworkState

        function onWiredConnectedChanged(): void {
            root.refreshIp();
        }
    }

    Component.onCompleted: root.refreshIp()

    NetworkMainPane {
        id: portPane
        Layout.fillWidth: true
        symbol: "settings_ethernet"
        title: Translation.tr("Ethernet ports")
        subtitle: {
            if (!NetworkState.managerAvailable)
                return Translation.tr("NetworkManager is not running");
            if (NetworkState.wiredConnected) {
                const name = NetworkState.wiredNetwork?.name ?? "";
                return NetworkState.wiredLinkSpeed > 0
                    ? Translation.tr("Connected · %1 · %2 Mb/s").arg(name).arg(NetworkState.wiredLinkSpeed)
                    : Translation.tr("Connected · %1").arg(name);
            }
            return root.anyLink ? Translation.tr("Cable plugged in · not connected") : Translation.tr("No cable plugged in");
        }
        checked: NetworkState.wiredConnected
        switchVisible: false

        // Held here rather than in the row so an open port survives the list
        // being rebuilt when a cable moves.
        property string expandedName: ""

        NoticeBox {
            Layout.fillWidth: true
            visible: !NetworkState.managerAvailable
            materialIcon: "error"
            text: Translation.tr("NetworkManager is not running, so none of this page can act. Start it with `systemctl enable --now NetworkManager`.")
        }

        NoticeBox {
            Layout.fillWidth: true
            visible: NetworkState.managerAvailable && !NetworkState.hasWiredDevice
            materialIcon: "cable"
            text: Translation.tr("The wired port is gone. A USB or dock adapter was unplugged, or its driver was unloaded.")
        }

        NoticeBox {
            Layout.fillWidth: true
            visible: NetworkState.hasWiredDevice && !root.anyLink
            materialIcon: "power_off"
            text: Translation.tr("No cable is plugged in. The port is there and working — nothing is on the other end of it.")
        }

        NoticeBox {
            Layout.fillWidth: true
            visible: root.anyUnmanaged
            materialIcon: "block"
            text: Translation.tr("A port is set to unmanaged, so NetworkManager will not address it no matter which profile is saved for it. Open the port below to hand it back.")
        }

        NoticeBox {
            Layout.fillWidth: true
            visible: NetworkState.wiredConnected && NetworkState.limited
            materialIcon: "public_off"
            text: Translation.tr("The cable is up and carrying traffic, but nothing on the far side is answering for the internet. %1.").arg(NetworkState.connectivityLabel(NetworkState.connectivity))
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4

            Repeater {
                id: portRepeater
                model: ScriptModel {
                    values: NetworkState.wiredDevices
                    objectProp: "name"
                }

                delegate: WiredDeviceRow {
                    required property var modelData
                    required property int index

                    device: modelData
                    isFirst: index === 0
                    isLast: index === portRepeater.count - 1
                    expanded: portPane.expandedName === modelData.name
                    onToggleRequested: {
                        portPane.expandedName = portPane.expandedName === modelData.name
                            ? "" : modelData.name;
                    }
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            Layout.topMargin: 4
            visible: NetworkState.wiredConnected
            text: Translation.tr("Addressing")
            font.pixelSize: Appearance.font.pixelSize.smallest
            font.weight: Font.Bold
            color: Appearance.colors.colOnSurfaceVariant
        }

        NetworkInfoGrid {
            visible: NetworkState.wiredConnected && shown.length > 0
            entries: [
                { label: Translation.tr("Connection"), value: NetworkState.wiredNetwork?.name ?? "" },
                { label: Translation.tr("Port"), value: root.ifname },
                { label: Translation.tr("Link speed"), value: NetworkState.wiredLinkSpeed > 0
                    ? Translation.tr("%1 Mb/s").arg(NetworkState.wiredLinkSpeed) : "" },
                { label: Translation.tr("IPv4 address"), value: root.ipConfig.address ?? "" },
                { label: Translation.tr("Subnet mask"), value: NetworkCommands.prefixToMask(root.ipConfig.prefix ?? 0) },
                { label: Translation.tr("Gateway"), value: root.ipConfig.gateway ?? "" },
                { label: Translation.tr("DNS"), value: (root.ipConfig.dns ?? []).join(" / ") },
                { label: Translation.tr("IPv6 address"), value: root.ipConfig.address6 ?? "" }
            ]
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 4
            visible: NetworkState.wiredConnected
            spacing: 8

            SoundPaneAction {
                symbol: "refresh"
                label: Translation.tr("Refresh")
                onClicked: root.refreshIp()
            }

            SoundPaneAction {
                enabled: (root.ipConfig.address ?? "").length > 0
                symbol: "content_copy"
                label: Translation.tr("Copy address")
                onClicked: Quickshell.clipboardText = root.ipConfig.address
            }

            Item {
                Layout.fillWidth: true
            }
        }
    }

    NetworkListPane {
        id: savedPane
        Layout.fillWidth: true
        symbol: "bookmark"
        title: Translation.tr("Saved connections")
        subtitle: NetworkProfiles.wiredProfiles.length === 0 ? Translation.tr("Nothing saved yet")
            : Translation.tr("%1 saved").arg(NetworkProfiles.wiredProfiles.length)
        description: Translation.tr("NetworkManager makes a default profile the first time a cable appears, so a port that just works usually has one here already. A second profile is worth having when a particular network needs a fixed address or 802.1X.")
        actions: [
            SoundPaneAction {
                symbol: "add"
                label: Translation.tr("Add connection")
                onClicked: root.editProfile("")
            },
            SoundPaneAction {
                compact: true
                enabled: !NetworkProfiles.loading
                symbol: "refresh"
                label: Translation.tr("Refresh")
                onClicked: NetworkProfiles.refresh()
            }
        ]

        property string expandedUuid: ""

        Repeater {
            id: savedRepeater
            model: ScriptModel {
                values: NetworkProfiles.wiredProfiles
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
                onEditRequested: root.editProfile(modelData.uuid)
            }
        }
    }
}
