pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.music
import QtQuick.Dialogs
import Quickshell.Io

Rectangle {
    id: root
    color: MusicStyle.colBackground
    // Cover Now Playing style: the current cover's palette themes the whole app (every
    // MusicStyle colour) and the player itself. Sampled once, here.
    NowPlayingPalette {
        id: coverPalette
        coverUrl: MusicStore.npStyle === "cover" ? (MusicPlayer.current?.coverUrl || "") : ""
    }
    Binding {
        target: MusicStyle
        property: "dynamic"
        value: MusicStore.npStyle === "cover" && coverPalette.sampled && coverPalette.coverUrl ? coverPalette.m3 : null
    }

    // The cover Now Playing's palette, for the header while it is open over it.
    readonly property var npScheme: npLoader.item && MusicStore.nowPlayingOpen ? npLoader.item.panelScheme : null

    readonly property bool serverSheetPushes: root.serverSheetOpen && root.width >= MusicStyle.sheetPushWidth
    readonly property bool sheetOpen: (sheetHost.open && sheetHost.pushes) || root.serverSheetPushes
    signal closeRequested()

    readonly property bool isWide: root.width >= MusicStyle.wideBreakpoint
    readonly property bool isNarrow: root.width < MusicStyle.narrowBreakpoint
    readonly property bool isMedium: !root.isWide && !root.isNarrow
    readonly property bool dockStyle: MusicStore.homeStyle === "dock"
    readonly property bool onHome: MusicNav.currentPage === "home"
    readonly property bool railIsCompact: !root.isWide || MusicStore.railCollapsed || root.sheetOpen
    readonly property bool playerIsCompact: root.isNarrow || root.sheetOpen
    readonly property bool isTextInputFocused: {
        const focused = Window.activeFocusItem;
        return focused instanceof TextInput || focused instanceof TextEdit;
    }

    readonly property var pageFiles: ({
        explore: "ExplorePage", charts: "ChartsPage", releases: "NewReleasesPage",
        moods: "MoodsPage", mood: "MoodCategoryPage", search: "SearchPage",
        library: "LibraryPage", liked: "LikedPage", history: "HistoryPage",
        uploads: "UploadsPage", playlist: "PlaylistPage", album: "AlbumPage",
        artist: "ArtistPage", radio: "RadioPage", podcast: "PodcastPage",
        episode: "EpisodePage", recap: "RecapPage", account: "AccountPage",
        signin: "SignInPage", preferences: "PreferencesPage", sources: "SourceSettingsPage"
    })
    readonly property string pageSubtitle: {
        // Now playing has no header of its own: the window header says where it plays from.
        if (MusicStore.nowPlayingOpen) {
            if (MusicNav.playingFromOtherSource && MusicNav.playingSourceLabel)
                return Translation.tr("Open in %1").arg(MusicNav.playingSourceLabel);
            const from = MusicPlayer.current?.source || MusicNav.playingSourceLabel || "";
            return from ? Translation.tr("Now playing · %1").arg(from) : Translation.tr("Now playing");
        }
        switch (MusicNav.currentPage) {
        case "home":
            if (!MusicSources.online) {
                return MusicSources.local
                    ? Translation.tr("Home · Local")
                    : (MusicSources.serverEmpty
                        ? Translation.tr("Server")
                        : Translation.tr("Home · %1").arg(MusicSources.name));
            }
            if (root.dockStyle) {
                const h = new Date().getHours();
                return Translation.tr("Home") + " · " + (h < 5 || h >= 18 ? Translation.tr("good evening")
                    : h < 12 ? Translation.tr("good morning") : Translation.tr("good afternoon"));
            }
            return MusicStore.signedIn
                ? Translation.tr("Home · account connected")
                : Translation.tr("Home");
        case "explore": return Translation.tr("Explore");
        case "charts": return Translation.tr("Charts");
        case "releases": return Translation.tr("New releases");
        case "moods": return Translation.tr("Moods and genres");
        case "mood": return MusicNav.currentArgs.title || Translation.tr("Moods and genres");
        case "uploads": return Translation.tr("Uploads");
        case "radio": return Translation.tr("Radio");
        case "podcast": return Translation.tr("Podcast");
        case "episode": return Translation.tr("Episode");
        case "recap": return Translation.tr("Recap");
        case "library": return Translation.tr("Library");
        case "liked": return Translation.tr("Liked songs");
        case "history": return Translation.tr("History");
        case "search": return MusicNav.currentArgs.q ? Translation.tr("Search · “%1”").arg(MusicNav.currentArgs.q) : Translation.tr("Search");
        case "queue": return Translation.tr("Queue");
        case "album": return Translation.tr("Album");
        case "artist": return Translation.tr("Artist");
        case "playlist": return Translation.tr("Playlist");
        case "account": return Translation.tr("Account");
        case "signin": return Translation.tr("Sign in");
        case "preferences": return Translation.tr("Preferences");
        case "sources": return Translation.tr("Sources");
        default: return Translation.tr("Home");
        }
    }

    readonly property var sourceTarget: {
        if (!MusicStore.nowPlayingOpen) return null;
        return MusicNav.sourceTargetOf(MusicPlayer.current);
    }
    readonly property bool canOpenSource: MusicStore.nowPlayingOpen
        && (MusicNav.playingFromOtherSource || root.sourceTarget !== null)

    function openSource(): void {
        if (!root.canOpenSource) return;
        MusicNav.openPlayingSource();
    }

    function focusSearch(): void {
        if (root.isNarrow) narrowBar.focusSearch();
        else wideBar.focusSearch();
    }

    // Rastreia botões laterais do mouse e cliques sem roubar cursorShape dos filhos (§11.1)
    TapHandler {
        acceptedButtons: Qt.BackButton
        onTapped: MusicNav.back()
    }
    TapHandler {
        acceptedButtons: Qt.ForwardButton
        onTapped: MusicNav.forward()
    }
    TapHandler {
        acceptedButtons: Qt.LeftButton
        grabPermissions: PointerHandler.TakeOverForbidden
        onPressedChanged: {
            if (pressed) MusicStore.keyboardNav = false;
        }
    }

    Keys.onPressed: event => {
        if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab
            || event.key === Qt.Key_Left || event.key === Qt.Key_Right
            || event.key === Qt.Key_Up || event.key === Qt.Key_Down) {
            MusicStore.keyboardNav = true;
        }
    }

    Shortcut {
        sequence: "Ctrl+F"
        onActivated: root.focusSearch()
    }
    Shortcut {
        sequence: "Alt+Left"
        onActivated: MusicNav.back()
    }
    Shortcut {
        sequence: "Alt+Right"
        onActivated: MusicNav.forward()
    }
    Shortcut {
        sequence: "Space"
        enabled: !root.isTextInputFocused
        onActivated: MusicPlayer.togglePlay()
    }
    Shortcut {
        sequence: "Ctrl+Right"
        onActivated: MusicPlayer.next()
    }
    Shortcut {
        sequence: "Ctrl+Left"
        onActivated: MusicPlayer.previous()
    }
    Shortcut {
        sequence: "Ctrl+Up"
        onActivated: MusicPlayer.adjustVolume(0.05)
    }
    Shortcut {
        sequence: "Ctrl+Down"
        onActivated: MusicPlayer.adjustVolume(-0.05)
    }
    Shortcut {
        sequence: "Ctrl+P"
        onActivated: MusicStore.nowPlayingOpen = !MusicStore.nowPlayingOpen && MusicPlayer.hasTrack
    }
    Shortcut {
        sequence: "M"
        enabled: !root.isTextInputFocused
        onActivated: MusicPlayer.toggleMute()
    }

    // Cover Now Playing: its backdrop continues behind the header (the player covers only
    // what is below it). Same page geometry as the player's piece, so they meet seamlessly.
    NowPlayingBackdrop {
        readonly property var np: npLoader.item
        visible: !!np && np.coverStyle && np.progress > 0 && opacity > 0
        opacity: np ? np.contentProgress : 0
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: sheetHost.topInset
        coverUrl: np && np.coverStyle ? (np.cur?.coverUrl || "") : ""
        surface: np ? np.coverPalette.surface : "black"
        pageHeight: root.height
        offsetY: 0
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.topMargin: MusicStyle.gapTiny
        anchors.leftMargin: MusicStyle.windowPadding
        anchors.rightMargin: MusicStyle.windowPadding
        anchors.bottomMargin: MusicStyle.windowPadding
        spacing: 0

        MusicTopBar {
            id: wideBar
            scheme: root.npScheme
            visible: !root.isNarrow
            suggestions: suggestionsPopup
            Layout.fillWidth: true
            subtitle: root.pageSubtitle
            subtitleClickable: root.canOpenSource
            railCollapsed: root.railIsCompact
            showRailToggle: !root.dockStyle
            dockHeader: root.dockStyle && root.onHome
            onToggleRail: MusicStore.railCollapsed = !MusicStore.railCollapsed
            onSubtitleClicked: root.openSource()
            onCloseRequested: root.closeRequested()
            onSearchSubmitted: query => MusicNav.go("search", { q: query })
        }

        MusicTopBarNarrow {
            id: narrowBar
            scheme: root.npScheme
            visible: root.isNarrow
            suggestions: suggestionsPopup
            Layout.fillWidth: true
            subtitle: root.pageSubtitle
            subtitleClickable: root.canOpenSource
            railCollapsed: root.railIsCompact
            showRailToggle: !root.dockStyle
            onToggleRail: MusicStore.railCollapsed = !MusicStore.railCollapsed
            onSubtitleClicked: root.openSource()
            onCloseRequested: root.closeRequested()
            onSearchSubmitted: query => MusicNav.go("search", { q: query })
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: MusicStyle.paneGap

            // Collapse/expand: the slot animates its width and clips; each rail keeps its own
            // width (no reflow inside) and the two cross-fade, so the rail folds instead of
            // jumping between layouts.
            Item {
                id: railSlot
                visible: !root.dockStyle
                Layout.fillHeight: true
                Layout.preferredWidth: root.railIsCompact ? railCompact.implicitWidth : railExpanded.implicitWidth
                Behavior on Layout.preferredWidth {
                    enabled: MusicStyle.animate
                    NumberAnimation {
                        duration: MusicStyle.motion.duration
                        easing.type: MusicStyle.motion.type
                        easing.bezierCurve: MusicStyle.motion.bezierCurve
                    }
                }
                clip: true

                MusicRail {
                    id: railExpanded
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: implicitWidth
                    opacity: root.railIsCompact ? 0 : 1
                    visible: opacity > 0
                    Behavior on opacity {
                        enabled: MusicStyle.animate
                        NumberAnimation { duration: MusicStyle.motionFast.duration }
                    }
                    onCreatePlaylistRequested: MusicStore.openSheet("playlistEdit", {})
                }

                MusicRailCompact {
                    id: railCompact
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: implicitWidth
                    opacity: root.railIsCompact ? 1 : 0
                    visible: opacity > 0
                    Behavior on opacity {
                        enabled: MusicStyle.animate
                        NumberAnimation { duration: MusicStyle.motionFast.duration }
                    }
                    onCreatePlaylistRequested: MusicStore.openSheet("playlistEdit", {})
                }
            }

            Item {
                id: contentArea
                objectName: "musicContentArea"
                Layout.fillWidth: true
                // A wide window makes room for the side sheet instead of covering the page.
                Layout.rightMargin: root.sheetOpen ? MusicStyle.sheetWidth + MusicStyle.paneGap : 0
                Layout.fillHeight: true
                clip: true

                // Page entrance (§8.2 tab switch): the new page fades in rising 24 px on the
                // emphasized-decelerate curve. Only the pages move; the player bar stays.
                property real pageEnter: 1
                // The software scene graph renders a Shape node after its page is gone when a
                // frame lands mid-swap (Qt bug, crash): no page entrance there.
                readonly property bool hardwareScene: GraphicsInfo.api !== GraphicsInfo.Software
                NumberAnimation {
                    id: pageEnterAnim
                    target: contentArea
                    property: "pageEnter"
                    from: 0
                    to: 1
                    duration: MusicStyle.motionEnter.duration
                    easing.type: MusicStyle.motionEnter.type
                    easing.bezierCurve: MusicStyle.motionEnter.bezierCurve
                }

                // One inner page alive at a time, recreated per route (§11.5). Sync on purpose:
                // fast swaps on an async Loader crash qs.
                Loader {
                    id: pageLoader
                    anchors.fill: parent
                    opacity: contentArea.pageEnter
                    transform: Translate { y: (1 - contentArea.pageEnter) * MusicStyle.pageEnterRise }
                    function load() {
                        const page = MusicNav.currentPage;
                        source = "";
                        if (page === "home") return;
                        const id = String(MusicNav.currentArgs?.id || "");
                        const isSourceId = id.startsWith("local:") || id.startsWith("jf-");
                        if (!MusicSources.online || isSourceId) {
                            if (page === "artist") {
                                source = Qt.resolvedUrl("../pages/SourceArtistView.qml");
                                return;
                            }
                            if (page === "playlist") {
                                setSource(Qt.resolvedUrl("../pages/SourceCollectionView.qml"), { album: false });
                                return;
                            }
                            if (page === "album") {
                                setSource(Qt.resolvedUrl("../pages/SourceCollectionView.qml"), { album: true });
                                return;
                            }
                        }
                        const file = root.pageFiles[page];
                        if (file) source = Qt.resolvedUrl("../pages/" + file + ".qml");
                        else sourceComponent = catalogPage;
                    }
                    Component.onCompleted: load()
                    Connections {
                        target: MusicNav
                        function onNavigated() {
                            pageLoader.load();
                            if (MusicStyle.animate && contentArea.hardwareScene) pageEnterAnim.restart();
                            // The header field mirrors the term of the search on screen.
                            const q = MusicNav.currentPage === "search" ? MusicNav.currentArgs.q || "" : "";
                            if (q) {
                                wideBar.searchField.text = q;
                                narrowBar.searchField.text = q;
                            }
                        }
                    }
                }
                Component {
                    id: catalogPage
                    MusicCatalog { pageLabel: root.pageSubtitle }
                }

                // Only the visible home is alive; the other style/source is never instantiated.
                Loader {
                    id: homeLoader
                    anchors.fill: parent
                    opacity: contentArea.pageEnter
                    transform: Translate { y: (1 - contentArea.pageEnter) * MusicStyle.pageEnterRise }
                    // Switching source (Online/Local/Server) swaps the home: same entrance.
                    onSourceComponentChanged: if (MusicStyle.animate && contentArea.hardwareScene) pageEnterAnim.restart()
                    active: MusicNav.currentPage === "home" && !MusicSources.serverEmpty
                    sourceComponent: MusicSources.local
                        ? homeLocal
                        : (MusicSources.isServer ? homeServer : (MusicStore.homeStyle === "dock" ? homeDock : homeRail))
                }

                // Empty server background ("Conecte um servidor" per Servidor — adicionar@1x.png).
                Item {
                    id: serverEmptyBg
                    anchors.fill: parent
                    anchors.bottomMargin: MusicPlayer.hasTrack && !root.dockStyle ? MusicStyle.playerBarHeight + MusicStyle.gap : 0
                    visible: MusicSources.serverEmpty && MusicNav.currentPage === "home"
                    z: 6

                    ColumnLayout {
                        anchors.centerIn: parent
                        width: Math.min(460, parent.width - MusicStyle.windowPadding * 4)
                        spacing: MusicStyle.gapLarge

                        Item {
                            Layout.alignment: Qt.AlignHCenter
                            width: 112
                            height: 112

                            MusicShapeIcon {
                                anchors.centerIn: parent
                                size: 96
                                shape: "Cookie12Sided"
                                backgroundColor: MusicStyle.colPrimaryContainer
                                iconColor: MusicStyle.colOnPrimaryContainer
                                symbol: "dns"
                                iconSize: 40
                            }

                            MusicShapeIcon {
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                size: 38
                                shape: "Cookie12Sided"
                                backgroundColor: MusicStyle.colTertiaryContainer
                                iconColor: MusicStyle.colOnTertiaryContainer
                                symbol: "add"
                                iconSize: 20
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: MusicStyle.gapSmall

                            MusicText {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: Translation.tr("SOURCE · SERVER")
                                font.family: MusicStyle.fontMain
                                font.pixelSize: MusicStyle.textCaptionSize
                                font.weight: MusicStyle.textCaptionWeight
                                font.letterSpacing: MusicStyle.textCaptionTracking
                                font.capitalization: Font.AllUppercase
                                color: MusicStyle.colPrimary
                            }

                            MusicText {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: Translation.tr("Connect a server")
                                font.family: MusicStyle.fontTitle
                                font.pixelSize: Math.max(36, MusicStyle.textAppTitleSize + 10)
                                font.weight: Font.Bold
                                lineHeightMode: Text.ProportionalHeight
                                lineHeight: 1.08
                                wrapMode: Text.Wrap
                                color: MusicStyle.colOnSurface
                            }

                            MusicText {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: Translation.tr("Songs from your server show up in the same Home, Library and player you already use. Nothing changes place.")
                                font.family: MusicStyle.fontMain
                                font.pixelSize: MusicStyle.textBodySize
                                lineHeightMode: Text.ProportionalHeight
                                lineHeight: 1.35
                                wrapMode: Text.Wrap
                                color: MusicStyle.colSubtext
                            }
                        }

                        RowLayout {
                            Layout.alignment: Qt.AlignHCenter
                            spacing: MusicStyle.gap

                            MusicButton {
                                kind: "filled"
                                symbol: "add"
                                label: Translation.tr("Add server")
                                size: MusicStyle.heroActionSize
                                onClicked: MusicSources.addServer("")
                            }

                            MusicDashedButton {
                                symbol: "hard_drive"
                                label: Translation.tr("Use Local")
                                onClicked: MusicSources.select("local")
                            }
                        }
                    }
                }
                Component {
                    id: homeRail
                    HomeRailPage {}
                }
                Component {
                    id: homeDock
                    HomeDockPage {}
                }
                Component {
                    id: homeLocal
                    SourceHomeLocal {}
                }
                Component {
                    id: homeServer
                    SourceHomeServer {}
                }

                // Barra do player flutuante sobre o conteúdo (§8.1, §8.6)
                Item {
                    id: playerSlot
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: root.playerIsCompact ? 0 : MusicStyle.windowPadding
                    anchors.rightMargin: root.playerIsCompact ? 0 : MusicStyle.windowPadding
                    anchors.bottom: parent.bottom
                    height: MusicStyle.playerBarHeight
                    visible: opacity > 0.01 && !root.dockStyle
                    opacity: MusicPlayer.hasTrack ? 1 : 0

                    transform: Translate {
                        y: MusicPlayer.hasTrack ? 0 : MusicStyle.playerHideOffset
                        Behavior on y {
                            enabled: MusicStyle.animate
                            NumberAnimation {
                                duration: MusicStyle.motion.duration
                                easing.type: MusicStyle.motion.type
                                easing.bezierCurve: MusicStyle.motion.bezierCurve
                            }
                        }
                    }

                    Behavior on opacity {
                        enabled: MusicStyle.animate
                        NumberAnimation {
                            duration: MusicStyle.motionFast.duration
                            easing.type: MusicStyle.motionFast.type
                            easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                        }
                    }

                    MusicPlayerBar {
                        onExpandRequested: MusicStore.nowPlayingOpen = true
                        onContextMenuRequested: stopMenu.popup()
                        anchors.fill: parent
                        visible: !root.playerIsCompact
                        showVolume: root.isWide
                    }

                    MusicPlayerBarCompact {
                        onExpandRequested: MusicStore.nowPlayingOpen = true
                        onContextMenuRequested: stopMenu.popup()
                        anchors.fill: parent
                        visible: root.playerIsCompact
                    }
                }
            }
        }
    }

    MusicDockHost {
        id: dock
        visible: root.dockStyle
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: MusicStyle.dockBottom
        width: root.width - MusicStyle.dockSideMargin
        height: implicitHeight
        onExpandRequested: MusicStore.nowPlayingOpen = true
        onContextMenuRequested: stopMenu.popup()
    }
    // Pages keep the dock's height free at their foot (taller docks: the cover widget).
    Binding {
        target: MusicStore
        property: "dockReserve"
        value: Math.max(MusicStyle.contentBottomDock, dock.implicitHeight + MusicStyle.dockBottom + MusicStyle.dockReserveGap)
    }

    // Covers rail and content, not the header (§9.18). Created on first open only,
    // then kept (so its slide-out and tab state survive); never built for users who don't open it.
    Loader {
        id: npLoader
        anchors.fill: parent
        anchors.topMargin: sheetHost.topInset
        z: 15
        active: MusicStore.nowPlayingOpen || item !== null
        sourceComponent: MusicNowPlaying {
            npPal: coverPalette
            headerInset: sheetHost.topInset
            // Grows out of whichever player is on screen (bar, compact bar or dock).
            originProvider: target => {
                const src = root.dockStyle ? dock.originItem : playerSlot;
                if (!src || !src.visible || src.width <= 0) return null;
                const pt = src.mapToItem(target, 0, 0);
                return Qt.rect(pt.x, pt.y, src.width, src.height);
            }
            onOpenChanged: if (open) forceActiveFocus()
            Component.onCompleted: if (open) forceActiveFocus()
        }
    }

    MusicToasts {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: (root.dockStyle ? MusicStore.dockReserve : MusicPlayer.hasTrack ? MusicStyle.contentBottomRail : MusicStyle.contentBottomNoPlayer)
        width: Math.min(MusicStyle.toastWidth, root.width - MusicStyle.dockSideMargin)
        z: 20
    }

    Connections {
        target: MusicNav
        function onRestoreSearchRequested(text) {
            const val = String(text || "");
            if (wideBar.searchField.text !== val) wideBar.searchField.text = val;
            if (narrowBar.searchField.text !== val) narrowBar.searchField.text = val;
            suggestionsPopup.dismissed = true;
        }
    }

    property var searchCaptureFn: () => String((root.isNarrow ? narrowBar : wideBar).searchField.text || "")
    Component.onCompleted: MusicNav.captureSearchFn = root.searchCaptureFn
    Component.onDestruction: if (MusicNav.captureSearchFn === root.searchCaptureFn) MusicNav.captureSearchFn = null

    MusicSuggestions {
        id: suggestionsPopup
        field: root.isNarrow ? narrowBar.searchField : wideBar.searchField
        frame: root.isNarrow ? narrowBar.searchFrame : wideBar.searchFrame
        onSubmitted: query => MusicNav.go("search", { q: query })
    }

    MusicMenu {
        id: contextMenu
        Connections {
            target: MusicStore
            function onMenuRequested(spec) { contextMenu.show(spec); }
        }
    }

    Menu {
        id: stopMenu
        MenuItem {
            text: Translation.tr("Stop")
            onTriggered: MusicPlayer.clear()
        }
    }
    MusicSheetHost {
        id: sheetHost
        topInset: (root.isNarrow ? narrowBar : wideBar).mapToItem(root, 0, 0).y + (root.isNarrow ? narrowBar : wideBar).height
        Connections {
            target: MusicStore
            function onSheetRequested(kind, args) {
                if (kind === "addToPlaylist" && MusicSources.online && !MusicStore.signedIn) return MusicStore.signIn();
                sheetHost.push(kind, args);
            }
        }
    }

    // SourceServerSheet (owned by settings agent): mounted via Loader on demand.
    property bool serverSheetOpen: false
    property string serverSheetId: ""
    Loader {
        id: serverSheetLoader
        anchors.fill: parent
        anchors.topMargin: sheetHost.topInset
        z: 28
        active: root.serverSheetOpen
        source: root.serverSheetOpen ? Qt.resolvedUrl("../sheets/SourceServerSheet.qml") : ""
        onLoaded: {
            if (item && "serverId" in item)
                item.serverId = root.serverSheetId;
            if (item && typeof item.forceActiveFocus === "function")
                item.forceActiveFocus();
        }
    }
    Connections {
        target: serverSheetLoader.item
        ignoreUnknownSignals: true
        function onClosed() {
            root.serverSheetOpen = false;
            root.serverSheetId = "";
        }
    }

    // The shell's portal picker (scripts/portal_pick.py → xdg-desktop-portal FileChooser,
    // the picker portals.conf names), not Qt's dialog, which lands on zenity here. Qt's
    // dialog is only the fallback when no portal answers (exit code 2).
    Process {
        id: folderPick
        stdout: StdioCollector { id: folderPickOut }
        onExited: code => {
            if (code === 2) {
                folderFallback.open();
                return;
            }
            if (code === 0)
                root.addMusicFolder(String(folderPickOut.text).split("\n")[0].trim());
        }
    }

    FolderDialog {
        id: folderFallback
        title: Translation.tr("Choose music folder")
        onAccepted: root.addMusicFolder(decodeURIComponent(String(selectedFolder).replace(/^file:\/\//, "")))
    }

    function pickMusicFolder(): void {
        if (folderPick.running)
            return;
        const command = ["python3", `${Directories.scriptPath}/portal_pick.py`, "--title", Translation.tr("Choose music folder"), "--directory"];
        const start = decodeURIComponent(String(Directories.music).replace(/^file:\/\//, ""));
        if (start)
            command.push("--folder", start);
        folderPick.command = command;
        folderPick.running = true;
    }

    function addMusicFolder(path: string): void {
        if (!path) return;
        MusicSources.mutate({ op: "sourceAddFolder", path: path }, res => {
            if (res.ok) {
                MusicStore.toast(Translation.tr("Folder added"), "create_new_folder", "info", "", null);
            } else {
                MusicStore.toast(Translation.tr("Could not add folder"), "error", "error", "", null);
            }
        });
    }

    Connections {
        target: MusicSources
        function onAddServerRequested(serverId) {
            root.serverSheetId = String(serverId || "");
            root.serverSheetOpen = true;
        }
        function onAddFolderRequested() {
            root.pickMusicFolder();
        }
    }

    MusicDialog {
        id: dialog
        Connections {
            target: MusicStore
            function onDialogRequested(spec) { dialog.show(spec); }
        }
    }
}
