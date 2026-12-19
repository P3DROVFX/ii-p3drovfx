pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// 13 Artista (§9.14): sections in service order, each hidden when empty. Songs: 5 rows +
// "See all"; albums/singles: shelves; videos: 16:9 shelf; related: round cards.
MusicPage {
    id: root
    readonly property var info: query.data || ({})
    readonly property string name: info.title || args.title || ""
    readonly property var sections: (info.sections || []).filter(s => (s.items || []).length > 0)
    readonly property var songs: sections.find(s => s.type === "songs")?.items || []
    readonly property var photo: info.thumbnail || ""
    readonly property string radioId: info.radioId || ""
    property bool allSongs: false
    readonly property string subscription: MusicStore.subscribed[args.id] || "unknown"

    MusicQuery {
        id: query
        params: root.args.id ? { op: "artist", browseId: root.args.id } : null
        extract: d => d?.sections || []
    }
    model: query.ok ? root.sections : []
    spacing: MusicStyle.gapLarge
    delegate: Loader {
        id: block
        required property var modelData
        width: root.width
        sourceComponent: modelData.type === "songs" ? songsBlock : shelfBlock
        Component {
            id: shelfBlock
            MusicShelf {
                section: ({ title: root.sectionTitle(block.modelData.type), items: block.modelData.items })
                video: block.modelData.type === "videos"
            }
        }
        Component {
            id: songsBlock
            Column {
                spacing: MusicStyle.rowGap
                topPadding: MusicStyle.sectionTop - MusicStyle.gapLarge
                readonly property var rows: root.allSongs ? root.songs : root.songs.slice(0, MusicStyle.artistSongs)
                MusicSectionHead {
                    width: parent.width
                    title: Translation.tr("Songs")
                    MusicButton {
                        visible: root.songs.length > MusicStyle.artistSongs
                        kind: "text"
                        label: root.allSongs ? Translation.tr("Show less") : Translation.tr("See all")
                        onClicked: root.allSongs = !root.allSongs
                    }
                }
                Item { width: 1; height: MusicStyle.sectionHeadGap - MusicStyle.rowGap * 2 }
                Repeater {
                    model: parent.rows
                    MusicTrackRow {
                        required property var modelData
                        required property int index
                        width: root.width
                        item: modelData
                        itemIndex: index
                        count: root.allSongs ? root.songs.length : Math.min(root.songs.length, MusicStyle.artistSongs)
                        numbered: true
                        showCover: true
                        showAlbum: true
                        onActivated: MusicPlayer.playCollection(root.songs, index, root.name)
                    }
                }
            }
        }
    }
    function sectionTitle(type) {
        switch (type) {
        case "albums": return Translation.tr("Albums");
        case "singles": return Translation.tr("Singles and EPs");
        case "videos": return Translation.tr("Videos");
        case "related": return Translation.tr("Fans also like");
        case "playlists": return Translation.tr("Playlists");
        default: return type || "";
        }
    }

    header: Column {
        width: root.width
        MusicHero {
            width: parent.width
            spec: MusicStyle.heroSpec.artist
            caption: Translation.tr("Artist")
            title: root.name
            meta: root.info.subscribers || ""
            side: Item {
                implicitHeight: MusicStyle.heroArtistPhoto
                Loader {
                    anchors.right: parent.right
                    sourceComponent: root.photo ? photoCover : photoShape
                }
                Component {
                    id: photoCover
                    MusicCover {
                        size: MusicStyle.heroArtistPhoto
                        shape: "Flower"
                        url: root.photo
                    }
                }
                Component {
                    id: photoShape
                    MusicShapeIcon {
                        size: MusicStyle.heroArtistPhoto
                        shape: "Flower"
                        symbol: "person"
                        backgroundColor: MusicStyle.colSecondaryContainer
                        iconColor: MusicStyle.colOnSecondaryContainer
                    }
                }
            }
            MusicButton {
                visible: root.songs.length > 0
                kind: "filled"
                size: MusicStyle.heroActionSize
                symbol: "play_arrow"
                label: Translation.tr("Play")
                onClicked: MusicPlayer.playCollection(root.songs, 0, root.name)
            }
            MusicButton {
                visible: MusicStore.caps.subscribe && MusicStore.signedIn
                kind: root.subscription === "yes" ? "tonal" : "filled"
                size: MusicStyle.heroActionSize
                symbol: root.subscription === "yes" ? "check" : "person_add"
                busy: root.subscription === "pending"
                label: root.subscription === "yes" ? Translation.tr("Subscribed") : Translation.tr("Subscribe")
                onClicked: MusicStore.toggleSubscribed(root.args.id)
            }
            MusicButton {
                visible: root.radioId.length > 0
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "radio"
                label: Translation.tr("Artist radio")
                onClicked: MusicNav.go("radio", { id: root.radioId, radio: true, title: root.name })
            }
        }
        MusicQueryState {
            width: parent.width
            query: query
            skeleton: "cards"
            emptyTitle: Translation.tr("Nothing from this artist yet")
        }
    }
    footer: Item { width: root.width; height: MusicStyle.gapLarge }
}
