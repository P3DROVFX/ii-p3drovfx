pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// 07 Biblioteca (§9.8): routes cleanly between online library and SourceLibraryView
// so no online loaders/queries run when !MusicSources.online and no nested ListView
// overlays another ListView's contentItem.
Item {
    id: root

    Loader {
        anchors.fill: parent
        sourceComponent: MusicSources.online ? onlineLibraryComponent : sourceLibraryComponent
    }

    Component {
        id: sourceLibraryComponent
        SourceLibraryView {}
    }

    Component {
        id: onlineLibraryComponent
        MusicPage {
            id: onlinePage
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
                    : onlinePage.tab === "podcasts" ? { op: "podcasts" }
                    : onlinePage.tab === "uploads" ? { op: "uploads" }
                    : { op: "library", section: onlinePage.tab === "artists" ? onlinePage.artists : onlinePage.tab, limit: MusicStyle.libraryLimit }
            }
            MusicGrid {
                id: grid
                width: onlinePage.width
            }
            // The dashed tile takes the first cell of the Playlists grid.
            readonly property var gridRows: {
                if (!onlinePage.playlistsTab) return grid.rows(onlinePage.items);
                const first = onlinePage.items.slice(0, grid.columns - 1);
                const rest = grid.rows(onlinePage.items.slice(grid.columns - 1)).map(r => ({ offset: r.offset + first.length, items: r.items }));
                return [{ offset: 0, items: first, leadingNew: true }].concat(rest);
            }
            listRows: !MusicStore.signedIn || !query.ok ? [] : onlinePage.listTab ? onlinePage.items : onlinePage.gridRows
            rowsKey: onlinePage.tab
            spacing: onlinePage.listTab ? MusicStyle.listRowGap : 0
            delegate: Loader {
                id: cell
                readonly property var modelData: onlinePage.rowData[index] ?? ({})
                required property int index
                width: onlinePage.width
                sourceComponent: onlinePage.listTab ? trackRow : cardRow
                Component {
                    id: trackRow
                    MusicTrackRow {
                        item: cell.modelData
                        itemIndex: cell.index
                        count: onlinePage.items.length
                        showAlbum: true
                        onActivated: MusicStore.activate(cell.modelData, onlinePage.items, cell.index, Translation.tr("Library"), true)
                    }
                }
                Component {
                    id: cardRow
                    MusicCardRow {
                        items: cell.modelData.items ?? []
                        offset: cell.modelData.offset ?? 0
                        leadingNew: !!cell.modelData.leadingNew
                        list: onlinePage.items
                        cardWidth: grid.cellWidth
                        sourceName: Translation.tr("Library")
                    }
                }
            }

            header: Column {
                width: onlinePage.width
                MusicHero {
                    id: libHero
                    width: parent.width
                    spec: MusicStyle.heroSpec.library
                    caption: Translation.tr("Your library")
                    title: Translation.tr("Library")
                    side: GridLayout {
                        id: libSideGrid
                        columns: width < 360 ? 1 : 2
                        columnSpacing: MusicStyle.gap
                        rowSpacing: MusicStyle.gap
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
                            title: Translation.tr("Downloads")
                            subtitle: MusicDownloads.activeCount > 0
                                ? Translation.tr("%1 downloading").arg(MusicDownloads.activeCount)
                                : Translation.tr("Saved offline")
                            symbol: MusicDownloads.activeCount > 0 ? "downloading" : "download_done"
                            shape: "Cookie9Sided"
                            fill: MusicStyle.colSecondaryContainer
                            foreground: MusicStyle.colOnSecondaryContainer
                            onClicked: MusicNav.go("downloads")
                        }
                        MusicShortcutCard {
                            Layout.fillWidth: true
                            Layout.columnSpan: libSideGrid.columns
                            Layout.preferredWidth: 1
                            title: Translation.tr("History")
                            subtitle: Translation.tr("Played & downloaded")
                            symbol: "history"
                            shape: "Clover4Leaf"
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
                    MusicButton {
                        visible: libHero.narrow
                        kind: "tonal"
                        symbol: MusicDownloads.activeCount > 0 ? "downloading" : "download_done"
                        label: MusicDownloads.activeCount > 0
                            ? Translation.tr("Downloads (%1)").arg(MusicDownloads.activeCount)
                            : Translation.tr("Downloads")
                        onClicked: MusicNav.go("downloads")
                    }
                    MusicButton {
                        visible: libHero.narrow
                        kind: "tonal"
                        symbol: "history"
                        label: Translation.tr("History")
                        onClicked: MusicNav.go("history")
                    }
                }
                MusicChipRow {
                    width: parent.width
                    visible: MusicStore.signedIn
                    items: ["songs", "playlists", "albums", "artists", "podcasts", "uploads"].map(id => ({ id: id, label: onlinePage.tabLabel(id) }))
                    selectedId: onlinePage.tab
                    onSelected: id => {
                        onlinePage.tab = id;
                        onlinePage.scrollToTop();
                    }
                }
                RowLayout {
                    width: parent.width
                    visible: MusicStore.signedIn && onlinePage.tab === "artists"
                    spacing: MusicStyle.gap
                    Item { width: 1; height: MusicStyle.gap }
                    MusicSegmented {
                        Layout.topMargin: MusicStyle.gap
                        items: [
                            { id: "artists", label: Translation.tr("Subscribed"), symbol: "how_to_reg" },
                            { id: "trackArtists", label: Translation.tr("Artists of saved songs"), symbol: "library_music" }
                        ]
                        selectedId: onlinePage.artists
                        onSelected: id => onlinePage.artists = id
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
                    skeleton: onlinePage.listTab ? "rows" : "cards"
                    emptyTitle: onlinePage.emptyTexts[onlinePage.tab] || ""
                    emptyAction: onlinePage.tab === "playlists" ? Translation.tr("New playlist") : Translation.tr("Explore")
                    onEmptyActivated: onlinePage.tab === "playlists" ? MusicStore.openSheet("playlistEdit", {}) : MusicNav.go("explore")
                }
            }
            footer: Item {
                width: onlinePage.width
                height: MusicStyle.gapLarge
            }
        }
    }
}
