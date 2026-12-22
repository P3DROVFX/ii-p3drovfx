pragma ComponentBehavior: Bound
import QtQuick
import qs.services
import qs.music

// 15 Podcast (§9.16): cover + description, "Play the latest", episode rows. Progress
// filters only appear when the service reports progress (it does not yet).
MusicPage {
    id: root
    readonly property var show: query.data || ({})
    readonly property var episodes: query.items
    readonly property string cover: args.thumbnail || show.thumbnail || episodes[0]?.thumbnail || ""
    MusicQuery {
        id: query
        params: root.args.id ? { op: "podcast", browseId: root.args.id } : null
        extract: d => d?.episodes || []
    }
    listRows: query.ok ? root.episodes : []
    delegate: MusicEpisodeRow {
        readonly property var modelData: root.rowData[index] ?? ({})
        required property int index
        width: root.width
        item: Object.assign({ podcast: root.show.title || root.args.title || "" }, modelData)
        itemIndex: index
        count: root.episodes.length
    }
    header: Column {
        width: root.width
        MusicHero {
            width: parent.width
            spec: MusicStyle.heroSpec.podcast
            caption: root.show.author ? Translation.tr("Podcast · %1").arg(root.show.author) : Translation.tr("Podcast")
            title: root.show.title || root.args.title || ""
            meta: root.show.description || ""
            side: Item {
                implicitHeight: MusicStyle.heroPodcastCover
                MusicCover {
                    anchors.right: parent.right
                    size: MusicStyle.heroPodcastCover
                    shape: "Cookie9Sided"
                    url: root.cover
                    fallbackSymbol: "podcasts"
                }
            }
            narrowSide: Component {
                MusicCover {
                    size: MusicStyle.heroNarrowCover
                    shape: "Cookie9Sided"
                    url: root.cover
                    fallbackSymbol: "podcasts"
                }
            }
            MusicButton {
                visible: root.episodes.length > 0
                kind: "filled"
                size: MusicStyle.heroActionSize
                symbol: "play_arrow"
                label: Translation.tr("Play the latest")
                onClicked: MusicPlayer.playCollection([root.episodes[0]], 0, root.show.title || "")
            }
        }
        MusicQueryState {
            width: parent.width
            query: query
            emptySymbol: "podcasts"
            emptyTitle: Translation.tr("No episodes")
        }
    }
    footer: Item { width: root.width; height: MusicStyle.gapLarge }
}
