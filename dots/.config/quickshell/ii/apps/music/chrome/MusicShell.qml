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
    // MusicWindow paints the background, once.
    color: "transparent"
    // Cover, marquee, curtain and relief Now Playing: the current cover's palette themes the whole app (every
    // MusicStyle colour) and the player itself. Sampled once, here.
    NowPlayingPalette {
        id: coverPalette
        // Between two songs, the one that takes the page over.
        coverUrl: MusicStore.npArtColors ? (MusicStyle.leadCover || MusicPlayer.current?.coverUrl || "") : ""
        blend: true
        unseen: MusicStore.npStyle === "relief" && MusicStore.nowPlayingOpen && (npLoader.item?.progress ?? 0) >= 1
    }
    Binding {
        target: MusicStyle
        property: "dynamic"
        value: MusicStore.npArtColors
            && (!MusicStore.artColorsNowPlayingOnly || MusicStore.nowPlayingOpen)
            && coverPalette.sampled && coverPalette.coverUrl
            ? coverPalette.m3 : null
    }

    // The cover Now Playing's palette, for the header while it is open over it.
    readonly property var npScheme: npLoader.item && MusicStore.nowPlayingOpen ? npLoader.item.panelScheme : null

    // Page, rail, dock and selection bar fade out under a Now Playing without a fill of its own.
    // Opacity only: hiding them would lose the player's origin rect for the closing morph.
    readonly property real pageOpacity: 1 - (npLoader.item?.pageHidden ?? 0)

    readonly property bool serverSheetPushes: root.serverSheetOpen && root.width >= MusicStyle.sheetPushWidth
    readonly property bool sheetOpen: (sheetHost.open && sheetHost.pushes) || root.serverSheetPushes
    signal closeRequested()

    readonly property bool isWide: root.width >= MusicStyle.wideBreakpoint
    readonly property bool isNarrow: root.width < MusicStyle.narrowBreakpoint
    readonly property bool isMedium: !root.isWide && !root.isNarrow
    readonly property bool dockStyle: MusicStore.homeStyle === "dock"
    readonly property bool immersiveStyle: MusicStore.homeStyle === "immersive"
    readonly property var activeTopBar: root.immersiveStyle ? immersiveBar : (root.isNarrow ? narrowBar : wideBar)
    readonly property bool onHome: MusicNav.currentPage === "home"
    // The classic home runs from edge to edge of the window, under the floating header and player.
    readonly property bool homeBleeds: root.onHome && MusicSources.online && MusicStore.homeStyle === "rail"
    readonly property bool headerFloats: root.homeBleeds && !MusicStore.nowPlayingOpen
    readonly property bool railIsCompact: !root.isWide || MusicStore.railCollapsed || root.sheetOpen
    readonly property bool playerIsCompact: root.isNarrow || root.sheetOpen
    readonly property bool isTextInputFocused: {
        const focused = Window.activeFocusItem;
        return focused instanceof TextInput || focused instanceof TextEdit;
    }

    readonly property var pageFiles: ({
        explore: "ExplorePage", charts: "ChartsPage", releases: "NewReleasesPage",
        moods: "MoodsPage", mood: "MoodCategoryPage", search: "SearchPage",
        library: "LibraryPage", liked: "LikedPage", downloads: "DownloadsPage",
        history: "HistoryPage",
        uploads: "UploadsPage", playlist: "PlaylistPage", album: "AlbumPage",
        artist: "ArtistPage", radio: "RadioPage", podcast: "PodcastPage",
        episode: "EpisodePage", recap: "RecapPage", account: "AccountPage",
        signin: "SignInPage", preferences: "PreferencesPage", sources: "SourceSettingsPage",
        stats: "StatsPage", listenagain: "ListenAgainPage"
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
            if (root.dockStyle || root.immersiveStyle) {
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
        case "stats": return Translation.tr("Your listening");
        case "library": return Translation.tr("Library");
        case "liked": return Translation.tr("Liked songs");
        case "downloads": return Translation.tr("Downloads");
        case "history": return Translation.tr("History");
        case "listenagain": return Translation.tr("Listen again");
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
        // The search field is under a full-page player.
        if (MusicStore.npFullPage) MusicStore.nowPlayingOpen = false;
        root.activeTopBar.focusSearch();
    }

    // Rastreia botões laterais do mouse e cliques sem roubar cursorShape dos filhos (§11.1)
    TapHandler {
        enabled: !MusicMix.editorOpen && !MusicMix.playback.djDeckOpen && !MusicMix.reorderPreviewOpen
        acceptedButtons: Qt.BackButton
        onTapped: MusicNav.back()
    }
    TapHandler {
        enabled: !MusicMix.editorOpen && !MusicMix.playback.djDeckOpen && !MusicMix.reorderPreviewOpen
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

    // A full-window mix screen owns the keyboard: no key may act on what is under it.
    readonly property bool pageKeys: !MusicMix.editorOpen && !MusicMix.reorderPreviewOpen

    Keys.onPressed: event => {
        if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab
            || event.key === Qt.Key_Left || event.key === Qt.Key_Right
            || event.key === Qt.Key_Up || event.key === Qt.Key_Down) {
            MusicStore.keyboardNav = true;
        }
    }

    Shortcut {
        sequence: "Ctrl+F"
        enabled: root.pageKeys
        onActivated: root.focusSearch()
    }
    Shortcut {
        sequences: ["F5", "Ctrl+R"]
        autoRepeat: false
        enabled: root.pageKeys && !MusicStore.nowPlayingOpen
        onActivated: MusicStore.refreshPage()
    }
    Shortcut {
        sequence: "Alt+Left"
        enabled: root.pageKeys
        onActivated: MusicNav.back()
    }
    Shortcut {
        sequence: "Alt+Right"
        enabled: root.pageKeys
        onActivated: MusicNav.forward()
    }
    Shortcut {
        sequence: "Space"
        enabled: !root.isTextInputFocused && !MusicMix.editorOpen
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
        enabled: root.pageKeys
        onActivated: MusicStore.nowPlayingOpen = !MusicStore.nowPlayingOpen && MusicPlayer.hasTrack
    }
    Shortcut {
        sequence: "M"
        enabled: !root.isTextInputFocused
        onActivated: MusicPlayer.toggleMute()
    }

    Shortcut {
        sequence: "Ctrl+A"
        enabled: root.pageKeys && !root.isTextInputFocused && !MusicStore.nowPlayingOpen
        onActivated: {
            const list = pageLoader.item?.model;
            if (list && list.length && list[0]?.videoId) MusicSelection.add(list);
        }
    }
    Shortcut {
        sequence: "Escape"
        enabled: MusicSelection.active && !root.isTextInputFocused && !MusicStore.ambientOpen && !MusicMix.editorOpen
        onActivated: MusicSelection.clear()
    }
    Shortcut {
        sequences: ["F11", "F"]
        enabled: root.pageKeys && !root.isTextInputFocused
        onActivated: MusicStore.ambientOpen = !MusicStore.ambientOpen
    }
    Shortcut {
        sequence: "Escape"
        enabled: MusicStore.ambientOpen && !MusicMix.editorOpen
        onActivated: MusicStore.ambientOpen = false
    }
    Shortcut {
        sequence: "Ctrl+B"
        onActivated: MusicStore.background = true
    }
    Shortcut {
        sequence: "Ctrl+M"
        onActivated: MusicStore.miniOpen = true
    }
    Shortcut {
        sequence: "L"
        enabled: root.pageKeys && !root.isTextInputFocused && MusicPlayer.hasTrack
        onActivated: MusicStore.toggleLike(MusicPlayer.current)
    }
    Shortcut {
        sequence: "S"
        enabled: root.pageKeys && !root.isTextInputFocused && MusicPlayer.hasTrack
        onActivated: MusicPlayer.toggleShuffle()
    }
    Shortcut {
        sequence: "R"
        enabled: root.pageKeys && !root.isTextInputFocused && MusicPlayer.hasTrack
        onActivated: MusicPlayer.cycleRepeat()
    }
    Shortcut {
        sequence: "Q"
        enabled: root.pageKeys && !root.isTextInputFocused && MusicPlayer.hasTrack
        onActivated: {
            if (MusicStore.npFullPage && MusicStore.nowPlayingOpen && MusicStore.nowPlayingTab === "queue")
                MusicStore.nowPlayingTab = "";
            else if (MusicStore.npFullPage)
                MusicStore.openQueuePanel();
            else {
                MusicStore.nowPlayingTab = "queue";
                MusicStore.nowPlayingOpen = true;
            }
        }
    }

    // Cover Now Playing: its backdrop continues behind the header (the player covers only
    // what is below it). Same page geometry as the player's piece, so they meet seamlessly.
    NowPlayingBackdrop {
        readonly property var np: npLoader.item
        visible: !!np && np.coverStyle && np.open && np.progress >= 1 && opacity > 0
        opacity: np ? np.headerBackdropProgress : 0
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: sheetHost.topInset
        turn: np && np.coverStyle ? np.turn : null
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
            z: 1
            floating: root.headerFloats
            scheme: root.npScheme
            visible: !root.isNarrow && !root.immersiveStyle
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
            z: 1
            floating: root.headerFloats
            scheme: root.npScheme
            visible: root.isNarrow && !root.immersiveStyle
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

        MusicTopBarImmersive {
            id: immersiveBar
            scheme: root.npScheme
            visible: root.immersiveStyle
            suggestions: suggestionsPopup
            Layout.fillWidth: true
            subtitle: root.pageSubtitle
            subtitleClickable: root.canOpenSource
            onSubtitleClicked: root.openSource()
            onCloseRequested: root.closeRequested()
            onSearchSubmitted: query => MusicNav.go("search", { q: query })
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: MusicStyle.paneGap
            opacity: root.pageOpacity

            // Collapse/expand: the slot animates its width and clips; each rail keeps its own
            // width (no reflow inside) and the two cross-fade, so the rail folds instead of
            // jumping between layouts.
            Item {
                id: railSlot
                z: 1   // over the home's edge blur, which spreads behind it
                visible: !root.dockStyle && !root.immersiveStyle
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
                clip: !root.homeBleeds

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
                                immersiveBar.searchField.text = q;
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
                    anchors.topMargin: root.homeBleeds ? -sheetHost.topInset : 0
                    anchors.bottomMargin: root.homeBleeds ? -MusicStyle.windowPadding : 0
                    opacity: contentArea.pageEnter
                    transform: Translate { y: (1 - contentArea.pageEnter) * MusicStyle.pageEnterRise }
                    // Switching source (Online/Local/Server) swaps the home: same entrance.
                    onSourceComponentChanged: if (MusicStyle.animate && contentArea.hardwareScene) pageEnterAnim.restart()
                    active: MusicNav.currentPage === "home" && !MusicSources.serverEmpty
                    sourceComponent: MusicSources.local
                        ? homeLocal
                        : (MusicSources.isServer ? homeServer
                            : (MusicStore.homeStyle === "dock" ? homeDock
                                : (MusicStore.homeStyle === "immersive" ? homeImmersive : homeRail)))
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
                    Item {
                        id: railHome
                        // Player and its margin: the band the foot's blur covers.
                        property real playerBand: MusicPlayer.hasTrack ? MusicStyle.playerBarHeight + MusicStyle.windowPadding : 0
                        Behavior on playerBand {
                            enabled: MusicStyle.animate
                            NumberAnimation {
                                duration: MusicStyle.motion.duration
                                easing.type: MusicStyle.motion.type
                                easing.bezierCurve: MusicStyle.motion.bezierCurve
                            }
                        }
                        HomeRailPage {
                            id: railPage
                            anchors.fill: parent
                            topInset: sheetHost.topInset
                            bottomInset: railHome.playerBand
                            overlay: railHome
                        }
                        Loader {
                            anchors.fill: parent
                            active: contentArea.hardwareScene
                            sourceComponent: MusicEdgeBlur {
                                viewport: railPage
                                topCovered: sheetHost.topInset
                                bottomCovered: railHome.playerBand
                                leftGutter: MusicStyle.windowPadding + contentArea.x
                                rightGutter: root.width - leftGutter - contentArea.width
                                topShown: 1 - (npLoader.item?.progress ?? 0)
                            }
                        }
                        // Cards passing under the header are not hovered or clicked through it.
                        MouseArea {
                            width: parent.width
                            height: sheetHost.topInset
                            hoverEnabled: true
                        }
                    }
                }
                Component {
                    id: homeDock
                    HomeDockPage {}
                }
                Component {
                    id: homeImmersive
                    HomeImmersivePage {}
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
                    MusicDropZone {
                        label: Translation.tr("Add to queue")
                        symbol: "add_to_queue"
                        radiusValue: MusicStyle.pill(height)
                        onDropped: items => MusicPlayer.enqueueMany(items, false)
                    }
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: root.immersiveStyle
                        ? Math.max(MusicStyle.windowPadding, Math.round((parent.width - MusicStyle.immersivePlayerMaxWidth) / 2))
                        : (root.playerIsCompact ? 0 : MusicStyle.windowPadding)
                    anchors.rightMargin: anchors.leftMargin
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
        opacity: root.pageOpacity
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: MusicStyle.dockBottom
        width: root.width - MusicStyle.dockSideMargin
        height: implicitHeight
        onExpandRequested: MusicStore.nowPlayingOpen = true
        onContextMenuRequested: stopMenu.popup()
    }
    Item {
        anchors.fill: dock
        z: 1
        visible: root.dockStyle && !MusicStore.nowPlayingOpen
        MusicDropZone {
            label: Translation.tr("Add to queue")
            symbol: "add_to_queue"
            radiusValue: MusicStyle.radiusHuge
            onDropped: items => MusicPlayer.enqueueMany(items, false)
        }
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
        // Marquee, curtain and relief bring their own head and cover the app's too.
        anchors.topMargin: MusicStore.npFullPage ? 0 : sheetHost.topInset
        z: 15
        active: MusicStore.nowPlayingOpen || item !== null
        sourceComponent: MusicNowPlaying {
            npPal: coverPalette
            headerInset: MusicStore.npFullPage ? 0 : sheetHost.topInset
            // Grows out of whichever player is on screen (bar, compact bar or dock).
            originProvider: target => {
                const src = root.dockStyle ? dock.originItem : playerSlot;
                if (!src || !src.visible || src.opacity <= 0.01 || src.width <= 0 || src.height <= 0) return null;
                if (!target || target.width <= 0 || target.height <= 0) return null;
                const pt = src.mapToItem(target, 0, 0);
                return Qt.rect(pt.x, pt.y, src.width, src.height);
            }
            originRadiusProvider: () => {
                const src = root.dockStyle ? dock.originItem : playerSlot;
                if (!src || !src.visible || src.height <= 0) return MusicStyle.playerBarHeight / 2;
                if (typeof src.radius === "number" && src.radius > 0) return src.radius;
                if (typeof src.topLeftRadius === "number" && src.topLeftRadius > 0) return src.topLeftRadius;
                return Math.min(src.height / 2, MusicStyle.dockMiniRadius);
            }
            onOpenChanged: {
                if (open) forceActiveFocus();
                else if (activeFocus) root.forceActiveFocus();
            }
            Component.onCompleted: if (open) forceActiveFocus()
        }
    }

    MusicSelectionBar {
        opacity: Math.min(1, progress) * root.pageOpacity
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root.dockStyle ? MusicStore.dockReserve : MusicPlayer.hasTrack ? MusicStyle.contentBottomRail : MusicStyle.contentBottomNoPlayer
        z: 14
    }
    MusicDragGhost { z: 60 }
    Loader {
        anchors.fill: parent
        z: 70
        active: MusicStore.ambientOpen
        sourceComponent: MusicAmbient { onCloseRequested: MusicStore.ambientOpen = false }
    }

    MusicToasts {
        // Over the project sheet the notice stays readable, in the free part of the window.
        readonly property bool besideSheet: sheetHost.isMixProject && root.width >= 1000
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.horizontalCenterOffset: besideSheet ? -216 : 0
        anchors.bottom: parent.bottom
        anchors.bottomMargin: (root.dockStyle ? MusicStore.dockReserve : MusicPlayer.hasTrack ? MusicStyle.contentBottomRail : MusicStyle.contentBottomNoPlayer)
            + (MusicSelection.active ? MusicStyle.iconButtonMedium + MusicStyle.gapSmall * 3 : 0)
        width: Math.min(MusicStyle.toastWidth, root.width - MusicStyle.dockSideMargin)
        z: sheetHost.isMixProject ? 23 : 20
    }

    Connections {
        target: MusicNav
        function onRestoreSearchRequested(text) {
            const val = String(text || "");
            if (wideBar.searchField.text !== val) wideBar.searchField.text = val;
            if (narrowBar.searchField.text !== val) narrowBar.searchField.text = val;
            if (immersiveBar.searchField.text !== val) immersiveBar.searchField.text = val;
            suggestionsPopup.dismissed = true;
        }
    }

    property var searchCaptureFn: () => String(root.activeTopBar.searchField.text || "")
    Component.onCompleted: MusicNav.captureSearchFn = root.searchCaptureFn
    Component.onDestruction: if (MusicNav.captureSearchFn === root.searchCaptureFn) MusicNav.captureSearchFn = null

    MusicSuggestions {
        id: suggestionsPopup
        field: root.activeTopBar.searchField
        frame: root.activeTopBar.searchFrame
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
        topInset: root.activeTopBar.mapToItem(root, 0, 0).y + root.activeTopBar.height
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

    Loader {
        id: mixEditorLoader
        anchors.fill: parent
        z: 45
        active: MusicMix.editorOpen
        sourceComponent: MusicMixEditor {}
    }

    property bool deskMounted: false
    Connections {
        target: MusicMix.playback
        function onDjDeckOpenChanged() {
            if (MusicMix.playback.djDeckOpen) root.deskMounted = true;
        }
    }
    Loader {
        id: djDeckLoader
        anchors.fill: parent
        z: 44
        active: MusicMix.playback.djDeckOpen || root.deskMounted
        sourceComponent: MixDesk {
            open: MusicMix.playback.djDeckOpen
            onClosed: root.deskMounted = false
        }
    }

    Loader {
        id: reorderPreviewLoader
        anchors.fill: parent
        z: 46
        active: MusicMix.reorderPreviewOpen
        sourceComponent: MixOrganizePage {}
    }

    MusicDialog {
        id: dialog
        Connections {
            target: MusicStore
            function onDialogRequested(spec) { dialog.show(spec); }
        }
    }

    MusicDownloadDialog {
        id: downloadDialog
        Connections {
            target: MusicDownloads
            function onSetupRequested(item, prefs, initialTracks, resolvingTracks) {
                downloadDialog.show(item, prefs, initialTracks, resolvingTracks);
            }
            function onSetupTracksReady(tracks, failed) {
                downloadDialog.setTracks(tracks, failed);
            }
        }
    }
}
