pragma ComponentBehavior: Bound
import QtQuick
import qs.services
import qs.music

// 02 Busca (§9.3): hero with the term, exclusive filter chips that keep the term and each
// tab's position (query cache per q + type), best result only when the service sends it,
// list for songs/videos, grid for albums/artists/playlists, end note (no infinite scroll).
MusicPage {
    id: root
    readonly property var validFilters: MusicSources.online ? ["songs", "videos", "albums", "artists", "playlists"] : ["songs", "albums", "artists", "playlists"]
    readonly property string term: args.q || ""
    readonly property string initialArgFilter: validFilters.includes(args.filter) ? args.filter : ""
    property string filter: initialView.filter || initialArgFilter || "songs"
    property var tabScroll: initialView.tabScroll || ({})
    viewExtras: ({ filter: filter, tabScroll: tabScroll })
    readonly property bool rows: filter === "songs" || filter === "videos"
    readonly property var sourceSearch: {
        if (MusicSources.online) return { items: [], best: null };
        void MusicCatalogIndex.catalogVersion;
        if (filter === "playlists")
            void MusicCatalogIndex.playlistsVersion;
        return MusicCatalogIndex.searchCatalog(term, filter, 0);
    }
    readonly property var best: MusicSources.online ? (Array.isArray(query.data) ? null : query.data?.best || null) : sourceSearch.best
    readonly property var results: MusicSources.online ? query.items : sourceSearch.items
    readonly property bool isServerOffline: MusicSources.currentOffline

    function isTrackPlayable(item) {
        if (!item || item.available === false) return false;
        if (!root.isServerOffline) return true;
        return !!item.localCopy || MusicSources.sourceKindOf(item.videoId) === "local";
    }

    Component.onCompleted: MusicStore.addRecent(term)

    function selectFilter(id) {
        if (id === filter) return;
        const scroll = Object.assign({}, tabScroll);
        scroll[filter] = contentY - originY;
        tabScroll = scroll;
        pendingY = scroll[id] || 0;
        filter = id;
        if (!pendingY) scrollToTop();
    }

    MusicQuery {
        id: query
        params: MusicSources.online && root.term ? { op: "search", query: root.term, filter: root.filter } : null
        extract: d => Array.isArray(d) ? d : d?.items || d?.results || []
    }
    MusicGrid {
        id: grid
        width: root.width
    }
    model: (MusicSources.online && !query.ok) ? [] : root.rows ? root.results : grid.rows(root.results)
    spacing: root.rows ? MusicStyle.listRowGap : 0
    delegate: Loader {
        id: cell
        required property var modelData
        required property int index
        width: root.width
        sourceComponent: root.rows ? trackRow : cardRow
        Component {
            id: trackRow
            MusicTrackRow {
                item: cell.modelData
                itemIndex: cell.index
                count: root.results.length
                showAlbum: root.filter === "songs"
                badge: cell.modelData?.localCopy ? Translation.tr("Local") : ""
                current: !!cell.modelData.videoId && cell.modelData.videoId === MusicPlayer.current?.videoId
                onActivated: {
                    if (!root.isTrackPlayable(cell.modelData)) {
                        MusicStore.toast(Translation.tr("Unavailable while offline"), "cloud_off", "info", "", null);
                        return;
                    }
                    MusicStore.activate(cell.modelData, root.results, cell.index, Translation.tr("Search · “%1”").arg(root.term));
                }
            }
        }
        Component {
            id: cardRow
            MusicCardRow {
                items: cell.modelData.items
                offset: cell.modelData.offset
                list: root.results
                cardWidth: grid.cellWidth
            }
        }
    }

    header: Column {
        width: root.width
        SourceStateBanner {
            width: parent.width
        }
        MusicHero {
            width: parent.width
            spec: MusicStyle.heroSpec.search
            caption: Translation.tr("Search · Enter to search")
            title: "“" + root.term + "”"
            meta: Translation.tr("Showing %1. Change the filter to see other kinds; the term stays the same.").arg(root.filterLabel(root.filter).toLowerCase())
            side: root.best ? bestCard : null
        }
        Component {
            id: bestCard
            MusicFeatureCard {
                item: root.best
                caption: Translation.tr("Best result")
                color: MusicStyle.colPrimaryContainer
                foreground: MusicStyle.colOnPrimaryContainer
                coverShape: "Cookie12Sided"
                MusicButton {
                    kind: "onpc"
                    symbol: "play_arrow"
                    isEnabled: !root.isServerOffline || !root.best?.videoId || root.isTrackPlayable(root.best)
                    label: Translation.tr("Play")
                    onClicked: {
                        if (root.best?.videoId && !root.isTrackPlayable(root.best)) {
                            MusicStore.toast(Translation.tr("Unavailable while offline"), "cloud_off", "info", "", null);
                            return;
                        }
                        MusicStore.activate(root.best, root.best.videoId ? [root.best] : null, 0, "");
                    }
                }
                MusicButton {
                    visible: !!root.best?.videoId
                    kind: "onpc-soft"
                    symbol: "radio"
                    isEnabled: !root.isServerOffline
                    label: Translation.tr("Start radio")
                    onClicked: {
                        if (root.isServerOffline) return;
                        MusicStore.startRadio(root.best);
                    }
                }
            }
        }
        MusicChipRow {
            width: parent.width
            items: root.validFilters.map(id => ({ id: id, label: root.filterLabel(id) }))
            selectedId: root.filter
            onSelected: id => root.selectFilter(id)
        }
        Item { width: 1; height: MusicStyle.gap }
        MusicQueryState {
            width: parent.width
            visible: MusicSources.online
            query: query
            skeleton: root.rows ? "rows" : "cards"
            emptySymbol: "search_off"
            emptyTitle: Translation.tr("No results for “%1”").arg(root.term)
            emptyText: Translation.tr("Check the spelling or try another filter. The term stays in the field for you to adjust.")
            emptyAction: root.filter === "songs" ? Translation.tr("Search in Videos") : ""
            onEmptyActivated: root.selectFilter("videos")
        }
        MusicEmptyState {
            width: parent.width
            visible: !MusicSources.online && !MusicSources.loading && root.results.length === 0
            kind: "empty"
            symbol: "search_off"
            title: Translation.tr("No results for “%1”").arg(root.term)
            text: Translation.tr("Check the spelling or try another filter.")
        }
    }
    footer: MusicEndNote {
        width: root.width
        visible: query.status === "ready"
        symbol: "search"
        text: Translation.tr("End of the results for this search")
    }

    function filterLabel(id) {
        switch (id) {
        case "videos": return Translation.tr("Videos");
        case "albums": return Translation.tr("Albums");
        case "artists": return Translation.tr("Artists");
        case "playlists": return Translation.tr("Playlists");
        default: return Translation.tr("Songs");
        }
    }
}
