pragma ComponentBehavior: Bound
import QtQuick
import qs.services
import qs.music

// The whole "Listen again" of the service, in a grid: the home shows only its first items.
MusicPage {
    id: root
    objectName: "musicListenAgain"
    readonly property string name: args.title || Translation.tr("Listen again")
    readonly property var songs: query.items.filter(i => i.videoId && i.type !== "episode")
    pager: query
    MusicQuery {
        id: query
        params: ({ op: "page", section: "listenAgain", limit: 50 })
    }
    MusicGrid {
        id: grid
        width: root.width
    }
    listRows: query.ok ? grid.rows(query.items) : []
    spacing: 0
    delegate: MusicCardRow {
        required property int index
        readonly property var modelData: root.rowData[index] ?? ({})
        width: root.width
        items: modelData.items ?? []
        offset: modelData.offset ?? 0
        list: query.items
        cardWidth: grid.cellWidth
        sourceName: root.name
    }

    header: Column {
        width: root.width
        MusicHero {
            width: parent.width
            spec: MusicStyle.heroSpec.listenagain
            caption: Translation.tr("Home")
            title: root.name
            meta: Translation.tr("What you have been playing, all in one place.")
            side: Item {
                implicitHeight: MusicStyle.heroCategoryShape
                MusicShapeIcon {
                    anchors.right: parent.right
                    size: MusicStyle.heroCategoryShape
                    shape: "Cookie12Sided"
                    symbol: "replay"
                    backgroundColor: MusicStyle.colSecondaryContainer
                    iconColor: MusicStyle.colOnSecondaryContainer
                }
            }
            MusicButton {
                visible: root.songs.length > 0
                kind: "filled"
                symbol: "play_arrow"
                label: Translation.tr("Play")
                onClicked: MusicPlayer.playCollection(root.songs, 0, root.name)
            }
            MusicButton {
                visible: root.songs.length > 1 && MusicStore.caps.shuffle
                kind: "tonal"
                symbol: "shuffle"
                label: Translation.tr("Shuffle")
                onClicked: MusicPlayer.playShuffled(root.songs, root.name)
            }
        }
        MusicQueryState {
            width: parent.width
            query: query
            skeleton: "cards"
            emptyTitle: Translation.tr("Nothing played yet")
        }
    }
    footer: MusicListFooter {
        width: root.width
        query: query
        errorText: Translation.tr("Could not load more")
    }
}
