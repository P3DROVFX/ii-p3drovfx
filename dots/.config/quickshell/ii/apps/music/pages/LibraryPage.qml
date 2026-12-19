pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// 07 Biblioteca (§9.8): hero with the Liked/History shortcuts, tabs (Playlists first,
// kept in the nav view), list for Songs/Uploads, grids for the rest. The Artists tab has
// two independent service lists behind a segmented control.
MusicPage {
    id: root
    property string tab: initialView.tab || "playlists"
    property string artists: initialView.artists || "artists"
    viewExtras: ({ tab: tab, artists: artists })
    readonly property bool listTab: tab === "songs" || tab === "uploads"
    readonly property bool playlistsTab: tab === "playlists"
    readonly property var items: query.items

    function tabLabel(id) {
        switch (id) {
        case "songs": return Translation.tr("Songs");
        case "albums": return Translation.tr("Albums");
        case "artists": return Translation.tr("Artists");
        case "podcasts": return Translation.tr("Podcasts");
        case "uploads": return Translation.tr("Uploads");
        default: return Translation.tr("Playlists");
        }
    }
    readonly property var emptyTexts: ({
        songs: Translation.tr("No saved songs"),
        playlists: Translation.tr("No playlists yet"),
        albums: Translation.tr("No saved albums"),
        artists: Translation.tr("No artists"),
        podcasts: Translation.tr("No saved podcasts"),
        uploads: Translation.tr("No uploaded files")
    })

    MusicQuery {
        id: query
        params: !MusicStore.signedIn ? null
            : root.tab === "podcasts" ? { op: "podcasts" }
            : root.tab === "uploads" ? { op: "uploads" }
            : { op: "library", section: root.tab === "artists" ? root.artists : root.tab, limit: MusicStyle.libraryLimit }
    }
    MusicGrid {
        id: grid
        width: root.width
    }
    // The dashed tile takes the first cell of the Playlists grid.
    readonly property var gridRows: {
        if (!root.playlistsTab) return grid.rows(root.items);
        const first = root.items.slice(0, grid.columns - 1);
        const rest = grid.rows(root.items.slice(grid.columns - 1)).map(r => ({ offset: r.offset + first.length, items: r.items }));
        return [{ offset: 0, items: first, leadingNew: true }].concat(rest);
    }
    model: !MusicStore.signedIn || !query.ok ? [] : root.listTab ? root.items : root.gridRows
    spacing: root.listTab ? MusicStyle.rowGap : 0
    delegate: Loader {
        id: cell
        required property var modelData
        required property int index
        width: root.width
        sourceComponent: root.listTab ? trackRow : cardRow
        Component {
            id: trackRow
            MusicTrackRow {
                item: cell.modelData
                itemIndex: cell.index
                count: root.items.length
                showAlbum: true
                onActivated: MusicStore.activate(cell.modelData, root.items, cell.index, Translation.tr("Library"))
            }
        }
        Component {
            id: cardRow
            MusicCardRow {
                items: cell.modelData.items
                offset: cell.modelData.offset
                leadingNew: !!cell.modelData.leadingNew
                list: root.items
                cardWidth: grid.cellWidth
                sourceName: Translation.tr("Library")
            }
        }
    }

    header: Column {
        width: root.width
        MusicHero {
            width: parent.width
            spec: MusicStyle.heroSpec.library
            caption: Translation.tr("Your library")
            title: Translation.tr("Library")
            side: RowLayout {
                spacing: MusicStyle.gap
                MusicShortcutCard {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    title: Translation.tr("Liked songs")
                    subtitle: Translation.tr("Automatic playlist")
                    symbol: "favorite"
                    shape: "Sunny"
                    fill: MusicStyle.colPrimaryContainer
                    foreground: MusicStyle.colOnPrimaryContainer
                    onClicked: MusicNav.go("liked")
                }
                MusicShortcutCard {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    title: Translation.tr("History")
                    subtitle: Translation.tr("What played last")
                    symbol: "history"
                    shape: "Cookie9Sided"
                    fill: MusicStyle.colTertiaryContainer
                    foreground: MusicStyle.colOnTertiaryContainer
                    onClicked: MusicNav.go("history")
                }
            }
            MusicButton {
                visible: MusicStore.signedIn
                kind: "filled"
                symbol: "add"
                label: Translation.tr("New playlist")
                onClicked: MusicStore.openSheet("playlistEdit", {})
            }
        }
        MusicChipRow {
            width: parent.width
            visible: MusicStore.signedIn
            items: ["songs", "playlists", "albums", "artists", "podcasts", "uploads"].map(id => ({ id: id, label: root.tabLabel(id) }))
            selectedId: root.tab
            onSelected: id => {
                root.tab = id;
                root.scrollToTop();
            }
        }
        RowLayout {
            width: parent.width
            visible: MusicStore.signedIn && root.tab === "artists"
            spacing: MusicStyle.gap
            Item { width: 1; height: MusicStyle.gap }
            MusicSegmented {
                Layout.topMargin: MusicStyle.gap
                items: [
                    { id: "artists", label: Translation.tr("Subscribed"), symbol: "how_to_reg" },
                    { id: "trackArtists", label: Translation.tr("Artists of saved songs"), symbol: "library_music" }
                ]
                selectedId: root.artists
                onSelected: id => root.artists = id
            }
            MusicText {
                Layout.topMargin: MusicStyle.gap
                Layout.fillWidth: true
                text: Translation.tr("Two independent lists from the service")
                color: MusicStyle.colSubtext
                font.pixelSize: MusicStyle.textSmallSize
            }
        }
        Item { width: 1; height: MusicStyle.gap }
        MusicQueryState {
            width: parent.width
            query: query
            signInRequired: true
            skeleton: root.listTab ? "rows" : "cards"
            emptyTitle: root.emptyTexts[root.tab] || ""
            emptyAction: root.tab === "playlists" ? Translation.tr("New playlist") : Translation.tr("Explore")
            onEmptyActivated: root.tab === "playlists" ? MusicStore.openSheet("playlistEdit", {}) : MusicNav.go("explore")
        }
    }
    footer: Item {
        width: root.width
        height: MusicStyle.gapLarge
    }
}
