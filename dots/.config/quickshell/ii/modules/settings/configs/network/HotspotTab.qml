import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.settings.configs.network
import qs.modules.settings.configs.sounds

/**
 * Hotspot tab: turns the machine into an access point, and says up front which
 * parts of that it cannot do.
 *
 * The checks in the hero are the whole point of the tab. NetworkManager
 * will build a shared connection on a machine with no DHCP server and no
 * firewall backend, and the access point then associates clients and hands them
 * nothing — a failure that looks like a broken router rather than a missing
 * package.
 */
ContentPage {
    id: root
    forceWidth: false

    property string securityValue: "wpa-psk"
    property string bandValue: ""
    property bool hiddenValue: false
    property bool revealPassword: false
    property bool profileLoaded: false
    property string errorText: ""

    readonly property bool openNetwork: root.securityValue === "open"
    readonly property bool hasProfile: Hotspot.profile !== null
    readonly property bool waiting: Hotspot.busy || !Hotspot.probed
    readonly property string busyText: Hotspot.operation === "start"
        ? (Hotspot.wifiClientConnected ? Translation.tr("Waiting for administrator approval…") : Translation.tr("Starting…"))
        : Hotspot.operation === "stop" ? Translation.tr("Stopping…") : Translation.tr("Saving…")

    // Connection sharing is an optional dependency everywhere, and the package
    // that carries it is not called the same thing everywhere either.
    function installCommandFor(value: string): string {
        const distro = String(value || "").toLowerCase();
        if (["arch", "artix", "manjaro", "endeavouros", "cachyos"].indexOf(distro) >= 0)
            return "yay -S dnsmasq";
        if (["fedora", "rhel", "centos", "rocky", "almalinux"].indexOf(distro) >= 0)
            return "sudo dnf install dnsmasq";
        // dnsmasq-base is the one NetworkManager drives. The full dnsmasq
        // package also starts a system resolver that fights it for port 53.
        if (["debian", "ubuntu", "linuxmint", "pop", "popos", "zorin", "elementary", "kali", "raspbian"].indexOf(distro) >= 0)
            return "sudo apt install dnsmasq-base";
        if (["opensuse", "opensuse-tumbleweed", "opensuse-leap", "suse"].indexOf(distro) >= 0)
            return "sudo zypper install dnsmasq";
        return "# Install the dnsmasq package for " + (SystemInfo.distroName || "your distribution");
    }

    readonly property string installCommand: root.installCommandFor(SystemInfo.distroId)

    // hostapd carries the same name everywhere; only the package manager differs.
    function hostapdInstallCommandFor(value: string): string {
        const distro = String(value || "").toLowerCase();
        if (["arch", "artix", "manjaro", "endeavouros", "cachyos"].indexOf(distro) >= 0)
            return "sudo pacman -S hostapd";
        if (["fedora", "rhel", "centos", "rocky", "almalinux"].indexOf(distro) >= 0)
            return "sudo dnf install hostapd";
        if (["debian", "ubuntu", "linuxmint", "pop", "popos", "zorin", "elementary", "kali", "raspbian"].indexOf(distro) >= 0)
            return "sudo apt install hostapd";
        if (["opensuse", "opensuse-tumbleweed", "opensuse-leap", "suse"].indexOf(distro) >= 0)
            return "sudo zypper install hostapd";
        return "# Install the hostapd package for " + (SystemInfo.distroName || "your distribution");
    }

    readonly property string hostapdInstallCommand: root.hostapdInstallCommandFor(SystemInfo.distroId)
    readonly property bool concurrentBlocked: Hotspot.probed && Hotspot.ready && Hotspot.wifiClientConnected
        && !Hotspot.active && !Hotspot.concurrentReady

    function dataLabel(bytes: real): string {
        if (bytes < 1024)
            return Translation.tr("%1 B").arg(bytes);
        const units = ["kB", "MB", "GB", "TB"];
        let value = bytes / 1024;
        let unit = 0;
        while (value >= 1024 && unit < units.length - 1) {
            value /= 1024;
            unit++;
        }
        return `${value.toFixed(1)} ${units[unit]}`;
    }

    function loadProfile(): void {
        const profile = Hotspot.profile;
        if (!profile)
            return;
        ssidRow.field.text = profile.ssid;
        root.hiddenValue = profile.hidden;
        root.bandValue = profile.band;
        root.securityValue = Hotspot.securityOf(profile.keyMgmt);
        root.profileLoaded = true;
    }

    /**
     * A pre-shared key shorter than 8 characters is refused by the radio rather
     * than by NetworkManager, so the access point comes up and no client can
     * ever join it.
     */
    function apply(startAfter: bool): void {
        root.errorText = "";
        if (ssidRow.field.text.length === 0) {
            root.errorText = Translation.tr("The hotspot needs a name.");
            return;
        }
        const secret = passwordRow.field.text;
        const needsSecret = !root.openNetwork && (!root.hasProfile || secret.length > 0);
        if (needsSecret && (secret.length < 8 || secret.length > 63)) {
            root.errorText = Translation.tr("The password has to be between 8 and 63 characters.");
            return;
        }
        Hotspot.save({
            ssid: ssidRow.field.text,
            security: root.securityValue,
            band: root.bandValue,
            hidden: root.hiddenValue
        }, secret, startAfter, () => passwordRow.field.text = "");
    }

    Connections {
        target: Hotspot

        // The profile arrives a moment after the page does, and it should not
        // land on top of something already being typed.
        function onProfileChanged(): void {
            if (!root.profileLoaded)
                root.loadProfile();
        }
    }

    Component.onCompleted: {
        Hotspot.ensureProbed();
        Hotspot.refreshProfile();
        root.loadProfile();
    }

    component HelperBox: HelperCodeBox {
        Layout.fillWidth: true
        topLeftRadius: Appearance.rounding.large
        topRightRadius: Appearance.rounding.large
        bottomLeftRadius: Appearance.rounding.large
        bottomRightRadius: Appearance.rounding.large
        icon: "terminal"
    }

    NetworkMainPane {
        Layout.fillWidth: true
        symbol: "wifi_tethering"
        offSymbol: "portable_wifi_off"
        title: Translation.tr("Hotspot")
        subtitle: {
            if (Hotspot.busy)
                return root.busyText;
            if (!Hotspot.probed)
                return Translation.tr("Checking what this machine can do…");
            if (!Hotspot.supported)
                return Translation.tr("Not available on this machine");
            const name = Hotspot.profile?.ssid ?? "";
            if (Hotspot.active) {
                const band = Hotspot.bandLabel(Hotspot.activeBand);
                return Hotspot.uplinkName.length > 0
                    ? Translation.tr("Sharing %1 as “%2” · %3").arg(Hotspot.uplinkName).arg(name).arg(band)
                    : Translation.tr("On as “%1” · nothing to share").arg(name);
            }
            if (!root.hasProfile)
                return Translation.tr("Not set up yet. Name it below, then save.");
            return Translation.tr("Off · “%1” is ready").arg(name);
        }
        checked: Hotspot.active
        busy: Hotspot.busy
        switchEnabled: root.hasProfile && !root.waiting && (Hotspot.active || Hotspot.canStart)
        onToggled: value => {
            if (value)
                Hotspot.start(Hotspot.profile?.uuid ?? "");
            else
                Hotspot.stop();
        }

        NoticeBox {
            Layout.fillWidth: true
            visible: !NetworkState.managerAvailable
            materialIcon: "error"
            text: Translation.tr("NetworkManager is not running, so no hotspot can be started. Start it with `systemctl enable --now NetworkManager`.")
        }

        NoticeBox {
            Layout.fillWidth: true
            visible: NetworkState.managerAvailable && !NetworkState.hasWifiDevice
            materialIcon: "wifi_off"
            text: Translation.tr("No Wi-Fi adapter is available, so there is nothing to run an access point on.")
        }

        NoticeBox {
            Layout.fillWidth: true
            visible: Hotspot.probed && NetworkState.hasWifiDevice && !Hotspot.apCapable
            materialIcon: "block"
            text: Translation.tr("This adapter cannot act as an access point. That is a limit of the chipset or its driver, and no setting here can lift it.")
        }

        HelperBox {
            visible: Hotspot.probed && Hotspot.supported && !Hotspot.dnsmasqAvailable
            title: Translation.tr("dnsmasq is missing")
            text: Translation.tr("NetworkManager hands out addresses on a shared connection through dnsmasq, which it does not depend on. Without it the hotspot starts, devices join, and none of them get an address or a name server.")
            codeSnippet: root.installCommand
        }

        NoticeBox {
            Layout.fillWidth: true
            visible: Hotspot.probed && Hotspot.supported && !Hotspot.firewallAvailable
            materialIcon: "shield"
            text: Translation.tr("Neither iptables nor nftables is installed, so NetworkManager cannot set up the address translation a shared connection needs.")
        }

        NoticeBox {
            Layout.fillWidth: true
            visible: root.concurrentBlocked && !Hotspot.concurrentCapable
            materialIcon: "warning"
            text: Translation.tr("This adapter cannot run an access point while it stays connected to \"%1\". Disconnect from it, or plug in a cable, and the hotspot can start on its own.").arg(Hotspot.clientNetwork)
        }

        HelperBox {
            visible: root.concurrentBlocked && Hotspot.concurrentCapable && !Hotspot.hostapdAvailable
            title: Translation.tr("hostapd is missing")
            text: Translation.tr("This adapter can share \"%1\" without leaving it, but NetworkManager cannot drive that setup, so the access point runs through hostapd. Install it, or disconnect from the network to start a regular hotspot.").arg(Hotspot.clientNetwork)
            codeSnippet: root.hostapdInstallCommand
        }

        NoticeBox {
            Layout.fillWidth: true
            visible: root.concurrentBlocked && Hotspot.concurrentCapable && Hotspot.hostapdAvailable
                && (!Hotspot.pkexecAvailable || !Hotspot.iwAvailable)
            materialIcon: "warning"
            text: Translation.tr("Sharing \"%1\" without leaving it needs %2, which is not installed.").arg(Hotspot.clientNetwork)
                .arg(!Hotspot.pkexecAvailable ? "pkexec (polkit)" : "iw")
        }

        NoticeBox {
            Layout.fillWidth: true
            visible: Hotspot.probed && Hotspot.ready && Hotspot.wifiClientConnected && Hotspot.concurrentReady
                && !Hotspot.active
            materialIcon: "info"
            text: Translation.tr("You stay connected to \"%1\" while sharing it. The hotspot uses the same channel as that network, so the band picked below is ignored, and starting it asks for administrator approval.").arg(Hotspot.clientNetwork)
        }

        NoticeBox {
            Layout.fillWidth: true
            visible: Hotspot.lastError.length > 0
            materialIcon: "error"
            text: Translation.tr("The hotspot could not be changed: %1").arg(Hotspot.lastError)
        }

        NetworkInfoGrid {
            entries: [
                { label: Translation.tr("Network name"), value: Hotspot.profile?.ssid ?? "" },
                {
                    label: Translation.tr("Sharing"),
                    value: Hotspot.uplinkName.length === 0 ? Translation.tr("Nothing — no connection to share")
                        : Hotspot.sharesOwnRadio ? Translation.tr("%1 (the same radio)").arg(Hotspot.uplinkName)
                        : Hotspot.uplinkName
                },
                { label: Translation.tr("Adapter"), value: Hotspot.activeInterface || Hotspot.interfaceName },
                { label: Translation.tr("Band in use"), value: Hotspot.active ? Hotspot.bandLabel(Hotspot.activeBand) : "" }
            ]
        }
    }

    NetworkListPane {
        Layout.fillWidth: true
        visible: Hotspot.active
        symbol: "devices"
        title: Translation.tr("Connected devices")
        subtitle: !Hotspot.iwAvailable ? Translation.tr("Unknown without iw")
            : Hotspot.stations.length === 0 ? Translation.tr("Nothing has joined yet")
            : Translation.tr("%1 connected").arg(Hotspot.stations.length)
        description: Hotspot.iwAvailable ? ""
            : Translation.tr("Listing the devices on the hotspot needs the iw tool, which is not installed. The hotspot itself works without it.")
        empty: Hotspot.stations.length === 0
        emptyText: Hotspot.iwAvailable ? Translation.tr("Devices show up here as soon as they join.") : ""

        Repeater {
            id: stationRepeater
            model: ScriptModel {
                values: Hotspot.stations
                objectProp: "mac"
            }

            delegate: Rectangle {
                id: station
                required property var modelData
                required property int index
                readonly property real outer: Appearance.rounding.normal
                readonly property real inner: Appearance.rounding.verysmall

                Layout.fillWidth: true
                implicitHeight: 58
                topLeftRadius: station.index === 0 ? station.outer : station.inner
                topRightRadius: station.index === 0 ? station.outer : station.inner
                bottomLeftRadius: station.index === stationRepeater.count - 1 ? station.outer : station.inner
                bottomRightRadius: station.index === stationRepeater.count - 1 ? station.outer : station.inner
                color: Appearance.colors.colLayer2

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    spacing: 12

                    MaterialSymbol {
                        text: "devices_other"
                        iconSize: 24
                        color: Appearance.colors.colOnLayer2
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1

                        StyledText {
                            Layout.fillWidth: true
                            text: station.modelData.mac
                            elide: Text.ElideRight
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnLayer2
                        }

                        StyledText {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: {
                                const parts = [];
                                if (station.modelData.signal !== 0)
                                    parts.push(Translation.tr("%1 dBm").arg(station.modelData.signal));
                                parts.push(Translation.tr("%1 down").arg(root.dataLabel(station.modelData.txBytes)));
                                parts.push(Translation.tr("%1 up").arg(root.dataLabel(station.modelData.rxBytes)));
                                return parts.join("  •  ");
                            }
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colSubtext
                        }
                    }
                }
            }
        }
    }

    AppSettingsSection {
        Layout.topMargin: 12
        enabled: Hotspot.supported
        title: Translation.tr("Access point")
        symbol: "router"

        AppFieldRow {
            id: ssidRow
            symbol: "badge"
            title: Translation.tr("Name")
            placeholder: Translation.tr("Hotspot name (SSID)")
        }

        AppChoiceRow {
            symbol: "lock"
            title: Translation.tr("Security")
            description: root.openNetwork ? Translation.tr("An open hotspot lets anyone in range join and read the traffic of everyone on it.")
                : root.securityValue === "sae" ? Translation.tr("WPA3 keeps out devices that only speak WPA2 — most phones from before 2019, and a lot of printers and consoles.")
                : ""
            currentValue: root.securityValue
            options: [
                { "label": Translation.tr("WPA2"), "value": "wpa-psk", "icon": "lock" },
                { "label": Translation.tr("WPA3"), "value": "sae", "icon": "enhanced_encryption" },
                { "label": Translation.tr("Open"), "value": "open", "icon": "lock_open" }
            ]
            onSelected: value => root.securityValue = value
        }

        AppFieldRow {
            id: passwordRow
            visible: !root.openNetwork
            symbol: "password"
            title: Translation.tr("Password")
            description: root.hasProfile ? Translation.tr("Leave empty to keep the stored password.") : ""
            placeholder: Translation.tr("8 to 63 characters")
            field.echoMode: root.revealPassword ? TextInput.Normal : TextInput.Password

            SoundPaneAction {
                compact: true
                symbol: root.revealPassword ? "visibility_off" : "visibility"
                label: root.revealPassword ? Translation.tr("Hide password") : Translation.tr("Show password")
                onClicked: root.revealPassword = !root.revealPassword
            }
        }

        AppChoiceRow {
            symbol: "settings_input_antenna"
            title: Translation.tr("Band")
            description: Translation.tr("2.4 GHz reaches further and through more walls; 5 GHz is faster and much less crowded.")
            currentValue: root.bandValue
            options: {
                const entries = [{ "label": Translation.tr("Automatic"), "value": "", "icon": "auto_mode" }];
                if (!Hotspot.probed || Hotspot.band24Capable)
                    entries.push({ "label": Translation.tr("2.4 GHz"), "value": "bg" });
                if (!Hotspot.probed || Hotspot.band5Capable)
                    entries.push({ "label": Translation.tr("5 GHz"), "value": "a" });
                return entries;
            }
            onSelected: value => root.bandValue = value
        }

        AppToggleRow {
            symbol: "visibility_off"
            title: Translation.tr("Do not broadcast the name")
            description: Translation.tr("Devices then have to type the name to join.")
            checked: root.hiddenValue
            onToggled: value => root.hiddenValue = value
        }
    }

    NoticeBox {
        Layout.fillWidth: true
        visible: root.errorText.length > 0
        materialIcon: "error"
        text: root.errorText
    }

    RowLayout {
        Layout.fillWidth: true
        enabled: Hotspot.supported
        spacing: 8

        SoundPaneAction {
            enabled: !root.waiting
            symbol: "save"
            label: Translation.tr("Save")
            onClicked: root.apply(false)
        }

        SoundPaneAction {
            primary: true
            enabled: !root.waiting && Hotspot.canStart
            symbol: "wifi_tethering"
            label: Hotspot.active ? Translation.tr("Save and restart") : Translation.tr("Save and start")
            onClicked: root.apply(true)
        }

        Item {
            Layout.fillWidth: true
        }

        SoundPaneAction {
            visible: root.hasProfile
            enabled: !root.waiting
            danger: true
            symbol: "delete"
            label: Translation.tr("Remove")
            onClicked: Hotspot.forget()
        }
    }
}
