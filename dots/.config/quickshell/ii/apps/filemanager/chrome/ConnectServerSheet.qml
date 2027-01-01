pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."

/**
 * Push-layout M3E Right Side Sheet for connecting to Samba (smb://), SFTP (sftp://), and FTP/FTPS (ftp://, ftps://).
 *
 * Uses M3ESideSheetSlot (identical open/close animation & lazy Loader to DetailsPanel),
 * M3EChip (dashed unselected outline), and IBeamCursor on all text inputs.
 */
M3ESideSheetSlot {
    id: root

    required property var store

    open: !!(root.store?.connectServerOpen)
    sheetWidth: 352
    layoutGap: 12

    Loader {
        id: sheetLoader
        anchors.fill: parent
        active: root.shouldMount
        sourceComponent: sheetContent
    }

    Component {
        id: sheetContent

        Rectangle {
            id: panel
            property string protocol: "smb" // "smb" | "sftp" | "ftp" | "rclone"
            property bool useFtps: false
            property bool anonymous: false
            property bool rememberServer: true
            property bool pinToSidebar: false
            property bool connecting: false
            property string errorText: ""
            property var discoveredShares: []

            radius: 28
            color: FileManagerStyle.colSurfaceLow
            clip: true

            function protocolIcon(proto: string): string {
                if (proto === "sftp")
                    return "terminal";
                if (proto === "ftps")
                    return "lock";
                if (proto === "ftp")
                    return "dns";
                return "lan";
            }

            function detectProtocol(uri: string): string {
                const low = String(uri ?? "").trim().toLowerCase();
                if (low.startsWith("smb://"))
                    return "smb";
                if (low.startsWith("sftp://"))
                    return "sftp";
                if (low.startsWith("ftps://") || low.startsWith("ftpis://"))
                    return "ftps";
                if (low.startsWith("ftp://"))
                    return "ftp";
                return "";
            }

            function normalizedUri(): string {
                let raw = uriField.text.trim();
                if (!raw)
                    return "";
                if (panel.protocol === "smb") {
                    raw = raw.replace(/\\/g, "/");
                    if (raw.startsWith("//"))
                        raw = "smb:" + raw;
                }
                if (!panel.detectProtocol(raw)) {
                    let prefix = "smb://";
                    if (panel.protocol === "sftp")
                        prefix = "sftp://";
                    else if (panel.protocol === "ftp")
                        prefix = panel.useFtps ? "ftps://" : "ftp://";
                    raw = prefix + raw;
                }
                return raw;
            }

            function connectNow(overrideUri, overrideUser, overrideDomain, overrideAnon, overridePinned): void {
                const uri = overrideUri ? String(overrideUri).trim() : panel.normalizedUri();
                if (!uri) {
                    panel.errorText = Translation.tr("Enter a server address.");
                    return;
                }
                const proto = panel.detectProtocol(uri);
                if (!proto) {
                    panel.errorText = Translation.tr("Only smb://, sftp://, ftp://, and ftps:// addresses are supported.");
                    return;
                }
                const user = overrideUser !== undefined ? String(overrideUser) : userField.text.trim();
                const dom = overrideDomain !== undefined ? String(overrideDomain) : domainField.text.trim();
                const pass = overrideUri ? "" : passField.text;
                const supportsAnon = proto === "smb" || proto === "ftp" || proto === "ftps";
                const anon = overrideAnon !== undefined ? Boolean(overrideAnon) : (supportsAnon && !overrideUri && panel.anonymous);

                panel.errorText = "";
                panel.discoveredShares = [];
                panel.connecting = true;
                FileManagerService.mountNetwork(uri, user, dom, pass, anon, res => {
                    panel.connecting = false;
                    if (res && res.ok) {
                        panel.discoveredShares = [];
                        if (panel.rememberServer || panel.pinToSidebar || overrideUri) {
                            const cleanLabel = uri.replace(/^(smb|sftp|ftps|ftpis|ftp):\/\//i, "");
                            const pinned = overridePinned !== undefined ? Boolean(overridePinned) : Boolean(panel.pinToSidebar);
                            root.store.addSavedServer(uri, cleanLabel, proto, user, dom, pinned, anon);
                        }
                        root.store.connectServerOpen = false;
                        if (res.mount && res.mount.length > 0) {
                            root.store.navigate(res.mount);
                        }
                        root.store.showToast(Translation.tr("Connected to %1").arg(uri), panel.protocolIcon(proto), "", null);
                    } else {
                        panel.discoveredShares = Array.isArray(res?.shares) ? res.shares : [];
                        // A saved server connected from the list: its fields are still empty.
                        if (res?.needsPassword && overrideUri)
                            panel.fill({ uri: uri, username: user, domain: dom, error: res.error });
                        else
                            panel.errorText = String(res?.error ?? Translation.tr("Connection failed"));
                    }
                }, panel.rememberServer);
            }

            /// A saved server that needs its password typed.
            function fill(srv: var): void {
                const proto = panel.detectProtocol(srv.uri);
                panel.protocol = proto === "ftps" ? "ftp" : proto || "smb";
                panel.useFtps = proto === "ftps";
                panel.anonymous = false;
                uriField.text = srv.uri;
                userField.text = srv.username ?? "";
                domainField.text = srv.domain ?? "";
                passField.text = "";
                panel.errorText = String(srv.error ?? "");
                passField.forceActiveFocus();
            }
            function takeRetry(): void {
                const srv = root.store?.serverRetry;
                if (!srv)
                    return;
                root.store.serverRetry = null;
                panel.fill(srv);
            }
            Component.onCompleted: panel.takeRetry()
            Connections {
                target: root.store
                function onServerRetryChanged() { panel.takeRetry(); }
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 18
                spacing: 14

                // Header (matches DetailsPanel top bar)
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    Rectangle {
                        implicitWidth: 32
                        implicitHeight: 32
                        radius: 16
                        color: FileManagerStyle.colPrimaryContainer

                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: "dns"
                            iconSize: 17
                            color: FileManagerStyle.colOnPrimaryContainer
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        StyledText {
                            text: Translation.tr("Network")
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            color: FileManagerStyle.colPrimary
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: Translation.tr("Connect to server")
                            elide: Text.ElideRight
                            font.pixelSize: 16
                            font.weight: Font.Bold
                            font.variableAxes: FileManagerStyle.axesRound
                            color: FileManagerStyle.colOnSurface
                        }
                    }

                    RippleButton {
                        implicitWidth: 32
                        implicitHeight: 32
                        buttonRadius: 16
                        colBackground: FileManagerStyle.colSurfaceContainer
                        colBackgroundHover: FileManagerStyle.colSurfaceHigh
                        onClicked: root.store.connectServerOpen = false
                        contentItem: Item {
                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: "close"
                                iconSize: 17
                                color: FileManagerStyle.colOnSurfaceVariant
                            }
                        }
                    }
                }

                // Protocol chips (M3EChip with dashed unselected outline)
                Flow {
                    Layout.fillWidth: true
                    spacing: 8

                    M3EChip {
                        label: "Samba (SMB)"
                        symbol: "lan"
                        selected: panel.protocol === "smb"
                        onClicked: {
                            panel.protocol = "smb";
                            panel.errorText = "";
                            panel.discoveredShares = [];
                        }
                    }

                    M3EChip {
                        label: "SFTP (SSH)"
                        symbol: "terminal"
                        selected: panel.protocol === "sftp"
                        onClicked: {
                            panel.protocol = "sftp";
                            panel.errorText = "";
                            panel.discoveredShares = [];
                        }
                    }

                    M3EChip {
                        label: "FTP / FTPS"
                        symbol: panel.useFtps ? "lock" : "dns"
                        selected: panel.protocol === "ftp"
                        onClicked: {
                            panel.protocol = "ftp";
                            panel.errorText = "";
                            panel.discoveredShares = [];
                        }
                    }

                    M3EChip {
                        label: Translation.tr("Cloud (rclone)")
                        symbol: "cloud"
                        selected: panel.protocol === "rclone"
                        onClicked: {
                            panel.protocol = "rclone";
                            panel.errorText = "";
                            panel.discoveredShares = [];
                            FileManagerService.loadRcloneRemotes(null);
                        }
                    }
                }

                // Server URI field
                ColumnLayout {
                    visible: panel.protocol !== "rclone"
                    Layout.fillWidth: true
                    spacing: 6
                    StyledText {
                        text: Translation.tr("Server address")
                        font.pixelSize: 12
                        font.weight: Font.Bold
                        color: FileManagerStyle.colSubtext
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 42
                        radius: 14
                        color: FileManagerStyle.colSurfaceContainer

                        HoverHandler {
                            cursorShape: Qt.IBeamCursor
                        }

                        TextInput {
                            id: uriField
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 14
                            verticalAlignment: TextInput.AlignVCenter
                            font.pixelSize: 13
                            font.family: Appearance.font.family.monospace
                            color: FileManagerStyle.colOnSurface
                            selectionColor: FileManagerStyle.colPrimaryContainer
                            selectedTextColor: FileManagerStyle.colOnPrimaryContainer
                            clip: true
                            onAccepted: panel.connectNow()

                            StyledText {
                                anchors.fill: parent
                                verticalAlignment: Text.AlignVCenter
                                visible: uriField.text.length === 0
                                text: panel.protocol === "smb"
                                    ? "smb://192.168.1.10/share"
                                    : (panel.protocol === "ftp"
                                        ? (panel.useFtps ? "ftps://192.168.1.10:21/path" : "ftp://192.168.1.10:21/path")
                                        : "sftp://user@host:22/path")
                                font.pixelSize: 13
                                font.family: Appearance.font.family.monospace
                                color: FileManagerStyle.colSubtext
                                opacity: 0.7
                            }
                        }
                    }
                }

                // Credentials
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    visible: panel.protocol !== "rclone" && !((panel.protocol === "smb" || panel.protocol === "ftp") && panel.anonymous)
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 40
                            radius: 14
                            color: FileManagerStyle.colSurfaceContainer

                            HoverHandler {
                                cursorShape: Qt.IBeamCursor
                            }

                            TextInput {
                                id: userField
                                anchors.fill: parent
                                anchors.leftMargin: 14
                                anchors.rightMargin: 14
                                verticalAlignment: TextInput.AlignVCenter
                                font.pixelSize: 13
                                color: FileManagerStyle.colOnSurface
                                selectionColor: FileManagerStyle.colPrimaryContainer
                                selectedTextColor: FileManagerStyle.colOnPrimaryContainer
                                clip: true
                                onAccepted: panel.connectNow()

                                StyledText {
                                    anchors.fill: parent
                                    verticalAlignment: Text.AlignVCenter
                                    visible: userField.text.length === 0
                                    text: Translation.tr("Username (optional)")
                                    font.pixelSize: 12
                                    color: FileManagerStyle.colSubtext
                                    opacity: 0.7
                                }
                            }
                        }

                        Rectangle {
                            visible: panel.protocol === "smb"
                            Layout.preferredWidth: 104
                            implicitHeight: 40
                            radius: 14
                            color: FileManagerStyle.colSurfaceContainer

                            HoverHandler {
                                cursorShape: Qt.IBeamCursor
                            }

                            TextInput {
                                id: domainField
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                verticalAlignment: TextInput.AlignVCenter
                                font.pixelSize: 13
                                color: FileManagerStyle.colOnSurface
                                selectionColor: FileManagerStyle.colPrimaryContainer
                                selectedTextColor: FileManagerStyle.colOnPrimaryContainer
                                clip: true
                                onAccepted: panel.connectNow()

                                StyledText {
                                    anchors.fill: parent
                                    verticalAlignment: Text.AlignVCenter
                                    visible: domainField.text.length === 0
                                    text: Translation.tr("Domain")
                                    font.pixelSize: 12
                                    color: FileManagerStyle.colSubtext
                                    opacity: 0.7
                                }
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 40
                        radius: 14
                        color: FileManagerStyle.colSurfaceContainer

                        HoverHandler {
                            cursorShape: Qt.IBeamCursor
                        }

                        TextInput {
                            id: passField
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 14
                            verticalAlignment: TextInput.AlignVCenter
                            echoMode: TextInput.Password
                            font.pixelSize: 13
                            color: FileManagerStyle.colOnSurface
                            selectionColor: FileManagerStyle.colPrimaryContainer
                            selectedTextColor: FileManagerStyle.colOnPrimaryContainer
                            clip: true
                            onAccepted: panel.connectNow()

                            StyledText {
                                anchors.fill: parent
                                verticalAlignment: Text.AlignVCenter
                                visible: passField.text.length === 0
                                text: Translation.tr("Password (optional)")
                                font.pixelSize: 12
                                color: FileManagerStyle.colSubtext
                                opacity: 0.7
                                elide: Text.ElideRight
                            }
                        }
                    }
                }

                // Option chips (M3EChip with dashed unselected outline)
                Flow {
                    visible: panel.protocol !== "rclone"
                    Layout.fillWidth: true
                    spacing: 8

                    M3EChip {
                        visible: panel.protocol === "ftp"
                        label: "FTPS (TLS)"
                        symbol: panel.useFtps ? "lock" : "lock_open"
                        selected: panel.useFtps
                        onClicked: panel.useFtps = !panel.useFtps
                    }

                    M3EChip {
                        visible: panel.protocol === "smb" || panel.protocol === "ftp"
                        label: Translation.tr("Anonymous")
                        symbol: panel.anonymous ? "check" : "person_off"
                        selected: panel.anonymous
                        onClicked: panel.anonymous = !panel.anonymous
                    }

                    M3EChip {
                        label: Translation.tr("Remember")
                        symbol: panel.rememberServer ? "bookmark" : "bookmark_border"
                        selected: panel.rememberServer
                        onClicked: {
                            panel.rememberServer = !panel.rememberServer;
                            if (!panel.rememberServer)
                                panel.pinToSidebar = false;
                        }
                    }

                    M3EChip {
                        label: Translation.tr("Add to sidebar")
                        symbol: panel.pinToSidebar ? "keep" : "keep_off"
                        selected: panel.pinToSidebar
                        onClicked: {
                            panel.pinToSidebar = !panel.pinToSidebar;
                            if (panel.pinToSidebar)
                                panel.rememberServer = true;
                        }
                    }
                }

                // Discovered SMB shares picker (when user entered bare host/IP)
                ColumnLayout {
                    visible: panel.protocol === "smb" && (panel.discoveredShares ?? []).length > 0
                    Layout.fillWidth: true
                    spacing: 6

                    StyledText {
                        text: Translation.tr("Available shares")
                        font.pixelSize: 12
                        font.weight: Font.Bold
                        color: FileManagerStyle.colSubtext
                    }

                    Flow {
                        Layout.fillWidth: true
                        spacing: 6

                        Repeater {
                            model: panel.discoveredShares ?? []
                            delegate: M3EChip {
                                required property var modelData
                                label: String(modelData)
                                symbol: "folder_shared"
                                selected: false
                                onClicked: {
                                    const base = panel.normalizedUri().replace(/\/+$/, "");
                                    uriField.text = base + "/" + String(modelData);
                                    panel.connectNow();
                                }
                            }
                        }
                    }
                }

                // Error message
                Rectangle {
                    visible: panel.errorText.length > 0
                    Layout.fillWidth: true
                    implicitHeight: errLbl.implicitHeight + 18
                    radius: 14
                    color: FileManagerStyle.colErrorContainer

                    StyledText {
                        id: errLbl
                        anchors.fill: parent
                        anchors.margins: 9
                        text: panel.errorText
                        wrapMode: Text.WordWrap
                        font.pixelSize: 12
                        color: FileManagerStyle.colOnErrorContainer
                    }
                }

                // Connecting indicator
                M3EWavyProgressBar {
                    visible: panel.connecting
                    Layout.fillWidth: true
                    value: 0.65
                    running: panel.connecting
                    indicatorColor: FileManagerStyle.colPrimary
                    trackColor: FileManagerStyle.colSurfaceHighest
                }

                // Connect primary button
                RippleButton {
                    visible: panel.protocol !== "rclone"
                    Layout.fillWidth: true
                    implicitHeight: 42
                    buttonRadius: 21
                    enabled: !panel.connecting
                    colBackground: FileManagerStyle.colPrimary
                    colBackgroundHover: FileManagerStyle.colPrimaryHover
                    onClicked: panel.connectNow()

                    contentItem: Item {
                        Row {
                            anchors.centerIn: parent
                            spacing: 8
                            MaterialSymbol {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "link"
                                iconSize: 18
                                color: FileManagerStyle.colOnPrimary
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: panel.connecting ? Translation.tr("Connecting…") : Translation.tr("Connect")
                                font.pixelSize: 14
                                font.weight: Font.Bold
                                font.variableAxes: FileManagerStyle.axesRound
                                color: FileManagerStyle.colOnPrimary
                            }
                        }
                    }
                }

                // ── Cloud (rclone) Accounts & Step-by-Step Guide ────────
                Flickable {
                    visible: panel.protocol === "rclone"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    contentWidth: width
                    contentHeight: rcloneCol.implicitHeight
                    clip: true

                    ColumnLayout {
                        id: rcloneCol
                        width: parent.width
                        spacing: 10

                        // Detected rclone status
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: rcloneStatusRow.implicitHeight + 18
                            radius: 16
                            color: FileManagerService.rcloneInstalled
                                ? FileManagerStyle.colPrimaryContainer
                                : FileManagerStyle.colErrorContainer

                            RowLayout {
                                id: rcloneStatusRow
                                anchors.fill: parent
                                anchors.margins: 10
                                spacing: 8

                                MaterialSymbol {
                                    text: FileManagerService.rcloneInstalled ? "cloud_done" : "cloud_off"
                                    iconSize: 18
                                    color: FileManagerService.rcloneInstalled
                                        ? FileManagerStyle.colOnPrimaryContainer
                                        : FileManagerStyle.colOnErrorContainer
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    wrapMode: Text.WordWrap
                                    text: FileManagerService.rcloneInstalled
                                        ? `${FileManagerService.rcloneVersion || "rclone"} · ${(FileManagerService.rcloneRemotes ?? []).length} ${Translation.tr("remote(s)")}`
                                        : Translation.tr("rclone is not installed. Install rclone to mount cloud accounts.")
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    color: FileManagerService.rcloneInstalled
                                        ? FileManagerStyle.colOnPrimaryContainer
                                        : FileManagerStyle.colOnErrorContainer
                                }
                            }
                        }

                        // Detected remotes list (including shell's ii-gdrive)
                        Repeater {
                            model: FileManagerService.rcloneRemotes ?? []
                            delegate: Rectangle {
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: 48
                                radius: 16
                                color: FileManagerStyle.colSurface

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 8
                                    spacing: 8

                                    MaterialSymbol {
                                        text: modelData.mounted ? "cloud_done" : "cloud"
                                        iconSize: 18
                                        color: modelData.mounted ? FileManagerStyle.colPrimary : FileManagerStyle.colSubtext
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 0
                                        StyledText {
                                            Layout.fillWidth: true
                                            elide: Text.ElideRight
                                            text: String(modelData.label || modelData.name)
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                            color: FileManagerStyle.colOnSurface
                                        }
                                        StyledText {
                                            text: `${modelData.type || "cloud"} · ${modelData.mounted ? Translation.tr("Mounted") : Translation.tr("Ready to mount")}`
                                            font.pixelSize: 11
                                            color: FileManagerStyle.colSubtext
                                        }
                                    }

                                    RippleButton {
                                        implicitHeight: 30
                                        implicitWidth: remBtnLbl.implicitWidth + 18
                                        buttonRadius: 15
                                        colBackground: modelData.mounted ? FileManagerStyle.colSecondaryContainer : FileManagerStyle.colPrimaryContainer
                                        colBackgroundHover: modelData.mounted ? FileManagerStyle.colSecondaryContainerHover : FileManagerStyle.colPrimaryContainerHover
                                        onClicked: {
                                            if (modelData.mounted && modelData.mount) {
                                                root.store.connectServerOpen = false;
                                                root.store.navigate(String(modelData.mount));
                                                return;
                                            }
                                            panel.connecting = true;
                                            panel.errorText = "";
                                            FileManagerService.mountRcloneRemote(String(modelData.name), res => {
                                                panel.connecting = false;
                                                if (res && res.ok && res.mount) {
                                                    root.store.connectServerOpen = false;
                                                    root.store.navigate(String(res.mount));
                                                    root.store.showToast(Translation.tr("Connected to %1").arg(String(modelData.label || modelData.name)), "cloud_done", "", null);
                                                } else {
                                                    panel.errorText = String(res?.error ?? Translation.tr("Failed to mount remote"));
                                                }
                                            });
                                        }
                                        contentItem: StyledText {
                                            id: remBtnLbl
                                            anchors.centerIn: parent
                                            text: modelData.mounted ? Translation.tr("Open") : Translation.tr("Mount")
                                            font.pixelSize: 12
                                            font.weight: Font.Bold
                                            color: modelData.mounted ? FileManagerStyle.colOnSecondaryContainer : FileManagerStyle.colOnPrimaryContainer
                                        }
                                    }
                                }
                            }
                        }

                        // Step-by-step guide to add cloud accounts via rclone
                        StyledText {
                            Layout.topMargin: 4
                            text: Translation.tr("ADD A CLOUD ACCOUNT VIA RCLONE")
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            color: FileManagerStyle.colSubtext
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: guideCol.implicitHeight + 22
                            radius: 18
                            color: FileManagerStyle.colSurface

                            ColumnLayout {
                                id: guideCol
                                anchors.fill: parent
                                anchors.margins: 12
                                spacing: 8

                                StyledText {
                                    Layout.fillWidth: true
                                    wrapMode: Text.WordWrap
                                    text: Translation.tr("Cloud drives (Google Drive, OneDrive, Dropbox, S3, Nextcloud…) are added exclusively through rclone. If Google Drive Backup is configured in Shell Settings, it appears automatically.")
                                    font.pixelSize: 12
                                    color: FileManagerStyle.colSubtext
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    wrapMode: Text.WordWrap
                                    text: Translation.tr("1. Click \"Open rclone config\" below (or run `rclone config` in a terminal).")
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                    color: FileManagerStyle.colOnSurface
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    wrapMode: Text.WordWrap
                                    text: Translation.tr("2. Type `n` for New remote, pick a name (e.g. `gdrive` or `onedrive`), and choose your cloud provider.")
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                    color: FileManagerStyle.colOnSurface
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    wrapMode: Text.WordWrap
                                    text: Translation.tr("3. Complete the browser OAuth login, confirm with `y`, and quit (`q`).")
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                    color: FileManagerStyle.colOnSurface
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    wrapMode: Text.WordWrap
                                    text: Translation.tr("4. Click \"Refresh remotes\" — your account will appear automatically in Network & cloud.")
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                    color: FileManagerStyle.colOnSurface
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.topMargin: 4
                                    spacing: 8

                                    RippleButton {
                                        Layout.fillWidth: true
                                        implicitHeight: 38
                                        buttonRadius: 19
                                        colBackground: FileManagerStyle.colPrimary
                                        colBackgroundHover: FileManagerStyle.colPrimaryHover
                                        onClicked: FileManagerService.openRcloneConfigTerminal()
                                        contentItem: Row {
                                            anchors.centerIn: parent
                                            spacing: 6
                                            MaterialSymbol {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "terminal"
                                                iconSize: 16
                                                color: FileManagerStyle.colOnPrimary
                                            }
                                            StyledText {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: Translation.tr("Open rclone config")
                                                font.pixelSize: 12
                                                font.weight: Font.Bold
                                                color: FileManagerStyle.colOnPrimary
                                            }
                                        }
                                    }

                                    RippleButton {
                                        implicitHeight: 38
                                        implicitWidth: 38
                                        buttonRadius: 19
                                        colBackground: FileManagerStyle.colSecondaryContainer
                                        colBackgroundHover: FileManagerStyle.colSecondaryContainerHover
                                        onClicked: {
                                            FileManagerService.loadRcloneRemotes(() => {
                                                root.store.showToast(Translation.tr("Refreshed rclone remotes"), "refresh", "", null);
                                            });
                                        }
                                        contentItem: MaterialSymbol {
                                            anchors.centerIn: parent
                                            text: "refresh"
                                            iconSize: 17
                                            color: FileManagerStyle.colOnSecondaryContainer
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Saved / Recent servers
                StyledText {
                    visible: (root.store?.savedServers ?? []).length > 0
                    Layout.topMargin: 4
                    text: Translation.tr("Saved servers")
                    font.pixelSize: 12
                    font.weight: Font.Bold
                    color: FileManagerStyle.colSubtext
                }

                ListView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: 6
                    model: root.store?.savedServers ?? []

                    delegate: Rectangle {
                        id: serverRow
                        required property var modelData
                        readonly property bool renaming: root.store?.renamingServerUri === modelData.uri
                        width: ListView.view.width
                        height: 50
                        radius: 16
                        color: FileManagerStyle.colSurfaceContainer

                        function commitRename(): void {
                            if (!serverRow.renaming)
                                return;
                            root.store.renameSavedServer(modelData.uri, nameField.text);
                            root.store.renamingServerUri = "";
                        }
                        function cancelRename(): void {
                            if (serverRow.renaming)
                                root.store.renamingServerUri = "";
                        }
                        onRenamingChanged: {
                            if (serverRow.renaming) {
                                nameField.text = String(modelData.label || "");
                                nameField.forceActiveFocus();
                                nameField.selectAll();
                            }
                        }
                        Component.onCompleted: {
                            if (serverRow.renaming) {
                                nameField.text = String(modelData.label || "");
                                nameField.forceActiveFocus();
                                nameField.selectAll();
                            }
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 8
                            spacing: 8

                            MaterialSymbol {
                                text: panel.protocolIcon(String(modelData.protocol || "smb"))
                                iconSize: 18
                                color: FileManagerStyle.colPrimary
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                StyledText {
                                    visible: !serverRow.renaming
                                    Layout.fillWidth: true
                                    text: String(modelData.label || modelData.uri)
                                    elide: Text.ElideRight
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    color: FileManagerStyle.colOnSurface
                                }
                                // The name, editable: Enter or the check keeps it, Escape leaves it;
                                // an empty name goes back to the address.
                                TextInput {
                                    id: nameField
                                    visible: serverRow.renaming
                                    Layout.fillWidth: true
                                    clip: true
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    color: FileManagerStyle.colOnSurface
                                    selectionColor: FileManagerStyle.colPrimaryContainer
                                    selectedTextColor: FileManagerStyle.colOnPrimaryContainer
                                    selectByMouse: true
                                    onAccepted: serverRow.commitRename()
                                    Keys.onEscapePressed: event => {
                                        serverRow.cancelRename();
                                        event.accepted = true;
                                    }
                                    Rectangle {
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.bottom
                                        height: 1
                                        color: FileManagerStyle.colPrimary
                                    }
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    text: String(modelData.uri)
                                    elide: Text.ElideRight
                                    font.pixelSize: 11
                                    color: FileManagerStyle.colSubtext
                                }
                            }

                            RippleButton {
                                implicitWidth: 28
                                implicitHeight: 28
                                buttonRadius: 14
                                colBackground: serverRow.renaming ? FileManagerStyle.colSecondaryContainer : "transparent"
                                colBackgroundHover: serverRow.renaming ? FileManagerStyle.colSecondaryContainerHover : FileManagerStyle.colSurfaceHigh
                                onClicked: {
                                    if (serverRow.renaming)
                                        serverRow.commitRename();
                                    else
                                        root.store.renamingServerUri = modelData.uri;
                                }
                                StyledToolTip {
                                    text: serverRow.renaming ? Translation.tr("Save name") : Translation.tr("Rename")
                                }
                                contentItem: Item {
                                    MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: serverRow.renaming ? "check" : "edit"
                                        iconSize: 15
                                        color: serverRow.renaming ? FileManagerStyle.colOnSecondaryContainer : FileManagerStyle.colSubtext
                                    }
                                }
                            }

                            RippleButton {
                                implicitWidth: 28
                                implicitHeight: 28
                                buttonRadius: 14
                                colBackground: modelData.pinnedToSidebar ? FileManagerStyle.colSecondaryContainer : "transparent"
                                colBackgroundHover: modelData.pinnedToSidebar ? FileManagerStyle.colSecondaryContainerHover : FileManagerStyle.colSurfaceHigh
                                onClicked: {
                                    const pinned = root.store.toggleSavedServerSidebar(modelData.uri);
                                    root.store.showToast(
                                        pinned
                                            ? Translation.tr("Added %1 to sidebar").arg(String(modelData.label || modelData.uri))
                                            : Translation.tr("Removed %1 from sidebar").arg(String(modelData.label || modelData.uri)),
                                        pinned ? "keep" : "keep_off",
                                        "",
                                        null
                                    );
                                }
                                StyledToolTip {
                                    text: modelData.pinnedToSidebar ? Translation.tr("Remove from sidebar") : Translation.tr("Add to sidebar")
                                }
                                contentItem: Item {
                                    MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: modelData.pinnedToSidebar ? "keep" : "keep_off"
                                        iconSize: 15
                                        color: modelData.pinnedToSidebar ? FileManagerStyle.colOnSecondaryContainer : FileManagerStyle.colSubtext
                                    }
                                }
                            }

                            RippleButton {
                                implicitWidth: 32
                                implicitHeight: 32
                                buttonRadius: 16
                                enabled: !panel.connecting
                                colBackground: FileManagerStyle.colPrimaryContainer
                                colBackgroundHover: FileManagerStyle.colPrimaryContainerHover
                                onClicked: panel.connectNow(modelData.uri, modelData.username || "", modelData.domain || "", Boolean(modelData.anonymous), Boolean(modelData.pinnedToSidebar))
                                contentItem: Item {
                                    MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: "arrow_forward"
                                        iconSize: 16
                                        color: FileManagerStyle.colOnPrimaryContainer
                                    }
                                }
                            }

                            RippleButton {
                                implicitWidth: 28
                                implicitHeight: 28
                                buttonRadius: 14
                                colBackground: "transparent"
                                colBackgroundHover: FileManagerStyle.colSurfaceHigh
                                onClicked: root.store.removeSavedServer(modelData.uri)
                                contentItem: Item {
                                    MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: "delete_outline"
                                        iconSize: 15
                                        color: FileManagerStyle.colSubtext
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
