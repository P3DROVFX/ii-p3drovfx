pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// 20 Preferências (§9.21): home style selector (applies and saves homeStyle at once),
// playback and history switches, session, keyboard shortcuts, colours note.
MusicPage {
    id: root
    model: []
    readonly property var shortcuts: [
        { keys: ["Space"], text: Translation.tr("Play or pause") },
        { keys: ["Ctrl", "→"], text: Translation.tr("Next track") },
        { keys: ["Ctrl", "←"], text: Translation.tr("Previous track") },
        { keys: ["Ctrl", "↑"], text: Translation.tr("Volume up") },
        { keys: ["Ctrl", "↓"], text: Translation.tr("Volume down") },
        { keys: ["M"], text: Translation.tr("Mute") },
        { keys: ["Ctrl", "F"], text: Translation.tr("Search") },
        { keys: ["Ctrl", "P"], text: Translation.tr("Now playing") },
        { keys: ["Alt", "←"], text: Translation.tr("Back") },
        { keys: ["Alt", "→"], text: Translation.tr("Forward") }
    ]
    readonly property bool hasIntegrationError: MusicIntegrations.error.length > 0
        && ["refresh", "save"].indexOf(MusicIntegrations.errorAction) !== -1
    readonly property bool hasDiscordId: String(MusicIntegrations.prefs?.discordId ?? "").trim().length > 0
    readonly property bool discordEnabled: Boolean(MusicIntegrations.prefs?.discord)
    readonly property bool privateMode: Boolean(MusicIntegrations.prefs?.private)
    readonly property string discordStatus: String(MusicIntegrations.info?.discordStatus ?? "")

    function integrationErrorText(): string {
        if (MusicIntegrations.errorAction === "save")
            return Translation.tr("Could not save integration setting");
        if (MusicIntegrations.errorAction === "refresh")
            return Translation.tr("Could not load integration settings");
        return Translation.tr("Integration request failed");
    }

    function discordStatusLabel(): string {
        if (!MusicIntegrations.ready)
            return MusicIntegrations.error.length > 0
                ? Translation.tr("Status unavailable")
                : Translation.tr("Checking status…");
        if (!root.hasDiscordId)
            return Translation.tr("Unavailable");
        if (root.privateMode)
            return Translation.tr("Paused (private mode)");
        if (!root.discordEnabled)
            return Translation.tr("Off");
        switch (root.discordStatus) {
        case "connected": return Translation.tr("Connected");
        case "connecting": return Translation.tr("Connecting…");
        case "unavailable": return Translation.tr("Discord client not found");
        default: return Translation.tr("Waiting for playback");
        }
    }

    function discordDescription(): string {
        if (!MusicIntegrations.ready) {
            return MusicIntegrations.error.length > 0
                ? Translation.tr("Could not read Discord integration status.")
                : Translation.tr("Loading integration settings…");
        }
        if (!root.hasDiscordId)
            return Translation.tr("Not available yet. The Discord application has not been configured for this app.");
        if (root.privateMode)
            return Translation.tr("Private mode is on, so Discord activity is hidden.");
        if (!root.discordEnabled)
            return Translation.tr("Share what you are listening to on your Discord profile.");
        switch (root.discordStatus) {
        case "connected": return Translation.tr("Showing what you are listening to in Discord.");
        case "connecting": return Translation.tr("Connecting to your Discord desktop client…");
        case "unavailable": return Translation.tr("Keep Discord open on this computer to share your activity.");
        default: return Translation.tr("Presence updates while a track is playing.");
        }
    }

    Component.onCompleted: MusicIntegrations.refresh()

    Timer {
        interval: 5000
        repeat: true
        running: root.visible && MusicNav.currentPage === "preferences"
            && (root.Window.window?.active ?? true) && !MusicIntegrations.busy
        onTriggered: MusicIntegrations.refresh()
    }

    header: Column {
        width: root.width
        MusicHero {
            width: parent.width
            spec: MusicStyle.heroSpec.preferences
            caption: Translation.tr("App settings")
            title: Translation.tr("Preferences")
            meta: Translation.tr("Choose the Home style. The style only changes Home and navigation; the other pages stay the same.")
            side: RowLayout {
                spacing: MusicStyle.gap
                Keys.onLeftPressed: MusicStore.homeStyle = "rail"
                Keys.onRightPressed: MusicStore.homeStyle = "dock"
                MusicStyleOption {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    styleId: "rail"
                    name: Translation.tr("A · Classic")
                    description: Translation.tr("Side rail and shelves")
                    selected: MusicStore.homeStyle === "rail"
                    onClicked: MusicStore.homeStyle = "rail"
                }
                MusicStyleOption {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    styleId: "dock"
                    name: Translation.tr("B · Expressive")
                    description: Translation.tr("Banners and floating bar")
                    selected: MusicStore.homeStyle === "dock"
                    onClicked: MusicStore.homeStyle = "dock"
                }
            }
        }
        GridLayout {
            width: parent.width
            columns: root.width < MusicStyle.narrowBreakpoint ? 1 : 2
            columnSpacing: MusicStyle.gap
            rowSpacing: MusicStyle.gap
            ColumnLayout {
                Layout.fillWidth: true
                Layout.preferredWidth: 5
                Layout.alignment: Qt.AlignTop
                spacing: MusicStyle.gap
                MusicPane {
                    Layout.fillWidth: true
                    title: Translation.tr("Playback")
                    MusicSwitchRow {
                        Layout.fillWidth: true
                        symbol: "autoplay"
                        title: Translation.tr("Autoplay")
                        description: Translation.tr("When the queue ends, continues with similar songs. Only for this session and starts off. The same control is in the Queue.")
                        checked: MusicPlayer.autoplay
                        onToggled: value => MusicPlayer.setAutoplay(value)
                    }
                }
                MusicPane {
                    Layout.fillWidth: true
                    visible: MusicStore.caps.historySync && MusicStore.signedIn
                    title: Translation.tr("History")
                    MusicSwitchRow {
                        Layout.fillWidth: true
                        symbol: "sync"
                        title: Translation.tr("Send what this app plays to your history")
                        description: Translation.tr("Off. It only applies to this session and does not change your Google Account history setting.")
                        checked: MusicStore.historySync
                        onToggled: value => MusicStore.setHistorySync(value)
                    }
                }
                MusicStatusRow {
                    Layout.fillWidth: true
                    visible: root.hasIntegrationError
                    symbol: "sync_problem"
                    text: root.integrationErrorText()
                    actionLabel: MusicIntegrations.errorAction === "save"
                        ? Translation.tr("Dismiss")
                        : Translation.tr("Try again")
                    Accessible.name: text
                    onRetry: {
                        if (MusicIntegrations.errorAction === "save")
                            MusicIntegrations.clearError();
                        else
                            MusicIntegrations.refresh();
                    }
                }
                MusicPane {
                    Layout.fillWidth: true
                    title: Translation.tr("Discord Rich Presence")
                    MusicSwitchRow {
                        Layout.fillWidth: true
                        symbol: "sports_esports"
                        title: Translation.tr("Show listening activity")
                        description: root.discordDescription()
                        checked: root.discordEnabled
                        enabledSwitch: MusicIntegrations.ready && !MusicIntegrations.busy && (root.hasDiscordId || root.discordEnabled)
                        Accessible.name: Translation.tr("Discord Rich Presence")
                        Accessible.description: root.discordStatusLabel() + ". " + root.discordDescription()
                        onToggled: value => MusicIntegrations.save({ discord: value })
                    }
                    MusicBadge {
                        text: root.discordStatusLabel()
                        variant: (!MusicIntegrations.ready && MusicIntegrations.error.length > 0)
                            || (root.hasDiscordId && root.discordEnabled && !root.privateMode && root.discordStatus === "unavailable")
                            ? "error"
                            : "default"
                        Accessible.name: Translation.tr("Discord status: %1").arg(text)
                    }
                }
                LastFmPane {
                    Layout.fillWidth: true
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                Layout.preferredWidth: 4
                Layout.alignment: Qt.AlignTop
                spacing: MusicStyle.gap
                MusicPane {
                    Layout.fillWidth: true
                    title: Translation.tr("Session")
                    MusicFormRow {
                        Layout.fillWidth: true
                        symbol: "account_circle"
                        title: MusicStore.signedIn ? (MusicStore.profile?.accountName || Translation.tr("Connected")) : Translation.tr("Guest")
                        description: MusicStore.signedIn ? Translation.tr("%1 · web session connected").arg(MusicStore.profile?.channelHandle || "") : Translation.tr("Sign in to see your library")
                        last: !MusicStore.signedIn
                        MusicButton {
                            kind: "tonal"
                            size: MusicStyle.iconButtonMedium
                            label: MusicStore.signedIn ? Translation.tr("View account") : Translation.tr("Sign in")
                            onClicked: MusicStore.signedIn ? MusicNav.go("account") : MusicStore.signIn()
                        }
                    }
                    MusicFormRow {
                        Layout.fillWidth: true
                        visible: MusicStore.signedIn
                        first: false
                        symbol: "logout"
                        title: Translation.tr("Sign out")
                        MusicButton {
                            kind: "error"
                            size: MusicStyle.iconButtonMedium
                            label: Translation.tr("Sign out")
                            onClicked: MusicStore.confirmSignOut(true)
                        }
                    }
                }
                MusicPane {
                    Layout.fillWidth: true
                    title: Translation.tr("Keyboard shortcuts")
                    Repeater {
                        model: root.shortcuts
                        RowLayout {
                            id: shortcutRow
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.preferredHeight: MusicStyle.keycapRow
                            spacing: MusicStyle.gapTiny
                            Repeater {
                                model: shortcutRow.modelData.keys
                                RowLayout {
                                    required property var modelData
                                    required property int index
                                    spacing: MusicStyle.gapTiny
                                    MusicText {
                                        visible: parent.index > 0
                                        text: "+"
                                        color: MusicStyle.colSubtext
                                    }
                                    MusicKeycap {
                                        variant: "table"
                                        text: parent.modelData
                                    }
                                }
                            }
                            MusicText {
                                Layout.fillWidth: true
                                Layout.leftMargin: MusicStyle.gap
                                text: shortcutRow.modelData.text
                                elide: Text.ElideRight
                                color: MusicStyle.colSubtext
                                font.pixelSize: MusicStyle.textBodySize
                            }
                        }
                    }
                }
                MusicPane {
                    Layout.fillWidth: true
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: MusicStyle.gap
                        MusicShapeIcon {
                            size: MusicStyle.iconButtonMedium
                            shape: "Flower"
                            symbol: "palette"
                            backgroundColor: MusicStyle.colTertiaryContainer
                            iconColor: MusicStyle.colOnTertiaryContainer
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            MusicText {
                                text: Translation.tr("Colors and font")
                                color: MusicStyle.colOnSurface
                                font.pixelSize: MusicStyle.genreTileTextSize
                                font.weight: MusicStyle.textSectionWeight
                            }
                            MusicText {
                                Layout.fillWidth: true
                                text: Translation.tr("They follow the ii theme. Change the wallpaper or the scheme in the shell.")
                                wrapMode: Text.Wrap
                                color: MusicStyle.colSubtext
                                font.pixelSize: MusicStyle.textSmallSize
                            }
                        }
                    }
                }
            }
        }
        Item { width: 1; height: MusicStyle.gapLarge }
    }
}
