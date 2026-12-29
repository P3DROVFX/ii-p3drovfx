pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// 20 Preferences (§9.21), in tabs: appearance, audio, sources and account, integrations,
// shortcuts. Every choice applies and saves at once.
MusicPage {
    id: root
    model: []
    property string tab: root.tabs.some(t => t.id === root.args.tab) ? root.args.tab : "appearance"
    readonly property var tabs: [
        { id: "appearance", label: Translation.tr("Appearance"), symbol: "palette" },
        { id: "audio", label: Translation.tr("Audio"), symbol: "graphic_eq" },
        { id: "downloads", label: Translation.tr("Downloads"), symbol: "download" },
        { id: "sources", label: Translation.tr("Sources and account"), symbol: "dns" },
        { id: "integrations", label: Translation.tr("Integrations"), symbol: "extension" },
        { id: "shortcuts", label: Translation.tr("Shortcuts"), symbol: "keyboard" }
    ]
    readonly property var shortcuts: [
        { keys: ["Space"], text: Translation.tr("Play or pause") },
        { keys: ["Ctrl", "→"], text: Translation.tr("Next track") },
        { keys: ["Ctrl", "←"], text: Translation.tr("Previous track") },
        { keys: ["Ctrl", "↑"], text: Translation.tr("Volume up") },
        { keys: ["Ctrl", "↓"], text: Translation.tr("Volume down") },
        { keys: ["M"], text: Translation.tr("Mute") },
        { keys: ["F"], text: Translation.tr("Ambient mode") },
        { keys: ["Ctrl", "M"], text: Translation.tr("Mini player") },
        { keys: ["Ctrl", "B"], text: Translation.tr("Minimize to the tray") },
        { keys: ["Ctrl", "A"], text: Translation.tr("Select every song of the list") },
        { keys: ["Ctrl", Translation.tr("click")], text: Translation.tr("Select songs one by one") },
        { keys: ["Shift", Translation.tr("click")], text: Translation.tr("Select a range of songs") },
        { keys: ["L"], text: Translation.tr("Like the current track") },
        { keys: ["S"], text: Translation.tr("Shuffle") },
        { keys: ["R"], text: Translation.tr("Repeat") },
        { keys: ["Q"], text: Translation.tr("Queue") },
        { keys: ["Ctrl", "F"], text: Translation.tr("Search") },
        { keys: ["F5"], text: Translation.tr("Refresh the page (or Ctrl+R)") },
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
            meta: Translation.tr("How the app looks and sounds, where the music comes from and what it connects to.")
        }
        MusicChipRow {
            width: parent.width
            items: root.tabs
            selectedId: root.tab
            onSelected: id => root.tab = id
        }
        Item { width: 1; height: MusicStyle.gapLarge }
        MusicPane {
            width: parent.width
            visible: root.tab === "appearance"
            title: Translation.tr("Home style")
            description: Translation.tr("The style only changes Home and navigation; the other pages stay the same.")
            RowLayout {
                Layout.fillWidth: true
                spacing: MusicStyle.gap
                Keys.onLeftPressed: {
                    const idx = MusicStore.homeStyles.indexOf(MusicStore.homeStyle);
                    MusicStore.homeStyle = MusicStore.homeStyles[(idx + MusicStore.homeStyles.length - 1) % MusicStore.homeStyles.length];
                }
                Keys.onRightPressed: {
                    const idx = MusicStore.homeStyles.indexOf(MusicStore.homeStyle);
                    MusicStore.homeStyle = MusicStore.homeStyles[(idx + 1) % MusicStore.homeStyles.length];
                }
                MusicStyleOption {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 1
                    styleId: "rail"
                    name: Translation.tr("A · Classic")
                    description: Translation.tr("Side rail and shelves")
                    selected: MusicStore.homeStyle === "rail"
                    onClicked: MusicStore.homeStyle = "rail"
                }
                MusicStyleOption {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 1
                    styleId: "dock"
                    name: Translation.tr("B · Expressive")
                    description: Translation.tr("Banners and floating bar")
                    selected: MusicStore.homeStyle === "dock"
                    onClicked: MusicStore.homeStyle = "dock"
                }
                MusicStyleOption {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 1
                    styleId: "immersive"
                    name: Translation.tr("C · Immersive")
                    description: Translation.tr("Top pill navigation and media showcase")
                    selected: MusicStore.homeStyle === "immersive"
                    onClicked: MusicStore.homeStyle = "immersive"
                }
            }
        }
        Item {
            width: parent.width
            height: MusicStyle.gap
            visible: root.tab === "appearance"
        }
        // Dock style: only the expressive layout has the dock.
        MusicPane {
            width: parent.width
            visible: root.tab === "appearance" && MusicStore.homeStyle === "dock"
            title: Translation.tr("Dock")
            description: Translation.tr("How the player and the tabs sit at the bottom of the expressive layout. A style that does not fit the window uses Stacked.")
            GridLayout {
                id: dockGrid
                Layout.fillWidth: true
                columns: root.width < MusicStyle.narrowBreakpoint ? 2 : 3
                columnSpacing: MusicStyle.gap
                rowSpacing: MusicStyle.gap
                readonly property var options: [
                    { id: "stacked", name: Translation.tr("Stacked"), description: Translation.tr("Mini player over the tabs") },
                    { id: "split", name: Translation.tr("Split pill"), description: Translation.tr("Player and tabs side by side on one low line") },
                    { id: "widget", name: Translation.tr("Cover widget"), description: Translation.tr("Tabs alone; the player becomes a widget with the cover") },
                    { id: "cover", name: Translation.tr("Pill with cover"), description: Translation.tr("Stacked, with the cover filling the player") },
                    { id: "ring", name: Translation.tr("Pill with ring"), description: Translation.tr("Everything in one capsule, with a progress ring") },
                    { id: "tabs", name: Translation.tr("Player in the tabs"), description: Translation.tr("The player is a segment of the tab bar") }
                ]
                Repeater {
                    model: dockGrid.options
                    MusicDockOption {
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        styleId: modelData.id
                        name: modelData.name
                        description: modelData.description
                        selected: MusicStore.dockStyle === modelData.id
                        onClicked: MusicStore.dockStyle = modelData.id
                    }
                }
            }
        }
        Item {
            width: parent.width
            height: MusicStyle.gap
            visible: root.tab === "appearance" && MusicStore.homeStyle === "dock"
        }
        // Now Playing design: independent of the Home style.
        MusicPane {
            width: parent.width
            visible: root.tab === "appearance"
            title: Translation.tr("Now playing")
            description: Translation.tr("The design of the full player.")
            GridLayout {
                Layout.fillWidth: true
                columns: width >= 760 ? 3 : width >= 480 ? 2 : 1
                columnSpacing: MusicStyle.gap
                rowSpacing: MusicStyle.gap
                MusicStyleOption {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 1
                    styleId: "np-classic"
                    name: Translation.tr("Classic")
                    description: Translation.tr("Cover shape beside the title and controls")
                    selected: MusicStore.npStyle === "classic"
                    onClicked: MusicStore.npStyle = "classic"
                }
                MusicStyleOption {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 1
                    styleId: "np-cover"
                    name: Translation.tr("Cover")
                    description: Translation.tr("The cover fills the page; the whole app takes its colours")
                    selected: MusicStore.npStyle === "cover"
                    onClicked: MusicStore.npStyle = "cover"
                }
                MusicStyleOption {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 1
                    styleId: "np-clean"
                    name: Translation.tr("Clean")
                    description: Translation.tr("Centered cover with progress ring and clean controls")
                    selected: MusicStore.npStyle === "clean"
                    onClicked: MusicStore.npStyle = "clean"
                }
                MusicStyleOption {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 1
                    styleId: "np-marquee"
                    name: Translation.tr("Marquee")
                    description: Translation.tr("The title fills the page and lights up as the song plays; drag it to seek")
                    selected: MusicStore.npStyle === "marquee"
                    onClicked: MusicStore.npStyle = "marquee"
                }
                MusicStyleOption {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 1
                    styleId: "np-curtain"
                    name: Translation.tr("Curtain")
                    description: Translation.tr("The cover hangs in bars that move with the sound and mark the time; drag them to seek")
                    selected: MusicStore.npStyle === "curtain"
                    onClicked: MusicStore.npStyle = "curtain"
                }
                MusicStyleOption {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 1
                    styleId: "np-relief"
                    name: Translation.tr("Relief")
                    description: Translation.tr("A living contour map with the cover at its summit, moving with the music")
                    selected: MusicStore.npStyle === "relief"
                    onClicked: MusicStore.npStyle = "relief"
                }
            }
        }
        Item {
            width: parent.width
            height: MusicStyle.gap
            visible: root.tab === "appearance"
        }
        // Album art colour extraction: scheme selector + optional Now Playing-only scope.
        MusicPane {
            width: parent.width
            visible: root.tab === "appearance"
            title: Translation.tr("Album art colors")
            description: Translation.tr("How Cover, Marquee, Curtain and Relief build colours from the playing track's artwork.")
            MusicSwitchRow {
                Layout.fillWidth: true
                symbol: "fullscreen"
                title: Translation.tr("Only inside Now playing")
                description: Translation.tr("Limit album art colours to Now playing and keep the rest of ii Music on the shell theme.")
                checked: MusicStore.artColorsNowPlayingOnly
                onToggled: value => MusicStore.artColorsNowPlayingOnly = value
            }
            MusicText {
                Layout.topMargin: MusicStyle.gapSmall
                text: Translation.tr("Color scheme")
                color: MusicStyle.colOnSurface
                font.pixelSize: MusicStyle.textLabelSize
                font.weight: MusicStyle.textLabelWeight
            }
            Flow {
                Layout.fillWidth: true
                spacing: MusicStyle.gapSmall
                readonly property var schemes: [
                    { id: "scheme-fidelity",    label: Translation.tr("Fidelity") },
                    { id: "scheme-content",     label: Translation.tr("Content") },
                    { id: "scheme-vibrant",     label: Translation.tr("Vibrant") },
                    { id: "scheme-expressive",  label: Translation.tr("Expressive") },
                    { id: "scheme-tonal-spot",  label: Translation.tr("Tonal Spot") },
                    { id: "scheme-intense",     label: Translation.tr("Intense") },
                    { id: "scheme-neutral",     label: Translation.tr("Neutral") },
                    { id: "scheme-monochrome",  label: Translation.tr("Monochrome") },
                    { id: "scheme-fruit-salad", label: Translation.tr("Fruit Salad") },
                    { id: "scheme-rainbow",     label: Translation.tr("Rainbow") },
                    { id: "auto",               label: Translation.tr("Follow shell") }
                ]
                Repeater {
                    model: parent.schemes
                    MusicChip {
                        required property var modelData
                        exclusiveRole: true
                        label: modelData.label
                        selected: MusicStore.artColorScheme === modelData.id
                        onClicked: MusicStore.artColorScheme = modelData.id
                    }
                }
            }
        }
        Item {
            width: parent.width
            height: MusicStyle.gap
            visible: root.tab === "appearance"
        }
        ColumnLayout {
            width: parent.width
            spacing: MusicStyle.gap
            MusicPane {
                visible: root.tab === "sources"
                Layout.fillWidth: true
                title: Translation.tr("Sources")
                MusicFormRow {
                    Layout.fillWidth: true
                    symbol: MusicSources.local ? "hard_drive" : MusicSources.online ? "public" : "dns"
                    title: MusicSources.name
                    description: {
                        const fCount = (MusicSources.folders || []).length;
                        const sCount = (MusicSources.servers || []).length;
                        const fText = fCount === 1
                            ? Translation.tr("1 local folder")
                            : Translation.tr("%1 local folders").arg(fCount);
                        const sText = sCount === 1
                            ? Translation.tr("1 server")
                            : Translation.tr("%1 servers").arg(sCount);
                        return fText + " · " + sText;
                    }
                    MusicButton {
                        kind: "tonal"
                        size: MusicStyle.iconButtonMedium
                        symbol: "tune"
                        label: Translation.tr("Manage")
                        onClicked: MusicSources.openSettings()
                    }
                }
            }
            MusicPane {
                visible: root.tab === "sources"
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
                visible: root.tab === "sources" && MusicStore.caps.historySync && MusicStore.signedIn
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
            MusicPane {
                visible: root.tab === "audio"
                Layout.fillWidth: true
                title: Translation.tr("Mixer")
                MusicSwitchRow {
                    Layout.fillWidth: true
                    symbol: "join_inner"
                    title: Translation.tr("Mix songs like a DJ")
                    description: Translation.tr("Adds a Mix button to the queue and to playlists, so songs blend on the beat. Downloads and analyzes the next songs, which uses more data and processing.")
                    last: !mixOptions.visible
                    checked: MusicStore.mixer
                    onToggled: value => MusicStore.mixer = value
                }
                ColumnLayout {
                    id: mixOptions
                    Layout.fillWidth: true
                    visible: MusicStore.mixer
                    spacing: MusicStyle.rowGap
                    MusicSwitchRow {
                        Layout.fillWidth: true
                        first: false
                        last: false
                        symbol: "all_inclusive"
                        title: Translation.tr("Mix everything I play")
                        description: Translation.tr("Any song, playlist or radio blends by itself. The Mix button in Now Playing and in the queue is this same switch.")
                        checked: MusicStore.mixAlways
                        onToggled: value => MusicStore.mixAlways = value
                    }
                    MusicSwitchRow {
                        Layout.fillWidth: true
                        first: false
                        last: !MusicStore.npFullPage
                        symbol: "swap_vert"
                        title: Translation.tr("Choose the order of the songs")
                        description: Translation.tr("Puts songs that go together next to each other. What you move by hand stays where you put it.")
                        checked: MusicStore.mixOrder
                        onToggled: value => MusicStore.mixOrder = value
                    }
                    MusicSwitchRow {
                        Layout.fillWidth: true
                        first: false
                        visible: MusicStore.npFullPage
                        symbol: "lyrics"
                        title: Translation.tr("Mix lyrics page")
                        description: Translation.tr("Large lyrics with timing controls while Mix is on. Off, the Now Playing style shows its own lyrics.")
                        checked: MusicStore.mixLyricsPage
                        onToggled: value => MusicStore.mixLyricsPage = value
                    }
                    MusicText {
                        Layout.topMargin: MusicStyle.gap
                        text: Translation.tr("Automatic mixing style")
                        color: MusicStyle.colOnSurface
                        font.pixelSize: MusicStyle.textLabelSize
                        font.weight: MusicStyle.textLabelWeight
                    }
                    MusicSegmented {
                        Layout.fillWidth: true
                        items: [
                            { id: "smooth", label: Translation.tr("Smooth"), symbol: "waves" },
                            { id: "club", label: Translation.tr("Club"), symbol: "nightlife" },
                            { id: "wild", label: Translation.tr("Wild"), symbol: "bolt" }
                        ]
                        selectedId: MusicStore.mixTaste
                        onSelected: id => MusicStore.mixTaste = id
                    }
                    MusicText {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: MusicStore.mixTaste === "smooth" ? Translation.tr("Long, quiet blends, almost without effects.")
                            : MusicStore.mixTaste === "wild" ? Translation.tr("Loops, beat rolls, chops and vinyl brakes all the time.")
                            : Translation.tr("Varied blends with echoes, risers and drops, like a DJ set.")
                        color: MusicStyle.colSubtext
                        font.pixelSize: MusicStyle.textSmallSize
                    }
                }
                Loader {
                    Layout.fillWidth: true
                    active: MusicStore.mixer && !MusicMix.available
                    visible: active
                    sourceComponent: MixDepsCard {}
                }
            }
            MusicPane {
                visible: root.tab === "audio"
                Layout.fillWidth: true
                title: Translation.tr("Playback")
                MusicSwitchRow {
                    Layout.fillWidth: true
                    last: false
                    symbol: "autoplay"
                    title: Translation.tr("Autoplay")
                    description: Translation.tr("When the queue ends, continues with similar songs. The same control is in the Queue.")
                    checked: MusicPlayer.autoplay
                    onToggled: value => MusicPlayer.setAutoplay(value)
                }
                MusicSwitchRow {
                    Layout.fillWidth: true
                    first: false
                    last: false
                    symbol: "tab_close"
                    title: Translation.tr("Keep playing when the window closes")
                    description: Translation.tr("The app stays in the system tray and frees the memory of its interface.")
                    checked: MusicStore.closeToTray
                    onToggled: value => MusicStore.closeToTray = value
                }
                MusicSwitchRow {
                    Layout.fillWidth: true
                    first: false
                    last: false
                    symbol: "graphic_eq"
                    title: Translation.tr("Level the volume")
                    description: Translation.tr("Keeps songs at a similar loudness, on every source. Uses ReplayGain tags when the file has them.")
                    checked: MusicStore.normalize
                    onToggled: value => MusicStore.normalize = value
                }
                MusicFormRow {
                    Layout.fillWidth: true
                    first: false
                    symbol: "speed"
                    title: Translation.tr("Podcast speed")
                    description: Translation.tr("Songs always play at normal speed.")
                    Repeater {
                        model: [1, 1.2, 1.5, 2]
                        MusicChip {
                            required property real modelData
                            exclusiveRole: true
                            label: String(modelData).replace(".", Qt.locale().decimalPoint) + "×"
                            selected: MusicStore.episodeSpeed === modelData
                            onClicked: MusicStore.episodeSpeed = modelData
                        }
                    }
                }
            }
            DownloadsPrefsPane {
                Layout.fillWidth: true
                visible: root.tab === "downloads"
            }
            MusicStatusRow {
                Layout.fillWidth: true
                visible: root.tab === "integrations" && root.hasIntegrationError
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
                visible: root.tab === "integrations"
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
                visible: root.tab === "integrations"
            }
            MusicPane {
                visible: root.tab === "shortcuts"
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
                visible: root.tab === "appearance"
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
        Item { width: 1; height: MusicStyle.gapLarge }
    }
}
