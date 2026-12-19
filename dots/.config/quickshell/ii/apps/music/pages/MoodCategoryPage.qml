pragma ComponentBehavior: Bound
import QtQuick
import qs.services
import qs.music

// 06 Categoria aberta (§9.7): back chip, hero with the category shape, playlists grid.
MusicPage {
    id: root
    readonly property string name: args.title || ""
    MusicQuery {
        id: query
        params: ({ op: "mood", params: root.args.id })
    }
    MusicGrid {
        id: grid
        width: root.width
    }
    model: query.ok ? grid.rows(query.items) : []
    spacing: 0
    delegate: MusicCardRow {
        required property var modelData
        items: modelData.items
        offset: modelData.offset
        list: query.items
        cardWidth: grid.cellWidth
        sourceName: root.name
    }

    header: Column {
        width: root.width
        MusicButton {
            kind: "tonal"
            symbol: "arrow_back"
            label: Translation.tr("Moods and genres")
            onClicked: MusicNav.canGoBack && MusicNav.backStack[MusicNav.backStack.length - 1]?.page === "moods" ? MusicNav.back() : MusicNav.go("moods")
        }
        MusicHero {
            width: parent.width
            spec: MusicStyle.heroSpec.mood
            caption: Translation.tr("Mood")
            title: root.name
            meta: Translation.tr("Playlists from the service for this moment.")
            side: Item {
                implicitHeight: MusicStyle.heroCategoryShape
                MusicShapeIcon {
                    anchors.right: parent.right
                    size: MusicStyle.heroCategoryShape
                    shape: "Cookie9Sided"
                    symbol: MusicStore.moodIcon(root.name)
                    backgroundColor: MusicStyle.colSecondaryContainer
                    iconColor: MusicStyle.colOnSecondaryContainer
                }
            }
            MusicButton {
                visible: query.items.length > 0
                kind: "filled"
                symbol: "play_arrow"
                label: Translation.tr("Play a playlist")
                onClicked: MusicStore.playContainer(query.items[0], root.name)
            }
        }
        MusicQueryState {
            width: parent.width
            query: query
            skeleton: "cards"
            emptyTitle: Translation.tr("No playlists for this mood")
        }
    }
}
