pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.services
import qs.music

// Last.fm integration panel inside Preferences.
MusicPane {
    id: root
    title: Translation.tr("Last.fm")
    description: Translation.tr("Scrobble what you play and show Now Playing.")

    readonly property string setupCommand: "~/.config/quickshell/ii/scripts/ytmusic/integrations lastfm-keys"
    property bool commandCopied: false

    readonly property var prefs: MusicIntegrations.prefs || ({})
    readonly property var info: MusicIntegrations.info || ({})
    readonly property string username: info.username || ""
    readonly property string status: info.lastfmStatus || ""
    readonly property bool isLastFmError: ["login", "finish", "logout", "lastfmSave", "sync"].includes(MusicIntegrations.errorAction || "")
    readonly property string errorCode: isLastFmError ? (MusicIntegrations.error || "") : ""
    readonly property string action: MusicIntegrations.action || ""
    readonly property bool ready: MusicIntegrations.ready
    readonly property bool busy: MusicIntegrations.busy
    readonly property int pendingCount: Number(info.pending || 0)
    readonly property bool lastfmEnabled: !!prefs.lastfm
    readonly property bool privateMode: !!prefs.private
    readonly property bool isSilent: !!info.silent

    readonly property bool connected: username.length > 0 && status !== "signedOut"
    readonly property bool awaiting: MusicIntegrations.awaitingAuthorization
    readonly property bool enabledWithoutUser: !connected && !awaiting && lastfmEnabled

    readonly property string effectiveCode: errorCode.length > 0 ? errorCode : status
    readonly property bool notConfigured: effectiveCode === "lastfm_not_configured"
    readonly property bool keysUnavailable: effectiveCode === "lastfm_not_configured"
        || effectiveCode === "keyring_unavailable"
        || effectiveCode === "invalid_credentials"
    readonly property bool pendingAuth: errorCode === "authorization_pending"
    readonly property bool needsReauth: status === "authRequired"
        || errorCode === "token_expired"
        || errorCode === "login_required"
        || status === "rejected"
    // The missing-keys notice no longer applies once mpris-scrobbler can sign in without them.
    readonly property bool showNotice: !(notConfigured && external)
        && (errorCode.length > 0
            || status === "authRequired"
            || status === "rejected"
            || status === "lastfm_not_configured"
            || status === "keyring_unavailable"
            || status === "invalid_credentials")

    readonly property var notice: {
        switch (root.effectiveCode) {
        case "authorization_pending":
            return {
                tone: "pending",
                symbol: "hourglass_top",
                title: Translation.tr("Authorization pending"),
                body: Translation.tr("Approve access in your browser, then choose Finish."),
                command: ""
            };
        case "token_expired":
            return {
                tone: "error",
                symbol: "schedule",
                title: Translation.tr("Authorization expired"),
                body: Translation.tr("Start a new authorization in your browser."),
                command: ""
            };
        case "lastfm_not_configured":
            return {
                tone: "info",
                symbol: "key",
                title: Translation.tr("Last.fm needs setup"),
                body: Translation.tr("Install mpris-scrobbler to sign in without personal API keys, or run this command in a terminal to configure your own Last.fm API keys, then try again."),
                command: root.setupCommand
            };
        case "invalid_credentials":
            return {
                tone: "error",
                symbol: "key_off",
                title: Translation.tr("Invalid Last.fm credentials"),
                body: Translation.tr("The configured API credentials were rejected. Check them and try again."),
                command: ""
            };
        case "keyring_unavailable":
            return {
                tone: "error",
                symbol: "lock",
                title: Translation.tr("System keyring unavailable"),
                body: Translation.tr("Unlock or start your Secret Service keyring, then try again."),
                command: ""
            };
        case "browser_unavailable":
            return {
                tone: "error",
                symbol: "open_in_browser",
                title: Translation.tr("Could not open browser"),
                body: Translation.tr("Check that a default browser is available."),
                command: ""
            };
        case "login_required":
            return {
                tone: "error",
                symbol: "login",
                title: Translation.tr("Authorization required"),
                body: Translation.tr("Start authorization in your browser."),
                command: ""
            };
        case "authRequired":
            return {
                tone: "error",
                symbol: "lock_clock",
                title: Translation.tr("Reauthorization required"),
                body: Translation.tr("Your saved session is no longer valid."),
                command: ""
            };
        case "rejected":
            return {
                tone: "error",
                symbol: "error",
                title: Translation.tr("Request rejected"),
                body: Translation.tr("Try reauthorizing in your browser."),
                command: ""
            };
        case "lastfm_error":
            return {
                tone: "error",
                symbol: "cloud_off",
                title: Translation.tr("Could not reach Last.fm"),
                body: Translation.tr("Try again in a moment."),
                command: ""
            };
        default:
            return {
                tone: "error",
                symbol: "error",
                title: Translation.tr("Something went wrong"),
                body: Translation.tr("Try again."),
                command: ""
            };
        }
    }

    readonly property color noticeBg: root.notice.tone === "pending"
        ? MusicStyle.colTertiaryContainer
        : (root.notice.tone === "info" ? MusicStyle.colSecondaryContainer : MusicStyle.colErrorContainer)
    readonly property color noticeFg: root.notice.tone === "pending"
        ? MusicStyle.colOnTertiaryContainer
        : (root.notice.tone === "info" ? MusicStyle.colOnSecondaryContainer : MusicStyle.colOnErrorContainer)

    onEffectiveCodeChanged: {
        commandCopied = false;
        copyResetTimer.stop();
    }

    function copySetupCommand(): void {
        Quickshell.clipboardText = root.setupCommand;
        commandCopied = true;
        copyResetTimer.restart();
    }

    Timer {
        id: copyResetTimer
        interval: 2000
        repeat: false
        onTriggered: root.commandCopied = false
    }

    readonly property string connectedDescription: {
        if (status === "authRequired")
            return Translation.tr("Reauthorization required");
        if (isSilent)
            return Translation.tr("Silent mode · paused");
        if (privateMode)
            return Translation.tr("Private mode · paused");
        if (status === "offline")
            return pendingCount > 0
                ? Translation.tr("Offline · %1 pending").arg(pendingCount)
                : Translation.tr("Offline · retrying");
        if (pendingCount > 0)
            return Translation.tr("Connected · %1 pending").arg(pendingCount);
        return Translation.tr("Connected");
    }

    function confirmLogout(): void {
        const body = pendingCount > 0
            ? Translation.tr("Removes the saved session and permanently deletes %1 pending scrobbles.").arg(pendingCount)
            : Translation.tr("Removes the saved session and any pending scrobbles on this device.");
        MusicStore.confirm({
            icon: "link_off",
            danger: true,
            title: Translation.tr("Disconnect Last.fm?"),
            body: body,
            extraText: Translation.tr("To revoke access on Last.fm, use your Last.fm account settings."),
            actionIcon: "link_off",
            action: Translation.tr("Disconnect"),
            run: () => MusicIntegrations.logout()
        });
    }

    // Inline error / info / pending notice (single place for error details).
    Rectangle {
        Layout.fillWidth: true
        visible: root.showNotice
        clip: true
        radius: MusicStyle.cardCoverRadius
        color: root.noticeBg
        implicitHeight: noticeRow.implicitHeight + MusicStyle.gap * 2
        Accessible.role: Accessible.AlertMessage
        Accessible.name: root.notice.title

        RowLayout {
            id: noticeRow
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: MusicStyle.formRowPad
            anchors.rightMargin: MusicStyle.gapSmall
            spacing: MusicStyle.gap

            Item {
                Layout.alignment: Qt.AlignTop
                Layout.topMargin: 2
                implicitWidth: MusicStyle.iconMedium
                implicitHeight: MusicStyle.iconMedium
                clip: true

                MusicIcon {
                    anchors.centerIn: parent
                    symbol: root.notice.symbol
                    size: MusicStyle.iconMedium
                    color: root.noticeFg
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: MusicStyle.gapTiny

                MusicText {
                    Layout.fillWidth: true
                    text: root.notice.title
                    wrapMode: Text.Wrap
                    color: root.noticeFg
                    font.pixelSize: MusicStyle.textLabelSize
                    font.weight: MusicStyle.textLabelWeight
                }
                MusicText {
                    Layout.fillWidth: true
                    text: root.notice.body
                    wrapMode: Text.Wrap
                    color: root.noticeFg
                    opacity: 0.88
                    font.pixelSize: MusicStyle.textSmallSize
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.topMargin: MusicStyle.gapTiny
                    visible: (root.notice.command || "").length > 0
                    clip: true
                    radius: MusicStyle.radiusSmall
                    color: MusicStyle.colLayer1
                    border.width: 1
                    border.color: MusicStyle.colOutline
                    implicitHeight: Math.max(MusicStyle.iconButtonTiny, commandRow.implicitHeight + MusicStyle.gapTiny * 2)

                    RowLayout {
                        id: commandRow
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: MusicStyle.gap
                        anchors.rightMargin: MusicStyle.gapTiny
                        spacing: MusicStyle.gapSmall

                        TextEdit {
                            id: commandText
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            Layout.alignment: Qt.AlignVCenter
                            text: root.notice.command || ""
                            readOnly: true
                            selectByMouse: true
                            wrapMode: TextEdit.WrapAnywhere
                            color: MusicStyle.colOnSurface
                            selectionColor: MusicStyle.colPrimaryContainer
                            selectedTextColor: MusicStyle.colOnPrimaryContainer
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: MusicStyle.textCaptionSize
                            Accessible.role: Accessible.StaticText
                            Accessible.name: root.notice.command || ""
                        }

                        MusicIconButton {
                            Layout.alignment: Qt.AlignVCenter
                            size: MusicStyle.iconButtonTiny
                            iconPx: MusicStyle.iconSmall
                            kind: "text-surface"
                            symbol: root.commandCopied ? "check" : "content_copy"
                            label: root.commandCopied ? Translation.tr("Copied") : Translation.tr("Copy command")
                            onClicked: root.copySetupCommand()
                        }
                    }
                }
            }

            MusicIconButton {
                Layout.alignment: Qt.AlignTop
                visible: root.errorCode.length > 0
                size: MusicStyle.iconButtonTiny
                iconPx: MusicStyle.iconSmall
                kind: root.notice.tone === "pending" ? "ontc-soft" : "text-neutral"
                customIconColor: root.noticeFg
                symbol: "close"
                label: Translation.tr("Dismiss")
                onClicked: MusicIntegrations.clearError()
            }
        }
    }

    readonly property bool external: MusicMpris.available && !root.connected
        && !root.lastfmEnabled && !root.awaiting

    MusicFormRow {
        Layout.fillWidth: true
        visible: root.external
        symbol: "radio"
        title: MusicMpris.connected ? Translation.tr("Connected via MPRIS") : "mpris-scrobbler"
        description: MusicMpris.failed ? Translation.tr("Could not connect to Last.fm. Try again.")
            : root.privateMode ? Translation.tr("Paused in private mode.")
            : MusicMpris.pending ? Translation.tr("Approve mpris-scrobbler in your browser, then select Finish.")
            : Translation.tr("Send tracks from ii Music only. No personal API key required.")

        MusicButton {
            kind: MusicMpris.connected ? "tonal" : "filled"
            size: MusicStyle.iconButtonMedium
            symbol: MusicMpris.connected ? "link_off" : (MusicMpris.pending ? "check" : "open_in_new")
            label: MusicMpris.connected ? Translation.tr("Disconnect")
                : MusicMpris.pending ? Translation.tr("Finish") : Translation.tr("Authorize")
            busy: MusicMpris.busy
            isEnabled: root.ready && !MusicMpris.busy && !root.isSilent
                && (MusicMpris.connected || !root.privateMode)
            onClicked: MusicMpris.auth(MusicMpris.connected ? "logout" : MusicMpris.pending ? "session" : "token")
        }
    }

    MusicSwitchRow {
        Layout.fillWidth: true
        visible: root.external && MusicMpris.connected
        symbol: "radio"
        title: Translation.tr("Enable Last.fm")
        checked: !MusicMpris.paused
        enabledSwitch: !MusicMpris.busy && !root.isSilent
        onToggled: value => MusicMpris.auth(value ? "resume" : "pause")
    }

    MusicButton {
        visible: root.external && MusicMpris.pending
        kind: "tonal"
        label: Translation.tr("Cancel")
        isEnabled: !MusicMpris.busy
        onClicked: MusicMpris.auth("logout")
    }

    // Name what the optional mpris-scrobbler path still needs.
    MusicFormRow {
        Layout.fillWidth: true
        visible: !root.external && !root.connected && !root.awaiting && !root.enabledWithoutUser
        first: true
        last: false
        symbol: "radio"
        title: "mpris-scrobbler"
        description: MusicMpris.failed
            ? Translation.tr("Could not check mpris-scrobbler. Try again.")
            : Translation.tr("Install %1 to sign in from your browser with no personal Last.fm API key.")
                .arg(MusicMpris.missing.length > 0 ? MusicMpris.missing.join(", ") : "mpris-scrobbler")

        MusicButton {
            kind: "tonal"
            size: MusicStyle.iconButtonMedium
            symbol: "refresh"
            label: Translation.tr("Check again")
            busy: MusicMpris.busy
            isEnabled: MusicMpris.started && !MusicMpris.busy
            onClicked: MusicMpris.auth("status")
        }
    }

    // Native integration remains available without the optional helper.
    MusicFormRow {
        Layout.fillWidth: true
        visible: !root.external && !root.connected && !root.awaiting && !root.enabledWithoutUser
        first: false
        last: true
        symbol: root.notConfigured ? "key" : (root.keysUnavailable ? "cloud_off" : "key")
        title: root.notConfigured
            ? Translation.tr("Setup required")
            : (root.keysUnavailable ? Translation.tr("Unavailable") : Translation.tr("Not connected"))
        description: root.showNotice
            ? ""
            : (root.isSilent
                ? Translation.tr("Sign-in is disabled in silent mode.")
                : Translation.tr("Authorize directly in your browser using your own Last.fm API key."))

        MusicButton {
            kind: root.keysUnavailable ? "tonal" : "filled"
            size: MusicStyle.iconButtonMedium
            symbol: root.keysUnavailable ? "refresh" : "open_in_new"
            label: root.keysUnavailable
                ? Translation.tr("Try again")
                : (root.needsReauth ? Translation.tr("Reauthorize") : Translation.tr("Authorize"))
            busy: root.busy && root.action === "login"
            isEnabled: root.ready && !root.busy && !root.isSilent
            onClicked: MusicIntegrations.login()
        }
    }

    // Service enabled but username unavailable (e.g., restarted in private mode):
    // allow turning it off without prompting a new login.
    MusicSwitchRow {
        Layout.fillWidth: true
        visible: root.enabledWithoutUser
        symbol: "radio"
        title: Translation.tr("Last.fm enabled")
        description: root.privateMode
            ? Translation.tr("Account unavailable while private mode is on.")
            : Translation.tr("Account details are currently unavailable.")
        checked: root.lastfmEnabled
        enabledSwitch: root.ready && !root.busy && !root.isSilent
        onToggled: value => MusicIntegrations.save({ lastfm: value })
    }

    // Authorizing in browser (always shown while awaiting, even during reauth).
    MusicFormRow {
        Layout.fillWidth: true
        visible: root.awaiting
        first: true
        last: false
        symbol: "open_in_browser"
        title: root.pendingAuth ? Translation.tr("Waiting for authorization") : Translation.tr("Finish in your browser")
        description: Translation.tr("Approve ii Music, then select Finish.")
    }

    Rectangle {
        Layout.fillWidth: true
        visible: root.awaiting
        topLeftRadius: MusicStyle.trackInnerRadius
        topRightRadius: MusicStyle.trackInnerRadius
        bottomLeftRadius: MusicStyle.trackGroupRadius
        bottomRightRadius: MusicStyle.trackGroupRadius
        color: MusicStyle.colLayer2
        implicitHeight: authActions.implicitHeight + MusicStyle.gap * 2

        Flow {
            id: authActions
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: MusicStyle.formRowPad
            anchors.rightMargin: MusicStyle.formRowPad
            spacing: MusicStyle.gapSmall
            layoutDirection: Qt.RightToLeft

            MusicButton {
                kind: "filled"
                size: MusicStyle.iconButtonMedium
                symbol: "check"
                label: Translation.tr("Finish")
                busy: root.busy && root.action === "finish"
                isEnabled: root.ready && !root.busy
                onClicked: MusicIntegrations.finish()
            }

            MusicButton {
                kind: "tonal"
                size: MusicStyle.iconButtonMedium
                symbol: "refresh"
                label: Translation.tr("Open again")
                busy: root.busy && root.action === "login"
                isEnabled: root.ready && !root.busy && !root.isSilent
                onClicked: MusicIntegrations.login()
            }

            MusicDashedButton {
                size: MusicStyle.iconButtonMedium
                label: Translation.tr("Cancel")
                isEnabled: !root.busy
                onClicked: MusicIntegrations.cancelLogin()
            }
        }
    }

    // Connected state (hidden while reauthorizing).
    MusicFormRow {
        Layout.fillWidth: true
        visible: root.connected && !root.awaiting
        first: true
        last: false
        symbol: "account_circle"
        title: root.username
        description: root.connectedDescription

        MusicButton {
            visible: root.needsReauth
            kind: "filled"
            size: MusicStyle.iconButtonMedium
            symbol: "open_in_new"
            label: Translation.tr("Reauthorize")
            busy: root.busy && root.action === "login"
            isEnabled: root.ready && !root.busy && !root.isSilent
            onClicked: MusicIntegrations.login()
        }

        MusicButton {
            visible: !root.needsReauth && root.pendingCount > 0 && root.lastfmEnabled && !root.isSilent && !root.privateMode
            kind: "tonal"
            size: MusicStyle.iconButtonMedium
            symbol: "sync"
            label: Translation.tr("Sync")
            busy: root.busy && root.action === "sync"
            isEnabled: root.ready && !root.busy && !root.isSilent && !root.privateMode
            onClicked: MusicIntegrations.sync()
        }
    }

    MusicSwitchRow {
        Layout.fillWidth: true
        visible: root.connected && !root.awaiting
        first: false
        last: false
        symbol: "radio"
        title: Translation.tr("Enable Last.fm")
        description: root.privateMode ? Translation.tr("Paused in private mode.") : ""
        checked: root.lastfmEnabled
        enabledSwitch: root.ready && !root.busy && !root.isSilent
        onToggled: value => MusicIntegrations.save({ lastfm: value })
    }

    MusicFormRow {
        Layout.fillWidth: true
        visible: root.connected && !root.awaiting
        first: false
        last: true
        symbol: "logout"
        title: Translation.tr("Disconnect")
        description: root.pendingCount > 0
            ? Translation.tr("Removes session and %1 pending scrobbles.").arg(root.pendingCount)
            : ""

        MusicButton {
            kind: "error"
            size: MusicStyle.iconButtonMedium
            symbol: "link_off"
            label: Translation.tr("Disconnect")
            busy: root.busy && root.action === "logout"
            isEnabled: root.ready && !root.busy && !root.isSilent
            onClicked: root.confirmLogout()
        }
    }
}
