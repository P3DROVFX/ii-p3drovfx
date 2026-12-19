pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

Rectangle {
    id: root
    color: MusicStyle.colBackground

    readonly property bool sheetOpen: sheetHost.open && sheetHost.pushes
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
        signin: "SignInPage", preferences: "PreferencesPage"
    })
    readonly property string pageSubtitle: {
        // Now playing has no header of its own: the window header says where it plays from.
        if (MusicStore.nowPlayingOpen) {
            const from = MusicPlayer.current?.source || "";
            return from ? Translation.tr("Now playing · %1").arg(from) : Translation.tr("Now playing");
        }
        switch (MusicNav.currentPage) {
        case "home":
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
        default: return Translation.tr("Home");
        }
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

    ColumnLayout {
        anchors.fill: parent
        anchors.topMargin: MusicStyle.gapTiny
        anchors.leftMargin: MusicStyle.windowPadding
        anchors.rightMargin: MusicStyle.windowPadding
        anchors.bottomMargin: MusicStyle.windowPadding
        spacing: 0

        MusicTopBar {
            id: wideBar
            visible: !root.isNarrow
            suggestions: suggestionsPopup
            Layout.fillWidth: true
            subtitle: root.pageSubtitle
            railCollapsed: root.railIsCompact
            showRailToggle: !root.dockStyle
            dockHeader: root.dockStyle && root.onHome
            onToggleRail: MusicStore.railCollapsed = !MusicStore.railCollapsed
            onCloseRequested: root.closeRequested()
            onSearchSubmitted: query => MusicNav.go("search", { q: query })
        }

        MusicTopBarNarrow {
            id: narrowBar
            visible: root.isNarrow
            suggestions: suggestionsPopup
            Layout.fillWidth: true
            subtitle: root.pageSubtitle
            railCollapsed: root.railIsCompact
            showRailToggle: !root.dockStyle
            onToggleRail: MusicStore.railCollapsed = !MusicStore.railCollapsed
            onCloseRequested: root.closeRequested()
            onSearchSubmitted: query => MusicNav.go("search", { q: query })
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: MusicStyle.paneGap

            MusicRail {
                id: railExpanded
                visible: !root.railIsCompact && !root.dockStyle
                Layout.fillHeight: true
                onCreatePlaylistRequested: MusicStore.openSheet("playlistEdit", {})
            }

            MusicRailCompact {
                id: railCompact
                visible: root.railIsCompact && !root.dockStyle
                Layout.fillHeight: true
                onCreatePlaylistRequested: MusicStore.openSheet("playlistEdit", {})
            }

            Item {
                id: contentArea
                objectName: "musicContentArea"
                Layout.fillWidth: true
                // A wide window makes room for the side sheet instead of covering the page.
                Layout.rightMargin: sheetHost.open && sheetHost.pushes ? MusicStyle.sheetWidth + MusicStyle.paneGap : 0
                Layout.fillHeight: true
                clip: true

                // One inner page alive at a time, recreated per route (§11.5). Sync on purpose:
                // fast swaps on an async Loader crash qs.
                Loader {
                    id: pageLoader
                    anchors.fill: parent
                    function load() {
                        const page = MusicNav.currentPage;
                        source = "";
                        if (page === "home") return;
                        const file = root.pageFiles[page];
                        if (file) source = Qt.resolvedUrl("../pages/" + file + ".qml");
                        else sourceComponent = catalogPage;
                    }
                    Component.onCompleted: load()
                    Connections {
                        target: MusicNav
                        function onNavigated() {
                            pageLoader.load();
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

                // Only the visible home is alive; the other style is never instantiated.
                Loader {
                    id: homeLoader
                    anchors.fill: parent
                    active: MusicNav.currentPage === "home"
                    sourceComponent: MusicStore.homeStyle === "dock" ? homeDock : homeRail
                }
                Component {
                    id: homeRail
                    HomeRailPage {}
                }
                Component {
                    id: homeDock
                    HomeDockPage {}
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

    MusicDock {
        id: dock
        visible: root.dockStyle
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: MusicStyle.dockBottom
        width: Math.min(MusicStyle.dockWidth, root.width - MusicStyle.dockSideMargin)
        onExpandRequested: MusicStore.nowPlayingOpen = true
        onContextMenuRequested: stopMenu.popup()
    }

    // Covers rail and content, not the header (§9.18). Created on first open only,
    // then kept (so its slide-out and tab state survive); never built for users who don't open it.
    Loader {
        anchors.fill: parent
        anchors.topMargin: sheetHost.topInset
        z: 15
        active: MusicStore.nowPlayingOpen || item !== null
        sourceComponent: MusicNowPlaying {
            onOpenChanged: if (open) forceActiveFocus()
            Component.onCompleted: if (open) forceActiveFocus()
        }
    }

    MusicToasts {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: (root.dockStyle ? MusicStyle.contentBottomDock : MusicPlayer.hasTrack ? MusicStyle.contentBottomRail : MusicStyle.contentBottomNoPlayer)
        width: Math.min(MusicStyle.toastWidth, root.width - MusicStyle.dockSideMargin)
        z: 20
    }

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
                if (kind === "addToPlaylist" && !MusicStore.signedIn) return MusicStore.signIn();
                sheetHost.push(kind, args);
            }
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
