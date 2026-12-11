pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking as QNet
import qs.services
import qs.modules.common

/**
 * Whether this machine can actually run a Wi-Fi hotspot, and the profile it
 * runs from.
 *
 * NetworkManager accepts a shared connection on a machine that cannot serve
 * one: sharing spawns dnsmasq, which is not a dependency of the package, and
 * the radio decides whether an access point may run beside the connection being
 * shared. Both are probed up front so the page can say what will not work
 * before anyone tries it, rather than leaving a hotspot that associates clients
 * and then hands them nothing.
 *
 * Everything the hotspot is lives in NetworkManager rather than in the shell's
 * own config, so the hotspot configured here is the one nmcli sees.
 */
Singleton {
    id: root

    readonly property string profileName: "ii-hotspot"

    property var capabilities: ({})
    property var dependencies: ({})
    property int concurrentChannels: 0
    property bool environmentRead: false
    property bool capabilitiesRead: false
    property string activeInterface: ""
    property string activeBand: ""
    property var profile: null
    property bool profileRead: false
    property var stations: []
    property bool busy: false
    property string lastError: ""

    readonly property bool probed: root.environmentRead && root.capabilitiesRead
    readonly property string interfaceName: NetworkState.wifiInterface

    readonly property bool apCapable: root.capabilities.ap === true
    readonly property bool band24Capable: root.capabilities["2ghz"] === true
    readonly property bool band5Capable: root.capabilities["5ghz"] === true
    readonly property bool dnsmasqAvailable: root.dependencies.dnsmasq === true
    readonly property bool firewallAvailable: root.dependencies.iptables === true
        || root.dependencies.nft === true
    readonly property bool iwAvailable: root.dependencies.iw === true
    readonly property bool hostapdAvailable: root.dependencies.hostapd === true
    readonly property bool pkexecAvailable: root.dependencies.pkexec === true

    // A radio that can hold one channel at a time has to put the access point
    // on whatever channel the client connection already uses, so the band is
    // not free to choose while that connection is up.
    readonly property bool concurrentCapable: root.concurrentChannels > 0

    readonly property bool supported: NetworkState.hasWifiDevice && root.apCapable
    readonly property bool ready: root.supported && root.dnsmasqAvailable && root.firewallAvailable
    readonly property bool active: root.activeInterface.length > 0
    // What the shell's indicators follow: a NetworkManager access point on the
    // adapter, or the hostapd one hotspot.sh runs beside a client connection.
    readonly property bool running: NetworkState.accessPointMode || root.active
    // "start" or "stop" while one is in flight, for the page to say what it waits on.
    property string operation: ""
    // Capability probes cost several processes; only the Settings page needs
    // them, so the shell's indicators never pay for them.
    property bool probeWanted: false
    readonly property bool wifiClientConnected: NetworkState.wifiConnected && !NetworkState.accessPointMode
    // Beside a live client connection NetworkManager cannot run the access
    // point (wpa_supplicant forces the second interface into station mode), so
    // hotspot.sh runs hostapd on it instead, as root through pkexec.
    readonly property bool concurrentReady: root.concurrentCapable && root.iwAvailable
        && root.hostapdAvailable && root.pkexecAvailable
    readonly property bool canStart: root.ready && (!root.wifiClientConnected || root.concurrentReady)
    readonly property string clientNetwork: NetworkState.wifiConnected ? NetworkState.wifiNetworkName : ""

    // What the hotspot would actually share. A second adapter is the good case;
    // sharing the one radio that is also serving the client connection is the
    // common one, and the reason the channel constraint above matters.
    readonly property var uplinkDevice: NetworkState.devices.find(device => device.connected
        && device.name !== root.interfaceName
        && device.name !== root.activeInterface
        && device.name !== NetworkCommands.hotspotInterface
        && (device.type === QNet.DeviceType.Wired || device.type === QNet.DeviceType.Wifi)) ?? null
    readonly property bool sharesOwnRadio: !root.uplinkDevice && root.wifiClientConnected
    readonly property string uplinkName: root.uplinkDevice?.name
        ?? (root.sharesOwnRadio ? root.interfaceName : "")

    function bandLabel(band: string): string {
        if (band === "bg")
            return Translation.tr("2.4 GHz");
        if (band === "a")
            return Translation.tr("5 GHz");
        return Translation.tr("Automatic");
    }

    function securityOf(keyMgmt: string): string {
        if (keyMgmt === "sae")
            return "sae";
        if (keyMgmt.length === 0)
            return "open";
        return "wpa-psk";
    }

    // nmcli puts the useful sentence on the first line and the D-Bus path on the
    // rest, and prefixes it with a word the page already says in its own voice.
    function errorText(text: string): string {
        const first = (text ?? "").trim().split("\n")[0] ?? "";
        return first.replace(/^Error:\s*/, "");
    }

    function probeEnvironment(): void {
        NetworkCommands.readHotspotDeps(deps => {
            root.dependencies = deps;
            root.environmentRead = true;
        });
    }

    function ensureProbed(): void {
        if (root.probeWanted)
            return;
        root.probeWanted = true;
        root.probeEnvironment();
        root.probeDevice();
    }

    function probeDevice(): void {
        const ifname = root.interfaceName;
        root.concurrentChannels = 0;
        // No adapter is an answer too; waiting for one would spin forever.
        if (ifname.length === 0) {
            root.capabilities = ({});
            root.capabilitiesRead = true;
            return;
        }
        root.capabilitiesRead = false;
        NetworkCommands.readWifiCapabilities(ifname, caps => {
            if (ifname === root.interfaceName)
                root.capabilities = caps;
        });
        NetworkCommands.readHotspotChannels(ifname, channels => {
            if (ifname !== root.interfaceName)
                return;
            root.concurrentChannels = channels;
            root.capabilitiesRead = true;
        });
    }

    function refreshStatus(): void {
        NetworkCommands.readHotspotStatus(concurrent => {
            if (!concurrent && root.activeInterface === NetworkCommands.hotspotInterface)
                root.refreshProfile();
        });
    }

    // The hotspot runs either as the NetworkManager profile on an idle adapter
    // or as hotspot.sh's hostapd beside a client connection; both are read.
    function refreshProfile(callback = null): void {
        NetworkCommands.readHotspotProfiles(rows => {
            root.profile = rows.find(entry => entry.name === root.profileName)
                ?? rows.find(entry => entry.activeInterface.length > 0) ?? (rows[0] ?? null);
            NetworkCommands.readHotspotStatus(concurrent => {
                root.activeBand = concurrent?.band ?? (root.profile?.activeInterface ? root.profile.band : "");
                root.activeInterface = concurrent?.interfaceName ?? root.profile?.activeInterface ?? "";
                root.profileRead = true;
                if (callback)
                    callback();
            });
        });
    }

    function refreshStations(): void {
        if (!root.active || !root.iwAvailable) {
            root.stations = [];
            return;
        }
        const ifname = root.activeInterface;
        NetworkCommands.readStations(ifname, rows => {
            if (ifname === root.activeInterface)
                root.stations = rows;
        });
    }

    /**
     * The settings dictionary one hotspot profile is built from. `options` takes
     * ssid, security ("open", "wpa-psk", "sae"), band ("", "bg", "a") and
     * hidden.
     */
    function settingsFor(options: var): var {
        const settings = {
            "802-11-wireless.mode": "ap",
            "802-11-wireless.band": options.band ?? "",
            "802-11-wireless.hidden": options.hidden ? "yes" : "no",
            "ipv4.method": "shared",
            "ipv6.method": "ignore",
            "connection.autoconnect": "no"
        };
        if ((options.security ?? "wpa-psk") === "open")
            return settings;
        settings["802-11-wireless-security.key-mgmt"] = options.security === "sae" ? "sae" : "wpa-psk";
        // Left to itself NetworkManager will offer TKIP to anything that asks
        // for it, which drags the whole access point down to WPA1 rates.
        settings["802-11-wireless-security.proto"] = "rsn";
        settings["802-11-wireless-security.pairwise"] = "ccmp";
        settings["802-11-wireless-security.group"] = "ccmp";
        return settings;
    }

    function save(options: var, secret: string, startAfter: bool, callback = null): void {
        root.busy = true;
        root.lastError = "";
        const settings = root.settingsFor(options);
        const open = (options.security ?? "wpa-psk") === "open";
        if (!root.profile) {
            NetworkCommands.addHotspotProfile(root.profileName, options.ssid, "", settings,
                open ? "" : secret, (code, out, err) => {
                    // The new uuid is only ever reported in the success line.
                    const match = out.match(/\(([0-9a-fA-F-]{36})\)/);
                    root.afterSave(code, err, startAfter && match ? match[1] : "", callback);
                });
            return;
        }
        settings["802-11-wireless.ssid"] = options.ssid;
        // An empty key-mgmt is rejected rather than cleared, so an access point
        // that loses its password has to lose the whole security group.
        if (open)
            NetworkCommands.removeSetting(root.profile.uuid, "802-11-wireless-security");
        const uuid = root.profile.uuid;
        NetworkCommands.modifyProfileWithSecret(uuid, open ? "" : "802-11-wireless-security.psk", secret,
            settings, (code, out, err) => root.afterSave(code, err, startAfter ? uuid : "", callback));
    }

    function afterSave(code: int, err: string, startUuid: string, callback): void {
        root.refreshProfile();
        NetworkProfiles.refresh();
        if (code !== 0) {
            root.busy = false;
            root.lastError = root.errorText(err);
            if (callback)
                callback(false);
            return;
        }
        if (startUuid.length === 0) {
            root.busy = false;
            if (callback)
                callback(true);
            return;
        }
        root.start(startUuid, callback);
    }

    function start(uuid: string, callback = null): void {
        root.busy = true;
        root.operation = "start";
        root.lastError = "";
        NetworkCommands.runHotspot("start", uuid, root.interfaceName,
            (code, out, err) => root.finishOperation(code, err, callback));
    }

    function stop(callback = null): void {
        if (!root.profile)
            return;
        root.busy = true;
        root.operation = "stop";
        root.lastError = "";
        NetworkCommands.runHotspot("stop", root.profile.uuid, "",
            (code, out, err) => root.finishOperation(code, err, callback));
    }

    function finishOperation(code: int, err: string, callback): void {
        root.lastError = code === 0 ? "" : root.errorText(err);
        NetworkProfiles.refresh();
        root.refreshProfile(() => {
            root.busy = false;
            root.operation = "";
            if (callback)
                callback(code === 0);
        });
        // Settings runs in its own process; tell the shell's indicators too.
        Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "hotspot", "refresh"]);
    }

    function forget(callback = null): void {
        if (!root.profile)
            return;
        const uuid = root.profile.uuid;
        root.busy = true;
        root.lastError = "";
        NetworkCommands.runHotspot("stop", uuid, "", (code, out, err) => {
            if (code !== 0) {
                root.finishOperation(code, err, callback);
                return;
            }
            NetworkCommands.deleteProfileUuid(uuid,
                (deleteCode, output, error) => root.finishOperation(deleteCode, error, callback));
        });
    }

    onInterfaceNameChanged: {
        if (root.probeWanted)
            root.probeDevice();
    }

    IpcHandler {
        target: "hotspot"

        function refresh(): void {
            root.refreshProfile();
        }

        function stop(): void {
            root.stop();
        }
    }
    onActiveInterfaceChanged: root.refreshStations()

    Connections {
        target: NetworkState
        function onConnectedAccessPointChanged(): void { root.refreshProfile(); }
    }

    Connections {
        target: NetworkFallback
        function onProbed(): void {
            if (NetworkState.wifiFromNmcli)
                root.refreshProfile();
        }
    }

    // Stations come and go without announcing it, and there is no signal for
    // them; this only runs while the access point is actually up.
    Timer {
        id: stationTimer
        running: root.active
        interval: 5000
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            root.refreshStations();
            // NetworkManager announces its own access point going away; the
            // hostapd one (a radio roaming off the channel, say) does not.
            if (!root.busy && root.activeInterface === NetworkCommands.hotspotInterface)
                root.refreshStatus();
        }
    }

    Component.onCompleted: root.refreshProfile()
}
