pragma ComponentBehavior: Bound
import QtQuick
import qs.services
import qs.music

// 02 Busca (§9.3): hero with the term, exclusive filter chips that keep the term and each
// tab's position (query cache per q + type), best result only when the service sends it.
// "All" groups a few of each kind; list for songs/videos/episodes, grid for the others, end note (no infinite scroll).
MusicPage {
    id: root
    readonly property var validFilters: MusicSources.online ? ["all", "songs", "videos", "albums", "artists", "playlists", "podcasts", "episodes"] : ["all", "songs", "albums", "artists", "playlists"]
    readonly property string term: args.q || ""
    readonly property string initialArgFilter: validFilters.includes(args.filter) ? args.filter : ""
    property string filter: initialView.filter || initialArgFilter || "all"
    property var tabScroll: initialView.tabScroll || ({})
    viewExtras: ({ filter: filter, tabScroll: tabScroll })
    readonly property bool all: filter === "all"
    readonly property bool rows: ["songs", "videos", "episodes"].includes(filter)
    readonly property var sourceSearch: {
        if (MusicSources.online) return { items: [], best: null };
        void MusicCatalogIndex.catalogVersion;
        if (filter === "playlists")
            void MusicCatalogIndex.playlistsVersion;
        if (all) {
            void MusicCatalogIndex.playlistsVersion;
            const parts = ["songs", "artists", "albums", "playlists"].map(id => MusicCatalogIndex.searchCatalog(term, id, MusicStyle.searchGroupMax * 2));
            return { items: [].concat(...parts.map(p => p.items || [])), best: parts.map(p => p.best).find(b => b) || null };
        }
        return MusicCatalogIndex.searchCatalog(term, filter, 0);
    }
    readonly property var best: MusicSources.online ? (Array.isArray(query.data) ? null : query.data?.best || null) : sourceSearch.best
    readonly property var results: MusicSources.online ? query.items : sourceSearch.items
    // "All": one short group per kind, in a fixed order, each with a way to see the rest.
    readonly property var groups: {
        if (!all) return [];
        const kinds = [["songs", "song"], ["artists", "artist"], ["albums", "album"], ["playlists", "playlist"],
            ["videos", "video"], ["podcasts", "podcast"], ["episodes", "episode"]];
        const out = [];
        for (const [id, type] of kinds) {
            const found = results.filter(i => (i.type || (i.videoId ? "song" : "")) === type);
            if (!found.length) continue;
            const track = ["songs", "videos", "episodes"].includes(id);
            out.push({ kind: "head", id: id, first: out.length === 0 });
            if (track) found.slice(0, MusicStyle.searchGroupMax).forEach((item, i, list) => out.push({ kind: "track", id: id, item: item, index: i, list: list }));
            else out.push({ kind: "cards", items: found.slice(0, grid.columns), offset: 0, list: found });
        }
        return out;
    }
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
    listRows: (MusicSources.online && !query.ok) ? [] : root.all ? root.groups : root.rows ? root.results : grid.rows(root.results)
    rowsKey: root.filter + "|" + root.term
    spacing: root.rows || root.all ? MusicStyle.listRowGap : 0
    delegate: Loader {
        id: cell
        readonly property var modelData: root.rowData[index] ?? ({})
        required property int index
        width: root.width
        sourceComponent: modelData?.kind === "head" ? headRow : root.rows || modelData?.kind === "track" ? trackRow : cardRow
        Component {
            id: headRow
            Item {
                implicitHeight: head.implicitHeight + MusicStyle.gap + (cell.modelData.first ? 0 : MusicStyle.gapLarge)
                MusicSectionHead {
                    id: head
                    width: parent.width
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: MusicStyle.gap
                    title: root.filterLabel(cell.modelData.id)
                    MusicButton {
                        kind: "text"
                        size: MusicStyle.buttonHeightSmall
                        label: Translation.tr("See all")
                        tooltip: root.filterLabel(cell.modelData.id)
                        onClicked: root.selectFilter(cell.modelData.id)
                    }
                }
            }
        }
        Component {
            id: trackRow
            MusicTrackRow {
                id: found
                readonly property var entry: cell.modelData?.kind === "track" ? cell.modelData : null
                readonly property var list: entry ? entry.list : root.results
                item: entry ? entry.item : cell.modelData
                itemIndex: entry ? entry.index : cell.index
                count: list.length
                showAlbum: root.filter === "songs" || entry?.id === "songs"
                badge: item?.localCopy ? Translation.tr("Local") : ""
                current: !!item?.videoId && item.videoId === MusicPlayer.current?.videoId
                onActivated: {
                    if (!root.isTrackPlayable(found.item)) {
                        MusicStore.toast(Translation.tr("Unavailable while offline"), "cloud_off", "info", "", null);
                        return;
                    }
                    MusicStore.activate(found.item, found.list, found.itemIndex, Translation.tr("Search · “%1”").arg(root.term));
                }
            }
        }
        Component {
            id: cardRow
            MusicCardRow {
                items: cell.modelData.items ?? []
                offset: cell.modelData.offset ?? 0
                list: cell.modelData.list || root.results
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
            meta: root.all ? Translation.tr("The best of each kind. Pick a filter to see more of one.")
                : Translation.tr("Showing %1. Change the filter to see other kinds; the term stays the same.").arg(root.filterLabel(root.filter).toLowerCase())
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
            skeleton: root.rows || root.all ? "rows" : "cards"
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
        case "all": return Translation.tr("All");
        case "podcasts": return Translation.tr("Podcasts");
        case "episodes": return Translation.tr("Episodes");
        case "videos": return Translation.tr("Videos");
        case "albums": return Translation.tr("Albums");
        case "artists": return Translation.tr("Artists");
        case "playlists": return Translation.tr("Playlists");
        default: return Translation.tr("Songs");
        }
    }
}
