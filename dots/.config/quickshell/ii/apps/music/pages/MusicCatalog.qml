pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.music
import qs.services
import qs.modules.common.widgets

ListView {
    id: root
    objectName: "musicCatalog"
    required property string pageLabel
    readonly property string page: MusicNav.currentPage
    readonly property bool home: page === "home"
    readonly property bool guestLibrary: page === "library" && !MusicStore.signedIn
    readonly property bool shelves: home || page === "explore" || page === "artist"
    readonly property string status: home ? MusicStore.homeStatus : MusicStore.pageStatus
    readonly property string heading: MusicStore.pageTitle || pageLabel
    readonly property var entries: home ? (MusicStore.homeData?.sections || []) : MusicStore.rows
    readonly property var filters: {
        if (home) {
            const chips = MusicStore.homeData?.filters || [];
            if (!chips.length) return [];
            return [{ id: "", label: Translation.tr("All") }].concat(chips.map(x => ({id: x.params, label: x.title})));
        }
        if (page !== "search" && (page !== "library" || guestLibrary)) return [];
        const tabs = [
            { id: "songs", label: Translation.tr("Songs") },
            { id: "playlists", label: Translation.tr("Playlists") },
            { id: "albums", label: Translation.tr("Albums") },
            { id: "artists", label: Translation.tr("Artists") }
        ];
        if (page === "search") tabs.push({ id: "videos", label: Translation.tr("Videos") });
        else tabs.push({ id: "trackArtists", label: Translation.tr("Artists in library") });
        return tabs;
    }

    function selectFilter(key) {
        scrollHandler.stop();
        positionViewAtBeginning();
        if (home) MusicStore.reload(key);
        else MusicStore.loadPage(key);
    }

    model: page === "queue" ? MusicPlayer.queue.count : entries
    clip: true
    boundsBehavior: MusicStyle.scrollBounce ? Flickable.DragOverBounds : Flickable.StopAtBounds
    spacing: shelves ? MusicStyle.gapLarge : MusicStyle.rowGap
    bottomMargin: MusicStore.homeStyle === "dock" ? MusicStore.dockReserve : MusicPlayer.hasTrack ? MusicStyle.contentBottomRail : MusicStyle.contentBottomNoPlayer
    reuseItems: true
    cacheBuffer: height / 2
    ScrollBar.vertical: MusicScrollBar {}
    TouchpadScrollHandler {
        id: scrollHandler
        flickable: root
        forceEnabled: true
        bounce: MusicStyle.scrollBounce
    }
    property real restoreY: 0
    function claimCapture() {
        MusicNav.captureViewFn = () => ({ scrollY: root.contentY - root.originY, filter: MusicStore.pageFilter });
    }
    Component.onCompleted: {
        claimCapture();
        const v = MusicNav.current?.view ?? {};
        restoreY = v.scrollY || 0;
        MusicStore.loadPage(v.filter || "");
        restoreScroll();
    }
    function restoreScroll() {
        if (status === "loading") return;
        Qt.callLater(() => {
            scrollHandler.stop();
            if (restoreY > 0) contentY = originY + restoreY;
            else positionViewAtBeginning();
            restoreY = 0;
        });
    }
    onStatusChanged: restoreScroll()

    header: Column {
        width: root.width
        spacing: MusicStyle.gap
        bottomPadding: MusicStyle.gap
        MusicText {
            width: parent.width
            visible: !root.home
            text: root.heading
            textFormat: Text.PlainText
            font.family: MusicStyle.fontTitle
            font.pixelSize: MusicStyle.textAppTitleSize
            font.weight: MusicStyle.textAppTitleWeight
            elide: Text.ElideRight
            color: MusicStyle.colOnSurface
        }
        MusicChipRow {
            width: parent.width
            items: root.filters
            visible: items.length > 0
            selectedId: root.home ? MusicStore.homeFilter : MusicStore.pageFilter || "songs"
            showClear: root.home
            onSelected: itemId => root.selectFilter(itemId)
            onCleared: root.selectFilter("")
        }
        MusicText {
            visible: text.length > 0
            textFormat: Text.PlainText
            text: {
                if (root.guestLibrary || root.page === "signin") return Translation.tr("Sign in to see your playlists, likes and history");
                switch (root.status) {
                case "idle":
                case "loading": return Translation.tr("Loading…");
                case "empty": return Translation.tr("No results");
                case "expired": return Translation.tr("Your session expired");
                case "partial": return Translation.tr("Some sections could not be loaded");
                case "error": return Translation.tr("Could not load music");
                }
                if (root.page === "account") return MusicStore.profile?.accountName || MusicStore.profile?.channelHandle || "";
                return "";
            }
            color: MusicStyle.colSubtext
        }
        MusicButton {
            visible: ["error","expired","empty","partial"].includes(root.status)
            kind: "tonal"
            label: Translation.tr("Try again")
            onClicked: root.selectFilter(root.home ? MusicStore.homeFilter : MusicStore.pageFilter)
        }
        MusicButton {
            visible: root.guestLibrary || root.page === "signin" || root.status === "expired"
            label: Translation.tr("Sign in")
            onClicked: MusicStore.signIn()
        }
        MusicChip {
            visible: root.page === "preferences"
            label: Translation.tr("Autoplay")
            isEnabled: MusicPlayer.autoplayAvailable
            selected: MusicPlayer.autoplayAvailable && MusicPlayer.autoplay
            onClicked: if (MusicPlayer.autoplayAvailable) MusicPlayer.setAutoplay(!MusicPlayer.autoplay)
        }
        Flow {
            width: parent.width
            visible: root.page === "queue"
            spacing: MusicStyle.gapSmall
            MusicButton {
                visible: MusicPlayer.hasTrack
                symbol: "stop"
                label: Translation.tr("Stop")
                onClicked: MusicPlayer.clear()
            }
            MusicChip {
                readonly property bool on: !!MusicPlayer.shuffled
                symbol: "shuffle"
                label: on ? Translation.tr("Shuffle on") : Translation.tr("Shuffle")
                selected: on
                isEnabled: MusicPlayer.queue.count > 1
                onClicked: MusicPlayer.toggleShuffle()
            }
            MusicChip {
                readonly property string mode: MusicPlayer.repeatMode || "off"
                symbol: mode === "one" ? "repeat_one" : "repeat"
                label: mode === "one" ? Translation.tr("Repeat one")
                    : mode === "all" ? Translation.tr("Repeat all")
                    : Translation.tr("Repeat")
                selected: mode !== "off"
                onClicked: MusicPlayer.cycleRepeat()
            }
            MusicButton {
                kind: "tonal"
                symbol: "playlist_add"
                label: Translation.tr("Save queue")
                tooltip: Translation.tr("Save queue as playlist")
                isEnabled: MusicPlayer.queue.count > 0
                onClicked: MusicStore.openSheet("saveQueue", {})
            }
        }
        MusicButton {
            visible: !root.shelves && root.page !== "queue" && !!root.entries[0]?.videoId
            symbol: "play_arrow"
            label: Translation.tr("Play")
            onClicked: MusicPlayer.playCollection(root.entries, 0, root.heading)
        }
    }
    delegate: root.shelves ? shelfComponent : rowComponent
    Component {
        id: shelfComponent
        MusicShelf {
            required property var modelData
            width: root.width
            section: modelData
        }
    }
    // Phase 4: the "queue pattern" row everywhere a page lists items (§7.5).
    Component {
        id: rowComponent
        MusicTrackRow {
            id: row
            required property var modelData
            required property int index
            readonly property bool queuePage: root.page === "queue"
            width: root.width
            item: queuePage ? MusicPlayer.queue.get(index) : modelData
            itemIndex: index
            count: root.count
            numbered: root.page === "album"
            showAlbum: root.page !== "album" && root.page !== "queue"
            current: queuePage ? index === MusicPlayer.currentIndex : !!item?.videoId && item.videoId === MusicPlayer.current?.videoId
            menuContext: queuePage ? "queue" : "track"
            onActivated: {
                if (queuePage) MusicPlayer.selectTrack(index);
                else MusicStore.activate(item, root.entries, index, root.heading, true);
            }
        }
    }
    footer: MusicButton {
        visible: !root.home && !!MusicStore.cursor
        label: MusicStore.moreError ? Translation.tr("Try again") : Translation.tr("Load more")
        busy: MusicStore.loadingMore
        kind: "tonal"
        onClicked: MusicStore.loadPage(MusicStore.pageFilter, true)
    }
}
