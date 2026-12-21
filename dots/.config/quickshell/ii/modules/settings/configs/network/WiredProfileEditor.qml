import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.settings.configs.network
import qs.modules.settings.configs.sounds

/**
 * The saved wired profile editor.
 *
 * Which profile it edits comes from NetworkProfiles.editUuid, because a
 * sub-page is loaded by URL and a URL cannot carry an argument. An empty uuid
 * means a new profile is being created.
 *
 * Wired 802.1X is the same supplicant as the wireless kind with no radio in
 * front of it, so the fields match — but there is no key management to pick,
 * because the switch either asks for a certificate or it does not.
 */
ContentPage {
    id: root

    property bool showBackButton: false
    signal goBack()

    forceWidth: false

    readonly property string uuid: NetworkProfiles.editUuid
    readonly property bool createMode: root.uuid.length === 0
    property var original: ({})
    property bool loaded: false
    property bool busy: false
    property string errorText: ""
    // What collect() gave for the profile as loaded. Comparing against it rather
    // than against nmcli's text ignores how nmcli prints values (an MTU of
    // "auto", an eap list) that this page writes back in another form.
    property string loadedState: ""
    readonly property bool hasChanges: root.createMode || (root.loaded
        && (JSON.stringify(root.collect()) !== root.loadedState || secretRow.field.text.length > 0
            || (root.wasEnterprise && !root.enterprise)))

    property string ifnameValue: ""
    property string macValue: ""
    property string meteredValue: "unknown"
    property string eapValue: "peap"
    property string phase2Value: "mschapv2"
    property string ipv4MethodValue: "auto"
    property string ipv6MethodValue: "auto"
    property bool enterprise: false
    property bool autoconnectValue: true
    property int priorityValue: 0
    property int mtuValue: 0
    property bool systemCaValue: false
    property bool ignoreDns4Value: false
    property bool revealSecret: false
    readonly property bool inUse: NetworkProfiles.profileByUuid(root.uuid)?.active ?? false

    readonly property bool certificateAuth: root.enterprise && root.eapValue === "tls"
    readonly property bool wasEnterprise: (root.original["802-1x.eap"] ?? "").length > 0

    // "Any port" is the sane default on a machine with one socket, and the only
    // workable one on a dock whose interface name changes with the dock.
    readonly property var portOptions: {
        const options = [{
            "label": Translation.tr("Any port"),
            "value": ""
        }];
        NetworkState.wiredDevices.forEach(device => options.push({
            "label": device.name,
            "value": device.name
        }));
        return options;
    }

    // nmcli prints an unset value as an empty string and a stored secret as
    // "<hidden>"; neither is something a field should be filled with.
    function value(key: string, fallback: string): string {
        const stored = root.original[key];
        if (stored === undefined || stored === "<hidden>" || stored.length === 0)
            return fallback;
        return stored;
    }

    function applyLoaded(): void {
        nameRow.field.text = root.value("connection.id", "");
        root.ifnameValue = root.value("connection.interface-name", "");
        root.autoconnectValue = root.value("connection.autoconnect", "yes") === "yes";
        root.priorityValue = parseInt(root.value("connection.autoconnect-priority", "0")) || 0;
        root.meteredValue = root.value("connection.metered", "unknown");
        root.macValue = root.value("802-3-ethernet.cloned-mac-address", "");
        root.mtuValue = parseInt(root.value("802-3-ethernet.mtu", "0")) || 0;
        root.enterprise = root.wasEnterprise;
        // NetworkManager stores eap as a list even when only one method is set.
        root.eapValue = root.value("802-1x.eap", "peap").split(",")[0];
        identityRow.field.text = root.value("802-1x.identity", "");
        anonymousRow.field.text = root.value("802-1x.anonymous-identity", "");
        root.phase2Value = root.value("802-1x.phase2-auth", "mschapv2");
        caCertRow.field.text = root.value("802-1x.ca-cert", "");
        domainRow.field.text = root.value("802-1x.domain-suffix-match", "");
        root.systemCaValue = root.value("802-1x.system-ca-certs", "no") === "yes";
        clientCertRow.field.text = root.value("802-1x.client-cert", "");
        privateKeyRow.field.text = root.value("802-1x.private-key", "");
        root.ipv4MethodValue = root.value("ipv4.method", "auto");
        ipv4AddressRow.field.text = root.value("ipv4.addresses", "");
        ipv4GatewayRow.field.text = root.value("ipv4.gateway", "");
        ipv4DnsRow.field.text = root.value("ipv4.dns", "");
        root.ignoreDns4Value = root.value("ipv4.ignore-auto-dns", "no") === "yes";
        root.ipv6MethodValue = root.value("ipv6.method", "auto");
        ipv6AddressRow.field.text = root.value("ipv6.addresses", "");
        ipv6GatewayRow.field.text = root.value("ipv6.gateway", "");
        ipv6DnsRow.field.text = root.value("ipv6.dns", "");
        root.loadedState = JSON.stringify(root.collect());
        root.loaded = true;
    }

    // Only what actually changed is written, so a profile someone else set up
    // keeps every property this page does not show.
    function put(changes: var, key: string, newValue): void {
        const text = String(newValue);
        if (root.createMode) {
            if (text.length > 0)
                changes[key] = text;
            return;
        }
        if (String(root.original[key] ?? "") !== text)
            changes[key] = text;
    }

    function collect(): var {
        const changes = ({});
        if (!root.createMode) {
            root.put(changes, "connection.id", nameRow.field.text);
            root.put(changes, "connection.interface-name", root.ifnameValue);
        }
        root.put(changes, "connection.autoconnect", root.autoconnectValue ? "yes" : "no");
        root.put(changes, "connection.autoconnect-priority", root.priorityValue);
        root.put(changes, "connection.metered", root.meteredValue);
        root.put(changes, "802-3-ethernet.cloned-mac-address", root.macValue);
        // A zero MTU is not a size, it is "whatever the driver picks", which is
        // also how the field is cleared once something else has set it.
        root.put(changes, "802-3-ethernet.mtu", root.mtuValue);
        if (root.enterprise) {
            root.put(changes, "802-1x.eap", root.eapValue);
            root.put(changes, "802-1x.identity", identityRow.field.text);
            root.put(changes, "802-1x.anonymous-identity", anonymousRow.field.text);
            root.put(changes, "802-1x.domain-suffix-match", domainRow.field.text);
            root.put(changes, "802-1x.ca-cert", caCertRow.field.text);
            root.put(changes, "802-1x.system-ca-certs", root.systemCaValue ? "yes" : "no");
            if (root.certificateAuth) {
                root.put(changes, "802-1x.client-cert", clientCertRow.field.text);
                root.put(changes, "802-1x.private-key", privateKeyRow.field.text);
            } else {
                root.put(changes, "802-1x.phase2-auth", root.phase2Value);
            }
        }
        root.put(changes, "ipv4.method", root.ipv4MethodValue);
        if (root.ipv4MethodValue === "manual") {
            root.put(changes, "ipv4.addresses", ipv4AddressRow.field.text);
            root.put(changes, "ipv4.gateway", ipv4GatewayRow.field.text);
        }
        root.put(changes, "ipv4.dns", ipv4DnsRow.field.text);
        root.put(changes, "ipv4.ignore-auto-dns", root.ignoreDns4Value ? "yes" : "no");
        root.put(changes, "ipv6.method", root.ipv6MethodValue);
        if (root.ipv6MethodValue === "manual") {
            root.put(changes, "ipv6.addresses", ipv6AddressRow.field.text);
            root.put(changes, "ipv6.gateway", ipv6GatewayRow.field.text);
        }
        root.put(changes, "ipv6.dns", ipv6DnsRow.field.text);
        return changes;
    }

    function fail(code: int, out: string, err: string): bool {
        if (code === 0)
            return false;
        root.busy = false;
        const message = err.trim().length > 0 ? err.trim() : out.trim();
        root.errorText = message.length > 0 ? message : Translation.tr("NetworkManager refused the change.");
        return true;
    }

    function apply(activateAfter: bool): void {
        if (root.busy)
            return;
        root.errorText = "";
        if (nameRow.field.text.length === 0) {
            root.errorText = Translation.tr("A profile needs a name.");
            return;
        }
        const secretKey = root.enterprise && !root.certificateAuth ? "802-1x.password" : "";
        const secret = root.enterprise ? secretRow.field.text : "";
        if (root.createMode && root.enterprise && !root.certificateAuth && secret.length === 0) {
            root.errorText = Translation.tr("An 802.1X network needs a password.");
            return;
        }
        root.busy = true;
        const changes = root.collect();
        if (root.createMode) {
            NetworkProfiles.createWired(nameRow.field.text, root.ifnameValue, changes, secretKey, secret,
                (code, out, err) => {
                    if (root.fail(code, out, err))
                        return;
                    // nmcli only reports the new uuid in its success line, and
                    // it is the one safe handle: profile names are not unique.
                    const match = out.match(/\(([0-9a-fA-F-]{36})\)/);
                    root.finish(activateAfter && match ? match[1] : "");
                });
            return;
        }
        // The command queue runs this ahead of the modify below, so dropping
        // 802.1X off a profile takes the whole setting group with it rather
        // than leaving half of it behind.
        if (root.wasEnterprise && !root.enterprise)
            NetworkProfiles.removeSetting(root.uuid, "802-1x");
        NetworkProfiles.save(root.uuid, changes, secretKey, secret, (code, out, err) => {
            if (root.fail(code, out, err))
                return;
            root.finish(activateAfter ? root.uuid : "");
        });
    }

    function forget(): void {
        if (root.busy)
            return;
        root.errorText = "";
        root.busy = true;
        NetworkProfiles.forget(root.uuid, (code, out, err) => {
            if (root.fail(code, out, err))
                return;
            root.finish("");
        });
    }

    function finish(activateUuid: string): void {
        root.busy = false;
        if (activateUuid.length > 0)
            NetworkProfiles.activate(activateUuid);
        root.goBack();
    }

    Component.onCompleted: {
        if (root.createMode) {
            root.loaded = true;
            return;
        }
        NetworkProfiles.readSettings(root.uuid, settings => {
            root.original = settings;
            root.applyLoaded();
        });
    }

    RowLayout {
        visible: root.showBackButton
        spacing: 12

        RippleButton {
            implicitWidth: implicitHeight
            implicitHeight: 40
            topLeftRadius: Appearance.rounding.full
            topRightRadius: Appearance.rounding.full
            bottomLeftRadius: Appearance.rounding.full
            bottomRightRadius: Appearance.rounding.full
            colBackground: Appearance.colors.colSecondaryContainer
            colBackgroundHover: Appearance.colors.colSecondaryContainerHover
            colRipple: Appearance.colors.colSecondaryContainerActive
            onClicked: root.goBack()

            MaterialSymbol {
                anchors.centerIn: parent
                text: "arrow_back"
                iconSize: Appearance.font.pixelSize.large
                color: Appearance.colors.colOnSecondaryContainer
            }
        }

        StyledText {
            text: root.createMode ? Translation.tr("New wired connection")
                : Translation.tr("Edit wired connection")
            font.pixelSize: Appearance.font.pixelSize.large
            font.family: Appearance.font.family.title
            color: Appearance.colors.colOnLayer0
        }
    }


    // ── the profile being edited, stated in one line ──
    NetworkMainPane {
        Layout.fillWidth: true
        symbol: "settings_ethernet"
        title: nameRow.field.text.length > 0 ? nameRow.field.text : Translation.tr("Unnamed connection")
        subtitle: {
            if (!root.loaded)
                return Translation.tr("Reading the profile…");
            const parts = [];
            if (root.createMode)
                parts.push(Translation.tr("Not saved yet"));
            else if (root.inUse)
                parts.push(Translation.tr("In use"));
            parts.push(root.ifnameValue.length > 0 ? root.ifnameValue : Translation.tr("Any port"));
            parts.push(root.autoconnectValue ? Translation.tr("Connects automatically") : Translation.tr("Manual only"));
            if (root.enterprise)
                parts.push("802.1X");
            return parts.join(" · ");
        }
        checked: root.inUse
        switchVisible: false
    }

    AppSettingsSection {
        Layout.topMargin: 12
        title: Translation.tr("Profile")
        symbol: "badge"

        AppFieldRow {
            id: nameRow
            symbol: "label"
            title: Translation.tr("Profile name")
        }

        AppChoiceRow {
            symbol: "settings_ethernet"
            title: Translation.tr("Port this connection is for")
            currentValue: root.ifnameValue
            options: root.portOptions
            onSelected: value => root.ifnameValue = value
        }

        AppToggleRow {
            symbol: "autorenew"
            title: Translation.tr("Connect automatically")
            checked: root.autoconnectValue
            onToggled: value => root.autoconnectValue = value
        }

        AppStepperRow {
            symbol: "low_priority"
            title: Translation.tr("Autoconnect priority")
            from: -999
            to: 999
            value: root.priorityValue
            onMoved: value => root.priorityValue = value
        }

        AppChoiceRow {
            symbol: "data_usage"
            title: Translation.tr("Data usage")
            currentValue: root.meteredValue
            options: [
                { "label": Translation.tr("Automatic"), "value": "unknown" },
                { "label": Translation.tr("Metered"), "value": "yes" },
                { "label": Translation.tr("Unmetered"), "value": "no" }
            ]
            onSelected: value => root.meteredValue = value
        }

        AppChoiceRow {
            symbol: "fingerprint"
            title: Translation.tr("Hardware address seen by this network")
            currentValue: root.macValue
            options: [
                { "label": Translation.tr("Default"), "value": "" },
                { "label": Translation.tr("Permanent"), "value": "permanent" },
                { "label": Translation.tr("Stable"), "value": "stable" },
                { "label": Translation.tr("Random"), "value": "random" }
            ]
            onSelected: value => root.macValue = value
        }

        AppStepperRow {
            symbol: "straighten"
            title: Translation.tr("MTU (0 lets the driver decide)")
            from: 0
            to: 9000
            stepSize: 100
            value: root.mtuValue
            onMoved: value => root.mtuValue = value
        }
    }

    AppSettingsSection {
        Layout.topMargin: 12
        title: Translation.tr("802.1X authentication")
        symbol: "verified_user"
        description: Translation.tr("Some managed networks authenticate the machine at the switch port itself. Until it answers, the port carries nothing — which looks exactly like a dead cable.")

        AppToggleRow {
            symbol: "shield_lock"
            title: Translation.tr("This port needs 802.1X")
            checked: root.enterprise
            onToggled: value => root.enterprise = value
        }

        AppChoiceRow {
            visible: root.enterprise
            symbol: "settings_ethernet"
            title: Translation.tr("EAP method")
            currentValue: root.eapValue
            options: [
                { "label": "PEAP", "value": "peap" },
                { "label": "TTLS", "value": "ttls" },
                { "label": "TLS", "value": "tls" },
                { "label": "MD5", "value": "md5" }
            ]
            onSelected: value => root.eapValue = value
        }

        AppFieldRow {
            id: identityRow
            visible: root.enterprise
            symbol: "person"
            title: Translation.tr("Identity")
        }

        AppFieldRow {
            id: anonymousRow
            visible: root.enterprise && !root.certificateAuth
            symbol: "person_off"
            title: Translation.tr("Anonymous identity")
            placeholder: Translation.tr("Anonymous identity (optional)")
        }

        AppFieldRow {
            id: secretRow
            visible: root.enterprise && !root.certificateAuth
            symbol: "password"
            title: Translation.tr("Password")
            description: root.createMode ? "" : Translation.tr("Leave empty to keep the stored password.")
            field.echoMode: root.revealSecret ? TextInput.Normal : TextInput.Password

            SoundPaneAction {
                compact: true
                symbol: root.revealSecret ? "visibility_off" : "visibility"
                label: root.revealSecret ? Translation.tr("Hide password") : Translation.tr("Show password")
                onClicked: root.revealSecret = !root.revealSecret
            }
        }

        AppChoiceRow {
            visible: root.enterprise && !root.certificateAuth
            symbol: "key"
            title: Translation.tr("Inner authentication")
            currentValue: root.phase2Value
            options: [
                { "label": "MSCHAPv2", "value": "mschapv2" },
                { "label": "GTC", "value": "gtc" },
                { "label": "PAP", "value": "pap" },
                { "label": "MD5", "value": "md5" }
            ]
            onSelected: value => root.phase2Value = value
        }

        AppToggleRow {
            visible: root.enterprise
            symbol: "shield"
            title: Translation.tr("Use the system certificate store")
            checked: root.systemCaValue
            onToggled: value => root.systemCaValue = value
        }

        AppFieldRow {
            id: caCertRow
            visible: root.enterprise
            symbol: "verified"
            title: Translation.tr("CA certificate")
            placeholder: Translation.tr("CA certificate path (optional)")
        }

        AppFieldRow {
            id: domainRow
            visible: root.enterprise
            symbol: "domain"
            title: Translation.tr("Domain suffix match")
            placeholder: Translation.tr("Domain suffix match, e.g. example.edu")
        }

        AppFieldRow {
            id: clientCertRow
            visible: root.certificateAuth
            symbol: "id_card"
            title: Translation.tr("Client certificate")
            placeholder: Translation.tr("Client certificate path")
        }

        AppFieldRow {
            id: privateKeyRow
            visible: root.certificateAuth
            symbol: "vpn_key"
            title: Translation.tr("Private key")
            placeholder: Translation.tr("Private key path")
        }
    }

    AppSettingsSection {
        Layout.topMargin: 12
        title: Translation.tr("IPv4")
        symbol: "lan"

        AppChoiceRow {
            symbol: "lan"
            title: Translation.tr("Addressing")
            currentValue: root.ipv4MethodValue
            options: [
                { "label": Translation.tr("Automatic"), "value": "auto" },
                { "label": Translation.tr("Manual"), "value": "manual" },
                { "label": Translation.tr("Link-local"), "value": "link-local" },
                { "label": Translation.tr("Shared"), "value": "shared" }
            ]
            onSelected: value => root.ipv4MethodValue = value
        }

        AppFieldRow {
            id: ipv4AddressRow
            visible: root.ipv4MethodValue === "manual"
            symbol: "pin"
            title: Translation.tr("Address")
            placeholder: Translation.tr("Address with prefix, e.g. 192.168.1.20/24")
        }

        AppFieldRow {
            id: ipv4GatewayRow
            visible: root.ipv4MethodValue === "manual"
            symbol: "router"
            title: Translation.tr("Gateway")
        }

        AppFieldRow {
            id: ipv4DnsRow
            symbol: "dns"
            title: Translation.tr("DNS")
            placeholder: Translation.tr("DNS servers, comma separated")
        }

        AppToggleRow {
            symbol: "block"
            title: Translation.tr("Ignore DNS servers offered by the network")
            checked: root.ignoreDns4Value
            onToggled: value => root.ignoreDns4Value = value
        }
    }

    AppSettingsSection {
        Layout.topMargin: 12
        title: Translation.tr("IPv6")
        symbol: "dns"

        AppChoiceRow {
            symbol: "lan"
            title: Translation.tr("Addressing")
            currentValue: root.ipv6MethodValue
            options: [
                { "label": Translation.tr("Automatic"), "value": "auto" },
                { "label": Translation.tr("Manual"), "value": "manual" },
                { "label": Translation.tr("Link-local"), "value": "link-local" },
                { "label": Translation.tr("Disabled"), "value": "disabled" }
            ]
            onSelected: value => root.ipv6MethodValue = value
        }

        AppFieldRow {
            id: ipv6AddressRow
            visible: root.ipv6MethodValue === "manual"
            symbol: "pin"
            title: Translation.tr("Address")
            placeholder: Translation.tr("Address with prefix")
        }

        AppFieldRow {
            id: ipv6GatewayRow
            visible: root.ipv6MethodValue === "manual"
            symbol: "router"
            title: Translation.tr("Gateway")
        }

        AppFieldRow {
            id: ipv6DnsRow
            symbol: "dns"
            title: Translation.tr("DNS")
            placeholder: Translation.tr("DNS servers, comma separated")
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
        spacing: 8

        SoundPaneAction {
            enabled: root.loaded && !root.busy && root.hasChanges
            symbol: "save"
            label: Translation.tr("Save")
            onClicked: root.apply(false)
        }

        SoundPaneAction {
            primary: true
            enabled: root.loaded && !root.busy
            symbol: "link"
            label: Translation.tr("Save and connect")
            onClicked: root.apply(true)
        }

        MaterialLoadingIndicator {
            visible: root.busy || !root.loaded
            loading: root.busy || !root.loaded
            implicitSize: 20
        }

        Item {
            Layout.fillWidth: true
        }

        SoundPaneAction {
            visible: !root.createMode
            danger: true
            enabled: root.loaded && !root.busy
            symbol: "delete"
            label: Translation.tr("Forget")
            onClicked: root.forget()
        }
    }
}
