pragma ComponentBehavior: Bound
import QtQuick
import qs.services
import qs.music

// 08 Músicas curtidas (§9.9): automatic playlist, numbered, paged. The first page size is
// never shown as a total. Rows whose like was removed leave the list.
MusicPage {
    id: root
    pager: query
    readonly property var tracks: query.items.filter(t => MusicStore.likeState(t) !== "no")
    MusicQuery {
        id: query
        params: MusicStore.signedIn ? { op: "page", section: "liked" } : null
    }
    model: query.ok ? root.tracks : []
    delegate: MusicTrackRow {
        required property var modelData
        required property int index
        width: root.width
        item: modelData
        itemIndex: index
        count: root.tracks.length
        numbered: true
        showCover: true
        showAlbum: true
        badge: MusicStore.likeState(modelData) === "pending" ? Translation.tr("Removing") : ""
        onActivated: MusicPlayer.playCollection(root.tracks, index, Translation.tr("Liked songs"))
    }

    header: Column {
        width: root.width
        MusicHero {
            width: parent.width
            spec: MusicStyle.heroSpec.liked
            caption: Translation.tr("Automatic playlist")
            title: Translation.tr("Liked songs")
            meta: Translation.tr("Everything you liked on this account. The total only appears when the service reports it.")
            side: Item {
                implicitHeight: MusicStyle.heroSpec.liked.min
                MusicCover {
                    x: MusicStyle.gapHuge
                    size: MusicStyle.likedCollageBig
                    shape: "Cookie12Sided"
                    url: root.tracks[0]?.thumbnail || ""
                }
                MusicCover {
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    size: MusicStyle.likedCollageSmall
                    radius: MusicStyle.pill(MusicStyle.likedCollageSmall)
                    url: root.tracks[1]?.thumbnail || ""
                }
                MusicShapeIcon {
                    anchors.centerIn: parent
                    anchors.horizontalCenterOffset: MusicStyle.gapHuge
                    size: MusicStyle.likedCollageShape
                    shape: "Sunny"
                    symbol: "favorite"
                    backgroundColor: MusicStyle.colPrimaryContainer
                    iconColor: MusicStyle.colOnPrimaryContainer
                }
            }
            MusicButton {
                visible: root.tracks.length > 0
                kind: "filled"
                size: MusicStyle.heroActionSize
                symbol: "play_arrow"
                label: Translation.tr("Play")
                onClicked: MusicPlayer.playCollection(root.tracks, 0, Translation.tr("Liked songs"))
            }
            MusicButton {
                visible: root.tracks.length > 0
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "queue_music"
                label: Translation.tr("Add to queue")
                onClicked: {
                    for (const t of root.tracks) MusicPlayer.enqueue(t, false);
                }
            }
        }
        MusicTrackHeader {
            width: parent.width
            visible: query.ok && root.tracks.length > 0
            numbered: true
            showCover: true
            showAlbum: true
        }
        MusicQueryState {
            width: parent.width
            query: query
            signInRequired: true
            emptySymbol: "favorite"
            emptyTitle: Translation.tr("No liked songs yet")
        }
    }
    footer: MusicListFooter {
        width: root.width
        query: query
        endText: Translation.tr("End of your liked songs")
    }
}
