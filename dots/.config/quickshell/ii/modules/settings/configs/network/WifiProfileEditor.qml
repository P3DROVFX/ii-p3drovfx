import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.settings.configs.network
import qs.modules.settings.configs.sounds

/**
 * The saved Wi-Fi profile editor, and the only place in the shell that can
 * build an 802.1X connection.
 *
 * Which profile it edits comes from NetworkProfiles.editUuid, because a
 * sub-page is loaded by URL and a URL cannot carry an argument. An empty uuid
 * means a new profile is being created.
 *
 * Stored secrets are never read back — nmcli returns them as "<hidden>" and
 * this page keeps it that way. An empty password field leaves whatever is
 * already stored alone.
 */
ContentPage {
    id: root

    property bool showBackButton: false
    signal goBack()

    forceWidth: false

    readonly property string uuid: NetworkProfiles.editUuid
    readonly property bool createMode: root.uuid.length === 0
    readonly property bool inUse: NetworkProfiles.profileByUuid(root.uuid)?.active ?? false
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
            || (root.wasSecured && !root.secured) || (root.wasEnterprise && !root.enterprise)))

    property bool autoconnectValue: true
    property bool hiddenValue: false
    property int priorityValue: 0
    property string keyMgmtValue: "wpa-psk"
    property string macValue: ""
    property string eapValue: "peap"
    property string phase2Value: "mschapv2"
    property bool systemCaValue: false
    property string meteredValue: "unknown"
    property string ipv4MethodValue: "auto"
    property bool ignoreDns4Value: false
    property string ipv6MethodValue: "auto"
    property bool revealSecret: false

    readonly property bool secured: root.keyMgmtValue !== "none"
    readonly property bool enterprise: root.keyMgmtValue === "wpa-eap"
    readonly property bool certificateAuth: root.enterprise && root.eapValue === "tls"
    readonly property string storedKeyMgmt: root.original["802-11-wireless-security.key-mgmt"] ?? ""
    readonly property bool wasEnterprise: root.storedKeyMgmt === "wpa-eap"
    readonly property bool wasSecured: root.storedKeyMgmt.length > 0

    readonly property var keyMgmtOptions: [
        { "label": Translation.tr("Open"), "value": "none", "icon": "lock_open" },
        { "label": Translation.tr("WPA/WPA2 Personal"), "value": "wpa-psk", "icon": "lock" },
        { "label": Translation.tr("WPA3 Personal"), "value": "sae", "icon": "enhanced_encryption" },
        { "label": Translation.tr("WPA/WPA2 Enterprise"), "value": "wpa-eap", "icon": "badge" }
    ]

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
        root.autoconnectValue = root.value("connection.autoconnect", "yes") === "yes";
        root.priorityValue = parseInt(root.value("connection.autoconnect-priority", "0")) || 0;
        root.meteredValue = root.value("connection.metered", "unknown");
        ssidRow.field.text = root.value("802-11-wireless.ssid", "");
        root.hiddenValue = root.value("802-11-wireless.hidden", "no") === "yes";
        root.macValue = root.value("802-11-wireless.cloned-mac-address", "");
        const keyMgmt = root.value("802-11-wireless-security.key-mgmt", "");
        root.keyMgmtValue = keyMgmt.length > 0 ? keyMgmt : "none";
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
            root.put(changes, "802-11-wireless.ssid", ssidRow.field.text);
        }
        root.put(changes, "connection.autoconnect", root.autoconnectValue ? "yes" : "no");
        root.put(changes, "connection.autoconnect-priority", root.priorityValue);
        root.put(changes, "connection.metered", root.meteredValue);
        root.put(changes, "802-11-wireless.hidden", root.hiddenValue ? "yes" : "no");
        root.put(changes, "802-11-wireless.cloned-mac-address", root.macValue);
        if (root.secured)
            root.put(changes, "802-11-wireless-security.key-mgmt", root.keyMgmtValue);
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
        if (nameRow.field.text.length === 0 || ssidRow.field.text.length === 0) {
            root.errorText = Translation.tr("A profile needs both a name and a network name.");
            return;
        }
        const secretKey = root.enterprise ? "802-1x.password"
            : root.secured ? "802-11-wireless-security.psk" : "";
        const secret = root.secured ? secretRow.field.text : "";
        // A new secured profile with no secret is saved happily and then fails
        // on every connection attempt, which reads as a bug rather than a gap.
        if (root.createMode && secretKey.length > 0 && secret.length === 0 && !root.certificateAuth) {
            root.errorText = Translation.tr("A secured network needs a password.");
            return;
        }
        root.busy = true;
        const changes = root.collect();
        if (root.createMode) {
            NetworkProfiles.create(nameRow.field.text, ssidRow.field.text, changes, secretKey, secret,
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
        // An empty key-mgmt is rejected as "property is missing", so dropping
        // security off a profile means removing the whole setting group. The
        // command queue runs these in order, ahead of the modify below.
        if (root.wasSecured && !root.secured)
            NetworkProfiles.removeSetting(root.uuid, "802-11-wireless-security");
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
            root.hiddenValue = NetworkProfiles.editHidden;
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
            text: root.createMode ? Translation.tr("New Wi-Fi network") : Translation.tr("Edit saved network")
            font.pixelSize: Appearance.font.pixelSize.large
            font.family: Appearance.font.family.title
            color: Appearance.colors.colOnLayer0
        }
    }

    // ── the profile being edited, stated in one line ──
    NetworkMainPane {
        Layout.fillWidth: true
        symbol: "wifi"
        offSymbol: "wifi"
        title: nameRow.field.text.length > 0 ? nameRow.field.text
            : ssidRow.field.text.length > 0 ? ssidRow.field.text : Translation.tr("Unnamed network")
        subtitle: {
            if (!root.loaded)
                return Translation.tr("Reading the profile…");
            const parts = [];
            if (root.createMode)
                parts.push(Translation.tr("Not saved yet"));
            else if (root.inUse)
                parts.push(Translation.tr("In use"));
            parts.push(root.keyMgmtOptions.find(option => option.value === root.keyMgmtValue)?.label ?? "");
            parts.push(root.autoconnectValue ? Translation.tr("Connects automatically") : Translation.tr("Manual only"));
            if (root.hiddenValue)
                parts.push(Translation.tr("Hidden"));
            return parts.filter(part => part.length > 0).join(" · ");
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

        AppFieldRow {
            id: ssidRow
            symbol: "wifi"
            title: Translation.tr("Network name (SSID)")
        }

        AppToggleRow {
            symbol: "autorenew"
            title: Translation.tr("Connect automatically")
            checked: root.autoconnectValue
            onToggled: value => root.autoconnectValue = value
        }

        AppToggleRow {
            symbol: "visibility_off"
            title: Translation.tr("This network is hidden")
            checked: root.hiddenValue
            onToggled: value => root.hiddenValue = value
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
    }

    AppSettingsSection {
        Layout.topMargin: 12
        title: Translation.tr("Security")
        symbol: "lock"

        AppChoiceRow {
            symbol: "key"
            title: Translation.tr("Authentication")
            currentValue: root.keyMgmtValue
            options: root.keyMgmtOptions
            onSelected: value => root.keyMgmtValue = value
        }

        AppFieldRow {
            id: secretRow
            visible: root.secured
            symbol: "password"
            title: root.enterprise ? Translation.tr("Password") : Translation.tr("Pre-shared key")
            description: root.createMode ? "" : Translation.tr("Leave empty to keep the stored password.")
            field.echoMode: root.revealSecret ? TextInput.Normal : TextInput.Password

            SoundPaneAction {
                compact: true
                symbol: root.revealSecret ? "visibility_off" : "visibility"
                label: root.revealSecret ? Translation.tr("Hide password") : Translation.tr("Show password")
                onClicked: root.revealSecret = !root.revealSecret
            }
        }
    }

    AppSettingsSection {
        Layout.topMargin: 12
        visible: root.enterprise
        title: Translation.tr("Enterprise authentication")
        symbol: "verified_user"

        AppChoiceRow {
            symbol: "settings_ethernet"
            title: Translation.tr("EAP method")
            currentValue: root.eapValue
            options: [
                { "label": "PEAP", "value": "peap" },
                { "label": "TTLS", "value": "ttls" },
                { "label": "TLS", "value": "tls" },
                { "label": "PWD", "value": "pwd" }
            ]
            onSelected: value => root.eapValue = value
        }

        AppFieldRow {
            id: identityRow
            symbol: "person"
            title: Translation.tr("Identity")
            placeholder: Translation.tr("Identity (often your full account address)")
        }

        AppFieldRow {
            id: anonymousRow
            visible: !root.certificateAuth
            symbol: "person_off"
            title: Translation.tr("Anonymous identity")
            placeholder: Translation.tr("Anonymous identity (optional)")
        }

        AppChoiceRow {
            visible: !root.certificateAuth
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
            symbol: "shield"
            title: Translation.tr("Use the system certificate store")
            checked: root.systemCaValue
            onToggled: value => root.systemCaValue = value
        }

        AppFieldRow {
            id: caCertRow
            symbol: "verified"
            title: Translation.tr("CA certificate")
            placeholder: Translation.tr("CA certificate path (optional)")
        }

        AppFieldRow {
            id: domainRow
            symbol: "domain"
            title: Translation.tr("Domain suffix match")
            description: Translation.tr("Without a CA certificate or a domain match, anything advertising this network name can collect the password. Campus and corporate networks publish both.")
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
