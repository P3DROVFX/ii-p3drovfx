pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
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
    readonly property var albumItems: sections.find(s => s.type === "albums")?.items || []
    readonly property var singleItems: sections.find(s => s.type === "singles")?.items || []
    readonly property var photo: info.thumbnail || ""
    readonly property string radioId: info.radioId || ""
    readonly property bool canSubscribe: MusicStore.caps.subscribe && MusicStore.signedIn
    readonly property string subscribers: String(info.subscribers || "").trim()
    readonly property string description: String(info.description || "").replace(/\s+/g, " ").trim()
    // Every song of the artist is a playlist on the service ("VL" + id).
    readonly property string songsPlaylistId: String(sections.find(s => s.type === "songs")?.browseId || "").replace(/^VL/, "")
    function openAllSongs() {
        MusicNav.go("playlist", { id: root.songsPlaylistId, title: Translation.tr("%1 · Songs").arg(root.name) });
    }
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
                spacing: MusicStyle.listRowGap
                topPadding: MusicStyle.sectionTop - MusicStyle.gapLarge
                readonly property var rows: root.allSongs ? root.songs : root.songs.slice(0, MusicStyle.artistSongs)
                MusicSectionHead {
                    width: parent.width
                    title: Translation.tr("Songs")
                    MusicButton {
                        visible: root.songsPlaylistId.length > 0
                        kind: "tonal"
                        symbol: "queue_music"
                        label: Translation.tr("All songs")
                        onClicked: root.openAllSongs()
                    }
                    MusicButton {
                        visible: !root.songsPlaylistId && root.songs.length > MusicStyle.artistSongs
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
                        onActivated: MusicPlayer.playCollection(root.songs, index, root.name, "artist", root.args.id || "")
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
    function openMore(anchor) {
        const groups = [];
        const playback = [];
        if (root.songs.length > 0) playback.push({ icon: "play_arrow", label: Translation.tr("Play"), run: () => MusicPlayer.playCollection(root.songs, 0, root.name, "artist", root.args.id || "") });
        if (root.songs.length > 1 && MusicStore.caps.shuffle) playback.push({ icon: "shuffle", label: Translation.tr("Shuffle"), run: () => MusicPlayer.playShuffled(root.songs, root.name, "artist", root.args.id || "") });
        if (root.songs.length > 0) playback.push({ icon: "queue_music", label: Translation.tr("Add to queue"), run: () => { for (const t of root.songs) MusicPlayer.enqueue(t, false); } });
        if (root.songsPlaylistId) playback.push({ icon: "queue_music", label: Translation.tr("All songs"), run: () => root.openAllSongs() });
        if (playback.length) groups.push(playback);
        if (root.radioId.length > 0) groups.push([{ icon: "radio", label: Translation.tr("Artist radio"), run: () => MusicNav.go("radio", { id: root.radioId, radio: true, title: root.name }) }]);
        if (root.canSubscribe) groups.push([{
            icon: root.subscription === "yes" ? "check" : "person_add",
            label: root.subscription === "yes" ? Translation.tr("Subscribed") : Translation.tr("Subscribe"),
            run: () => MusicStore.toggleSubscribed(root.args.id)
        }]);
        if (groups.length) MusicStore.openActions(groups, anchor);
    }

    header: Column {
        width: root.width
        MusicArtistHero {
            width: parent.width
            name: root.name
            photo: root.photo
            subscribers: root.canSubscribe ? "" : root.subscribers
            description: root.description
            MusicButton {
                visible: root.songs.length > 1 && MusicStore.caps.shuffle
                kind: "filled"
                size: MusicStyle.heroActionSize
                symbol: "shuffle"
                label: Translation.tr("Shuffle")
                onClicked: MusicPlayer.playShuffled(root.songs, root.name, "artist", root.args.id || "")
            }
            MusicButton {
                visible: root.songs.length > 0 && !(root.songs.length > 1 && MusicStore.caps.shuffle)
                kind: "filled"
                size: MusicStyle.heroActionSize
                symbol: "play_arrow"
                label: Translation.tr("Play")
                onClicked: MusicPlayer.playCollection(root.songs, 0, root.name, "artist", root.args.id || "")
            }
            MusicButton {
                visible: root.radioId.length > 0
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "radio"
                label: Translation.tr("Mix")
                onClicked: MusicNav.go("radio", { id: root.radioId, radio: true, title: root.name })
            }
            MusicButton {
                visible: root.canSubscribe
                kind: root.subscription === "yes" ? "tonal" : "tertiary-container"
                size: MusicStyle.heroActionSize
                symbol: root.subscription === "yes" ? "check" : "person_add"
                busy: root.subscription === "pending"
                label: (root.subscription === "yes" ? Translation.tr("Subscribed") : Translation.tr("Subscribe"))
                    + (root.subscribers ? " · " + root.subscribers : "")
                onClicked: MusicStore.toggleSubscribed(root.args.id)
            }
            MusicIconButton {
                id: moreButton
                visible: root.songs.length > 0 || root.radioId.length > 0
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "more_vert"
                label: Translation.tr("More options")
                onClicked: root.openMore(moreButton)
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
