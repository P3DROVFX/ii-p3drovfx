pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common.widgets
import qs.services
import qs.music

// Side sheet overlay for adding or editing a Jellyfin or OpenSubsonic server.
// Contract: root Item fills parent (mounted by core), property string serverId default "", signal closed().
Item {
    id: root
    anchors.fill: parent
    z: 35

    property string serverId: ""
    signal closed()

    readonly property var existingServer: serverId ? MusicSources.serverById(serverId) : null
    readonly property bool editing: !!existingServer

    property string authMode: "password" // "password" | "quick"
    property bool showPassword: false
    property string passwordText: ""
    property string passwordError: ""

    property bool probing: false
    property string probeState: "idle" // "idle" | "ok" | "error"
    property string probeName: ""
    property string probeVersion: ""
    property string probeError: ""
    property int probeSeq: 0

    property bool quickLoading: false
    property string quickCode: ""
    property string quickSecret: ""
    property string quickError: ""
    property int quickSeq: 0
    property bool codeCopied: false

    function friendlyError(raw: string, fallback: string): string {
        const code = String(raw || "").trim();
        switch (code) {
        case "network_error":
        case "connection_error":
        case "connection_refused":
        case "offline":
            return Translation.tr("Could not connect to the server. Check the address and the network.");
        case "timeout":
            return Translation.tr("The connection to the server took too long.");
        case "invalid_url":
            return Translation.tr("Invalid address. Use http:// or https:// with the port.");
        case "unauthorized":
        case "auth_failed":
        case "invalid_credentials":
            return Translation.tr("Invalid username or password.");
        case "token_unsupported":
            return Translation.tr("This server does not accept hashed passwords (usual with LDAP accounts). Use a local account of the server.");
        case "forbidden":
            return Translation.tr("Access denied by the server.");
        case "quick_connect_disabled":
            return Translation.tr("Quick Connect is disabled on this Jellyfin server.");
        case "quick_pending":
        case "authorization_pending":
            return Translation.tr("Approve the Quick Connect code in the Jellyfin app or browser before connecting.");
        case "not_found":
            return Translation.tr("No server found at this address.");
        case "invalid_request":
            return Translation.tr("Invalid details. Check them and try again.");
        case "server_error":
            return Translation.tr("The server returned an error. Try again.");
        default:
            return fallback;
        }
    }

    // What answered at the address ("" until probed): decides the name shown and the sign-in ways.
    property string serverType: String(existingServer?.type || "")
    readonly property bool subsonic: serverType === "subsonic"
    onSubsonicChanged: if (subsonic) authMode = "password"
    readonly property string typeName: !subsonic ? "Jellyfin" : probeName && probeState === "ok" ? probeName : "OpenSubsonic"
    property bool submitting: false
    property string formError: ""
    property bool confirmDiscard: false
    property bool dirty: false

    // Library choices (available when editing an existing server or right after login).
    property var libraries: []
    property var selectedLibraryIds: []
    property bool postLoginLibraryStep: false
    property string activeServerId: ""

    readonly property bool isHttps: urlField.text.trim().toLowerCase().startsWith("https://")
    readonly property string effectiveServerId: activeServerId || serverId
    readonly property var effectiveServer: effectiveServerId ? MusicSources.serverById(effectiveServerId) : null

    function initFromServer(): void {
        if (root.existingServer) {
            urlField.text = String(root.existingServer.url || "");
            userField.text = String(root.existingServer.username || "");
            const libs = Array.isArray(root.existingServer.libraries) ? root.existingServer.libraries : [];
            root.libraries = libs;
            root.selectedLibraryIds = libs
                .filter(l => l && l.enabled !== false && String(l.id || "").length > 0)
                .map(l => String(l.id));
            root.activeServerId = String(root.existingServer.id || "");
            if (urlField.text.trim().length > 0)
                probeServer(urlField.text.trim());
        } else {
            urlField.text = "";
            userField.text = "";
            root.libraries = [];
            root.selectedLibraryIds = [];
            root.activeServerId = "";
        }
        root.passwordText = "";
        root.quickSeq++;
        root.quickLoading = false;
        root.quickCode = "";
        root.quickSecret = "";
        root.quickError = "";
        root.formError = "";
        root.dirty = false;
    }

    function requestClose(): void {
        if (root.dirty && !root.confirmDiscard && !root.postLoginLibraryStep) {
            root.confirmDiscard = true;
            discardTimer.restart();
            return;
        }
        root.closed();
    }

    function probeServer(rawUrl: string): void {
        const u = String(rawUrl || "").trim();
        if (!u || (!u.startsWith("http://") && !u.startsWith("https://"))) {
            root.probeState = "idle";
            root.probing = false;
            root.probeError = "";
            return;
        }
        const seq = ++root.probeSeq;
        root.probing = true;
        root.probeError = "";
        MusicSources.request({ op: "sourceProbe", url: u }, res => {
            if (seq !== root.probeSeq) return;
            root.probing = false;
            if (!res.ok) {
                root.probeState = "error";
                root.probeName = "";
                root.probeVersion = "";
                root.probeError = root.friendlyError(res.error, Translation.tr("Could not reach the server."));
                return;
            }
            root.probeState = "ok";
            root.serverType = String(res.data?.type || "jellyfin");
            root.probeName = String(res.data?.name || Translation.tr("Jellyfin"));
            root.probeVersion = String(res.data?.version || "");
            root.probeError = "";
        });
    }

    function requestQuickCode(): void {
        const u = urlField.text.trim();
        if (!u || (!u.startsWith("http://") && !u.startsWith("https://"))) {
            urlField.errorText = Translation.tr("Enter the server address with http:// or https://");
            urlField.focusField();
            return;
        }
        urlField.errorText = "";
        const seq = ++root.quickSeq;
        root.quickLoading = true;
        root.quickError = "";
        root.formError = "";
        MusicSources.request({ op: "sourceQuick", url: u }, res => {
            if (seq !== root.quickSeq) return;
            root.quickLoading = false;
            if (!res.ok) {
                root.quickError = root.friendlyError(res.error, Translation.tr("Could not create the Quick Connect code."));
                return;
            }
            root.quickCode = String(res.data?.code || "");
            root.quickSecret = String(res.data?.secret || "");
        });
    }

    function toggleLibrary(libId: string): void {
        if (!libId) return;
        const cur = root.selectedLibraryIds.slice();
        const idx = cur.indexOf(libId);
        if (idx >= 0) cur.splice(idx, 1);
        else cur.push(libId);
        root.selectedLibraryIds = cur;
        root.dirty = true;
    }

    function saveLibrarySelection(): void {
        if (!root.effectiveServerId || root.libraries.length === 0) {
            if (!root.editing && root.effectiveServerId)
                MusicSources.select(root.effectiveServerId);
            root.closed();
            return;
        }
        const currentSettings = Object.assign({}, MusicSources.settings || ({}));
        const map = Object.assign({}, currentSettings.serverLibraries || ({}));
        map[root.effectiveServerId] = root.selectedLibraryIds.slice();
        currentSettings.serverLibraries = map;
        root.submitting = true;
        MusicSources.mutate({ op: "sourceSettings", settings: currentSettings }, res => {
            root.submitting = false;
            if (!res.ok) {
                root.formError = root.friendlyError(res.error, Translation.tr("Could not save the library selection."));
                return;
            }
            if (!root.editing && root.effectiveServerId)
                MusicSources.select(root.effectiveServerId);
            MusicStore.toast(Translation.tr("Server saved"), "check", "info", "", null);
            root.closed();
        });
    }

    function submit(): void {
        if (root.postLoginLibraryStep) {
            root.saveLibrarySelection();
            return;
        }
        const u = urlField.text.trim();
        if (!u || (!u.startsWith("http://") && !u.startsWith("https://"))) {
            urlField.errorText = Translation.tr("Enter the server address with http:// or https://");
            urlField.focusField();
            return;
        }
        urlField.errorText = "";
        userField.errorText = "";
        root.passwordError = "";
        root.formError = "";

        if (root.editing && root.authMode === "password" && root.passwordText.length === 0 && userField.text.trim() === String(root.existingServer?.username || "")) {
            root.saveLibrarySelection();
            return;
        }

        let payload = null;
        if (root.authMode === "quick") {
            if (!root.quickSecret) {
                root.quickError = Translation.tr("Generate a quick code and approve it on your server first.");
                return;
            }
            payload = { op: "sourceLogin", url: u, quickSecret: root.quickSecret };
        } else {
            const usr = userField.text.trim();
            if (!usr) {
                userField.errorText = Translation.tr("Username is required");
                userField.focusField();
                return;
            }
            payload = { op: "sourceLogin", url: u, username: usr, password: root.passwordText, type: root.probeState === "ok" ? root.serverType : "" };
        }

        root.submitting = true;
        MusicSources.mutate(payload, res => {
            root.submitting = false;
            if (!res.ok) {
                root.formError = root.friendlyError(res.error, Translation.tr("Could not connect to the server."));
                return;
            }
            const srvs = Array.isArray(res.data?.servers) ? res.data.servers : (MusicSources.servers || []);
            const matched = srvs.find(s => s && String(s.url || "").replace(/\/+$/, "") === u.replace(/\/+$/, "")) || srvs[srvs.length - 1];
            const libs = matched && Array.isArray(matched.libraries) ? matched.libraries : [];
            if (matched && matched.id && libs.length > 1 && !root.editing) {
                root.activeServerId = String(matched.id);
                root.libraries = libs;
                root.selectedLibraryIds = libs
                    .filter(l => l && l.enabled !== false && String(l.id || "").length > 0)
                    .map(l => String(l.id));
                root.postLoginLibraryStep = true;
                root.dirty = false;
                MusicStore.toast(Translation.tr("Server connected"), "check", "info", "", null);
                return;
            }
            if (!root.editing && matched && matched.id)
                MusicSources.select(String(matched.id));
            MusicStore.toast(root.editing ? Translation.tr("Server updated") : Translation.tr("Server connected"), "check", "info", "", null);
            root.closed();
        });
    }

    function confirmRemove(): void {
        if (!root.effectiveServer) return;
        const srv = root.effectiveServer;
        const label = String(srv.name || srv.url || srv.id);
        MusicStore.confirm({
            icon: "delete",
            danger: true,
            title: Translation.tr("Remove server?"),
            body: Translation.tr("Disconnects %1 from ii Music. Your files on the server are not changed.").arg(label),
            actionIcon: "delete",
            action: Translation.tr("Remove"),
            run: () => {
                MusicSources.mutate({ op: "sourceRemoveServer", serverId: srv.id }, res => {
                    if (!res.ok) {
                        root.formError = root.friendlyError(res.error, Translation.tr("Could not remove the server."));
                        return;
                    }
                    MusicStore.toast(Translation.tr("Server removed"), "check", "info", "", null);
                    root.closed();
                });
            }
        });
    }

    Component.onCompleted: {
        initFromServer();
        Qt.callLater(() => urlField.focusField());
    }

    onServerIdChanged: initFromServer()

    Timer {
        id: probeTimer
        interval: 500
        onTriggered: root.probeServer(urlField.text)
    }

    Timer {
        id: discardTimer
        interval: MusicStyle.sheetDiscardDelay
        onTriggered: root.confirmDiscard = false
    }

    Timer {
        id: copiedTimer
        interval: 2000
        onTriggered: root.codeCopied = false
    }

    // Scrim
    Rectangle {
        anchors.fill: parent
        color: MusicStyle.colScrim
        MouseArea {
            anchors.fill: parent
            onClicked: root.requestClose()
        }
    }

    MusicSideSheet {
        id: sheet
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.margins: MusicStyle.windowPadding
        width: Math.min(MusicStyle.sheetWidth, root.width - MusicStyle.windowPadding * 2)
        title: root.postLoginLibraryStep
            ? Translation.tr("Choose libraries")
            : root.editing
                ? Translation.tr("Edit server")
                : Translation.tr("Add server")
        owner: root.editing
            ? String(root.existingServer?.name || Translation.tr("Source · Server"))
            : Translation.tr("Source · Server")
        symbol: "dns"
        bodySpacing: MusicStyle.sheetSectionGap
        focus: true
        onCloseRequested: root.requestClose()
        Keys.onEscapePressed: root.requestClose()

        // Server type
        ColumnLayout {
            Layout.fillWidth: true
            spacing: MusicStyle.gapSmall
            visible: !root.postLoginLibraryStep

            MusicText {
                Layout.fillWidth: true
                text: Translation.tr("Server type")
                color: MusicStyle.colSubtext
                font.pixelSize: MusicStyle.textCaptionSize
                font.weight: MusicStyle.textCaptionWeight
                font.letterSpacing: MusicStyle.textCaptionTracking
                font.capitalization: Font.AllUppercase
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: MusicStyle.gap

                Rectangle {
                    implicitHeight: MusicStyle.chipHeight - 4
                    implicitWidth: typeRow.implicitWidth + MusicStyle.chipPadX * 1.5
                    radius: MusicStyle.pill(implicitHeight)
                    color: MusicStyle.colSecondaryContainer

                    RowLayout {
                        id: typeRow
                        anchors.centerIn: parent
                        spacing: MusicStyle.gapTiny

                        MusicIcon {
                            symbol: "check"
                            size: MusicStyle.chipCheck
                            color: MusicStyle.colOnSecondaryContainer
                        }

                        MusicText {
                            text: root.probeState === "ok" || root.editing ? root.typeName : Translation.tr("Detected automatically")
                            color: MusicStyle.colOnSecondaryContainer
                            font.pixelSize: MusicStyle.textLabelSize
                            font.weight: Font.DemiBold
                        }
                    }
                }

                MusicText {
                    Layout.fillWidth: true
                    text: Translation.tr("Jellyfin, or any server that speaks OpenSubsonic: Navidrome, Gonic, Airsonic, Funkwhale.")
                    wrapMode: Text.Wrap
                    color: MusicStyle.colSubtext
                    font.pixelSize: MusicStyle.textSmallSize
                }
            }
        }

        // URL field
        ColumnLayout {
            Layout.fillWidth: true
            spacing: MusicStyle.gapTiny
            visible: !root.postLoginLibraryStep

            MusicField {
                fill: MusicStyle.colFieldOnSheet
                id: urlField
                Layout.fillWidth: true
                label: Translation.tr("ADDRESS")
                placeholder: "https://musica.casa.lan:8096"
                readOnly: root.editing
                onTextEdited: {
                    if (root.editing) return;
                    errorText = "";
                    root.dirty = true;
                    root.quickSeq++;
                    root.quickLoading = false;
                    root.quickCode = "";
                    root.quickSecret = "";
                    root.quickError = "";
                    probeTimer.restart();
                }
                onAccepted: { if (!root.editing) root.probeServer(text); }
            }

            MusicText {
                Layout.fillWidth: true
                text: root.editing
                    ? Translation.tr("To use another address, add a new server.")
                    : Translation.tr("With http:// or https:// and the port")
                wrapMode: Text.Wrap
                color: MusicStyle.colSubtext
                font.pixelSize: MusicStyle.textSmallSize
            }
        }

        // Probe status card
        Rectangle {
            Layout.fillWidth: true
            visible: !root.postLoginLibraryStep && (root.probing || root.probeState !== "idle")
            implicitHeight: probeLayout.implicitHeight + MusicStyle.gap * 2
            radius: MusicStyle.radiusRow
            color: root.probeState === "error"
                ? MusicStyle.colErrorContainer
                : root.probeState === "ok"
                    ? MusicStyle.colSecondaryContainer
                    : MusicStyle.colLayer2

            RowLayout {
                id: probeLayout
                anchors.fill: parent
                anchors.leftMargin: MusicStyle.gap
                anchors.rightMargin: MusicStyle.gap
                spacing: MusicStyle.gap

                Item {
                    Layout.preferredWidth: MusicStyle.formRowShape
                    Layout.preferredHeight: MusicStyle.formRowShape

                    MaterialLoadingIndicator {
                        anchors.centerIn: parent
                        visible: root.probing
                        loading: root.probing
                        implicitSize: MusicStyle.iconMedium
                        color: "transparent"
                        shapeColor: MusicStyle.colPrimary
                    }

                    MusicShapeIcon {
                        visible: !root.probing
                        size: MusicStyle.formRowShape
                        iconSize: MusicStyle.iconSmall
                        shape: root.probeState === "ok" ? "Cookie9Sided" : "Circle"
                        symbol: root.probeState === "ok" ? "check" : "error"
                        backgroundColor: root.probeState === "ok"
                            ? MusicStyle.colOnSecondaryContainer
                            : MusicStyle.colError
                        iconColor: root.probeState === "ok"
                            ? MusicStyle.colSecondaryContainer
                            : MusicStyle.colOnError
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    MusicText {
                        Layout.fillWidth: true
                        text: root.probing
                            ? Translation.tr("Checking server…")
                            : root.probeState === "ok"
                                ? Translation.tr("%1 found").arg(root.probeName)
                                : Translation.tr("Could not connect")
                        wrapMode: Text.Wrap
                        color: root.probeState === "error"
                            ? MusicStyle.colOnErrorContainer
                            : root.probeState === "ok"
                                ? MusicStyle.colOnSecondaryContainer
                                : MusicStyle.colOnSurface
                        font.pixelSize: MusicStyle.textLabelSize
                        font.weight: MusicStyle.textLabelWeight
                    }

                    MusicText {
                        Layout.fillWidth: true
                        visible: !root.probing
                        text: root.probeState === "ok"
                            ? (root.typeName
                                + (root.probeVersion ? " " + root.probeVersion : "")
                                + " · "
                                + (root.isHttps ? Translation.tr("secure connection") : Translation.tr("http connection")))
                            : root.probeError
                        wrapMode: Text.Wrap
                        color: root.probeState === "error"
                            ? MusicStyle.colOnErrorContainer
                            : root.probeState === "ok"
                                ? MusicStyle.colOnSecondaryContainer
                                : MusicStyle.colSubtext
                        opacity: 0.85
                        font.pixelSize: MusicStyle.textSmallSize
                    }
                }
            }
        }

        // Auth mode selector
        ColumnLayout {
            Layout.fillWidth: true
            spacing: MusicStyle.gapSmall
            visible: !root.postLoginLibraryStep

            MusicText {
                Layout.fillWidth: true
                text: Translation.tr("Sign in with")
                color: MusicStyle.colSubtext
                font.pixelSize: MusicStyle.textCaptionSize
                font.weight: MusicStyle.textCaptionWeight
                font.letterSpacing: MusicStyle.textCaptionTracking
                font.capitalization: Font.AllUppercase
            }

            MusicSegmented {
                visible: !root.subsonic
                items: [
                    { id: "password", label: Translation.tr("Username and password") },
                    { id: "quick", label: Translation.tr("Quick code") }
                ]
                selectedId: root.authMode
                onSelected: id => {
                    root.authMode = id;
                    root.formError = "";
                    root.quickError = "";
                    if (id === "quick" && !root.quickCode && urlField.text.trim().length > 0 && root.probeState === "ok")
                        root.requestQuickCode();
                }
            }
        }

        // Username and password inputs
        ColumnLayout {
            Layout.fillWidth: true
            spacing: MusicStyle.sheetGap
            visible: !root.postLoginLibraryStep && root.authMode === "password"

            MusicField {
                fill: MusicStyle.colFieldOnSheet
                id: userField
                Layout.fillWidth: true
                label: Translation.tr("USERNAME")
                placeholder: "ana"
                onTextEdited: {
                    errorText = "";
                    root.dirty = true;
                }
                onAccepted: passwordInput.forceActiveFocus()
            }

            // Password field matching MusicField tokens with show/hide toggle
            ColumnLayout {
                Layout.fillWidth: true
                spacing: MusicStyle.fieldLabelGap

                MusicText {
                    Layout.fillWidth: true
                    text: Translation.tr("PASSWORD")
                    font.family: MusicStyle.fontMain
                    font.pixelSize: MusicStyle.textCaptionSize
                    font.weight: Font.Bold
                    font.letterSpacing: MusicStyle.textCaptionTracking
                    color: root.passwordError.length > 0 ? MusicStyle.colError : MusicStyle.colSubtext
                }

                Rectangle {
                    id: passBox
                    Layout.fillWidth: true
                    implicitHeight: MusicStyle.fieldHeight
                    radius: MusicStyle.radiusSmall
                    color: MusicStyle.colFieldOnSheet

                    Rectangle {
                        visible: root.passwordError.length > 0 || passwordInput.activeFocus
                        anchors.fill: parent
                        anchors.margins: -MusicStyle.focusRingOffset
                        radius: passBox.radius + MusicStyle.focusRingOffset
                        color: "transparent"
                        border.width: MusicStyle.focusRingWidth
                        border.color: root.passwordError.length > 0 ? MusicStyle.colError : MusicStyle.colPrimary
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: MusicStyle.fieldPadX
                        anchors.rightMargin: MusicStyle.gapSmall
                        spacing: MusicStyle.gapSmall

                        TextInput {
                            id: passwordInput
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            text: root.passwordText
                            echoMode: root.showPassword ? TextInput.Normal : TextInput.Password
                            color: MusicStyle.colOnSurface
                            selectionColor: MusicStyle.colPrimaryContainer
                            selectedTextColor: MusicStyle.colOnPrimaryContainer
                            font.family: MusicStyle.fontMain
                            font.pixelSize: MusicStyle.textLabelSize
                            font.weight: Font.Medium
                            clip: true
                            onTextEdited: {
                                root.passwordText = text;
                                root.passwordError = "";
                                root.dirty = true;
                            }
                            onAccepted: root.submit()

                            MusicText {
                                anchors.fill: parent
                                verticalAlignment: Text.AlignVCenter
                                visible: passwordInput.text.length === 0
                                text: root.editing ? Translation.tr("Leave empty to keep saved session") : "••••••••"
                                font: passwordInput.font
                                color: MusicStyle.colSubtext
                                elide: Text.ElideRight
                            }
                        }

                        MusicIconButton {
                            symbol: root.showPassword ? "visibility_off" : "visibility"
                            kind: "text"
                            size: MusicStyle.iconButtonSmall
                            label: root.showPassword ? Translation.tr("Hide password") : Translation.tr("Show password")
                            onClicked: root.showPassword = !root.showPassword
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    visible: root.passwordError.length > 0
                    spacing: MusicStyle.fieldLabelGap

                    MusicIcon {
                        symbol: "error"
                        size: MusicStyle.fieldErrorIcon
                        color: MusicStyle.colError
                    }

                    MusicText {
                        Layout.fillWidth: true
                        text: root.passwordError
                        color: MusicStyle.colError
                        font.pixelSize: MusicStyle.textSmallSize
                        wrapMode: Text.Wrap
                    }
                }
            }
        }

        // Quick code login flow
        ColumnLayout {
            Layout.fillWidth: true
            spacing: MusicStyle.gapSmall
            visible: !root.postLoginLibraryStep && root.authMode === "quick"

            Rectangle {
                Layout.fillWidth: true
                visible: root.quickCode.length > 0
                implicitHeight: quickCol.implicitHeight + MusicStyle.gap * 2
                radius: MusicStyle.radiusRow
                color: MusicStyle.colSecondaryContainer

                ColumnLayout {
                    id: quickCol
                    anchors.fill: parent
                    anchors.margins: MusicStyle.gap
                    spacing: MusicStyle.gapSmall

                    MusicText {
                        Layout.fillWidth: true
                        text: Translation.tr("Quick Connect code")
                        color: MusicStyle.colOnSecondaryContainer
                        font.pixelSize: MusicStyle.textCaptionSize
                        font.weight: MusicStyle.textCaptionWeight
                        font.letterSpacing: MusicStyle.textCaptionTracking
                        font.capitalization: Font.AllUppercase
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: MusicStyle.gap

                        MusicText {
                            Layout.fillWidth: true
                            text: root.quickCode
                            color: MusicStyle.colOnSecondaryContainer
                            font.pixelSize: 28
                            font.weight: Font.Bold
                            font.letterSpacing: 4
                            font.features: MusicStyle.tabular
                        }

                        MusicButton {
                            kind: "high"
                            size: MusicStyle.iconButtonSmall
                            symbol: root.codeCopied ? "check" : "content_copy"
                            label: root.codeCopied ? Translation.tr("Copied") : Translation.tr("Copy")
                            onClicked: {
                                Quickshell.clipboardText = root.quickCode;
                                root.codeCopied = true;
                                copiedTimer.restart();
                            }
                        }
                    }

                    MusicText {
                        Layout.fillWidth: true
                        text: Translation.tr("In Jellyfin, open Settings → Quick Connect, enter this code, then click Connect.")
                        wrapMode: Text.Wrap
                        color: MusicStyle.colOnSecondaryContainer
                        opacity: 0.85
                        font.pixelSize: MusicStyle.textSmallSize
                    }
                }
            }

            MusicText {
                Layout.fillWidth: true
                visible: root.quickError.length > 0
                text: root.quickError
                wrapMode: Text.Wrap
                color: MusicStyle.colError
                font.pixelSize: MusicStyle.textSmallSize
            }

            MusicButton {
                Layout.fillWidth: true
                stretch: true
                kind: "tonal"
                symbol: root.quickCode.length > 0 ? "refresh" : "qr_code"
                busy: root.quickLoading
                label: root.quickCode.length > 0
                    ? Translation.tr("Generate new code")
                    : Translation.tr("Generate quick code")
                onClicked: root.requestQuickCode()
            }
        }

        // Music libraries section
        ColumnLayout {
            Layout.fillWidth: true
            spacing: MusicStyle.gapSmall

            MusicText {
                Layout.fillWidth: true
                text: Translation.tr("Music libraries")
                color: MusicStyle.colSubtext
                font.pixelSize: MusicStyle.textCaptionSize
                font.weight: MusicStyle.textCaptionWeight
                font.letterSpacing: MusicStyle.textCaptionTracking
                font.capitalization: Font.AllUppercase
            }

            MusicText {
                Layout.fillWidth: true
                text: root.libraries.length > 0
                    ? Translation.tr("Choose which libraries appear in ii Music.")
                    : Translation.tr("Appear after signing in. You can change them in Preferences.")
                wrapMode: Text.Wrap
                color: MusicStyle.colSubtext
                font.pixelSize: MusicStyle.textSmallSize
            }

            // Interactive library checkboxes when available
            ColumnLayout {
                Layout.fillWidth: true
                spacing: MusicStyle.rowGap
                visible: root.libraries.length > 0

                Repeater {
                    model: root.libraries
                    delegate: Rectangle {
                        id: libRow
                        required property var modelData
                        required property int index
                        readonly property string libId: String(modelData?.id || "")
                        readonly property bool checked: root.selectedLibraryIds.indexOf(libId) !== -1
                        readonly property bool isFirst: index === 0
                        readonly property bool isLast: index === root.libraries.length - 1

                        Layout.fillWidth: true
                        implicitHeight: 56
                        topLeftRadius: isFirst ? MusicStyle.radiusRow : MusicStyle.radiusTiny
                        topRightRadius: topLeftRadius
                        bottomLeftRadius: isLast ? MusicStyle.radiusRow : MusicStyle.radiusTiny
                        bottomRightRadius: bottomLeftRadius
                        color: checked ? MusicStyle.colSecondaryContainer : MusicStyle.colLayer2

                        Accessible.role: Accessible.CheckBox
                        Accessible.name: String(modelData?.name || libId)
                        Accessible.checked: checked

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: MusicStyle.gap
                            anchors.rightMargin: MusicStyle.gap
                            spacing: MusicStyle.gap

                            Rectangle {
                                Layout.preferredWidth: 20
                                Layout.preferredHeight: 20
                                radius: 6
                                color: libRow.checked ? MusicStyle.colPrimary : "transparent"
                                border.width: 2
                                border.color: libRow.checked ? MusicStyle.colPrimary : MusicStyle.colOutline

                                MusicIcon {
                                    anchors.centerIn: parent
                                    visible: libRow.checked
                                    symbol: "check"
                                    size: 14
                                    color: MusicStyle.colOnPrimary
                                }
                            }

                            MusicText {
                                Layout.fillWidth: true
                                text: String(libRow.modelData?.name || libRow.libId)
                                elide: Text.ElideRight
                                color: libRow.checked ? MusicStyle.colOnSecondaryContainer : MusicStyle.colOnSurface
                                font.pixelSize: MusicStyle.textLabelSize
                                font.weight: libRow.checked ? Font.DemiBold : Font.Medium
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.toggleLibrary(libRow.libId)
                        }
                    }
                }
            }
        }

        // Remove server option when editing an existing server
        MusicButton {
            Layout.fillWidth: true
            stretch: true
            visible: root.editing && !root.postLoginLibraryStep
            kind: "error"
            symbol: "delete"
            label: Translation.tr("Remove server")
            onClicked: root.confirmRemove()
        }

        footer: [
            MusicText {
                Layout.fillWidth: true
                visible: root.formError.length > 0
                text: root.formError
                wrapMode: Text.Wrap
                color: MusicStyle.colError
                font.pixelSize: MusicStyle.textSmallSize
            },
            RowLayout {
                Layout.fillWidth: true
                spacing: MusicStyle.gapSmall

                MusicDashedButton {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    stretch: true
                    label: root.confirmDiscard
                        ? Translation.tr("Discard changes")
                        : Translation.tr("Cancel")
                    isEnabled: !root.submitting
                    onClicked: root.requestClose()
                }

                MusicButton {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    stretch: true
                    kind: "filled"
                    size: MusicStyle.buttonHeight
                    symbol: root.postLoginLibraryStep || root.editing ? "check" : "link"
                    label: root.postLoginLibraryStep
                        ? Translation.tr("Done")
                        : root.editing
                            ? Translation.tr("Save")
                            : Translation.tr("Connect")
                    busy: root.submitting
                    onClicked: root.submit()
                }
            }
        ]
    }
}
