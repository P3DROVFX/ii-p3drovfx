pragma ComponentBehavior: Bound
import QtQuick
import qs.services
import qs.music

// 05 Lançamentos (§9.6): tabs in the hero's action slot, each its own query;
// "Em destaque" on the right; paged grid with MusicListFooter.
MusicPage {
    id: root
    property string tab: initialView.tab || args.tab || "albums"
    viewExtras: ({ tab: tab })
    readonly property bool episodes: tab === "episodes"
    readonly property var featured: query.items[0] || null
    pager: query
    MusicQuery {
        id: query
        params: ({ op: "releases", section: root.tab })
    }
    MusicGrid {
        id: grid
        width: root.width
        cell: root.tab === "videos" ? MusicStyle.videoCardWidth : MusicStyle.cardWidth
    }
    listRows: !query.ok ? [] : root.episodes ? query.items : grid.rows(query.items)
    rowsKey: root.tab
    spacing: root.episodes ? MusicStyle.rowGap : 0
    delegate: Loader {
        id: cell
        readonly property var modelData: root.rowData[index] ?? ({})
        required property int index
        width: root.width
        sourceComponent: root.episodes ? episodeRow : cardRow
        Component {
            id: episodeRow
            MusicEpisodeRow {
                item: cell.modelData
                itemIndex: cell.index
                count: query.items.length
            }
        }
        Component {
            id: cardRow
            MusicCardRow {
                items: cell.modelData.items ?? []
                offset: cell.modelData.offset ?? 0
                list: query.items
                cardWidth: grid.cellWidth
                coverHeight: root.tab === "videos" ? Math.round(grid.cellWidth * MusicStyle.videoRatio) : grid.cellWidth
                sourceName: Translation.tr("New releases")
            }
        }
    }

    header: Column {
        width: root.width
        MusicHero {
            width: parent.width
            spec: MusicStyle.heroSpec.releases
            caption: Translation.tr("Explore · New releases")
            title: Translation.tr("New releases")
            side: MusicFeatureCard {
                visible: !!root.featured
                item: root.featured
                caption: Translation.tr("Featured")
                coverShape: "Cookie12Sided"
                MusicButton {
                    kind: "filled"
                    symbol: "play_arrow"
                    label: Translation.tr("Listen")
                    onClicked: root.featured.videoId ? MusicPlayer.playCollection([root.featured], 0, "") : MusicStore.playContainer(root.featured, root.featured.title)
                }
                MusicIconButton {
                    visible: MusicStore.caps.saveAlbum && root.featured?.type === "album" && !!root.featured?.browseId
                    kind: MusicStore.saved[root.featured?.browseId] === "yes" ? "filled" : "tonal"
                    symbol: MusicStore.saved[root.featured?.browseId] === "yes" ? "library_add_check" : "library_add"
                    busy: MusicStore.saved[root.featured?.browseId] === "pending"
                    label: MusicStore.saved[root.featured?.browseId] === "yes" ? Translation.tr("Saved") : Translation.tr("Save to library")
                    onClicked: MusicStore.toggleSaved(root.featured.browseId)
                }
            }
            MusicChipRow {
                items: [
                    { id: "albums", label: Translation.tr("Albums and singles") },
                    { id: "videos", label: Translation.tr("Videos") },
                    { id: "episodes", label: Translation.tr("Episodes") }
                ]
                selectedId: root.tab
                onSelected: id => {
                    root.tab = id;
                    root.scrollToTop();
                }
            }
        }
        MusicQueryState {
            width: parent.width
            query: query
            skeleton: root.episodes ? "rows" : "cards"
            emptyTitle: Translation.tr("No releases right now")
        }
    }
    footer: MusicListFooter {
        width: root.width
        query: query
        errorText: Translation.tr("Could not load more releases")
    }
}
