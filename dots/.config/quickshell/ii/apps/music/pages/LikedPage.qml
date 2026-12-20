pragma ComponentBehavior: Bound
import QtQuick
import qs.services
import qs.music
import "SourceHelpers.js" as SH

// 08 Músicas curtidas (§9.9): automatic playlist, numbered, paged. The first page size is
// never shown as a total. Rows whose like was removed leave the list.
MusicPage {
    id: root
    pager: query
    readonly property var sourceTracks: MusicSources.online ? [] : SH.normalizeTracks(MusicSources.tracks, MusicSources.current).filter(t => {
        const st = MusicStore.likeState(t);
        return st === "yes" || (st === "unknown" && t.liked);
    })
    readonly property var tracks: MusicSources.online ? query.items.filter(t => MusicStore.likeState(t) !== "no") : sourceTracks
    MusicQuery {
        id: query
        params: MusicSources.online && MusicStore.signedIn ? { op: "page", section: "liked" } : null
    }
    model: (!MusicSources.online || query.ok) ? root.tracks : []
    delegate: MusicTrackRow {
        required property var modelData
        required property int index
        width: root.width
        opacity: MusicSources.currentOffline ? 0.38 : 1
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
        SourceStateBanner {
            width: parent.width
        }
        MusicHero {
            width: parent.width
            spec: MusicStyle.heroSpec.liked
            caption: MusicSources.online ? Translation.tr("Automatic playlist")
                : MusicSources.local ? Translation.tr("Saved in this app")
                : Translation.tr("Favorites on server")
            title: Translation.tr("Liked songs")
            meta: MusicSources.online
                ? Translation.tr("Everything you liked on this account. The total only appears when the service reports it.")
                : MusicSources.local
                ? Translation.tr("Songs from your local library that you liked.")
                : Translation.tr("Your favorites synced with %1.").arg(MusicSources.name)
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
            MusicIconButton {
                visible: root.tracks.length > 1 && MusicStore.caps.shuffle
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "shuffle"
                label: Translation.tr("Shuffle")
                onClicked: MusicPlayer.playShuffled(root.tracks, Translation.tr("Liked songs"))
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
        MusicQueryState {
            width: parent.width
            visible: MusicSources.online
            query: query
            signInRequired: true
            emptySymbol: "favorite"
            emptyTitle: Translation.tr("No liked songs yet")
        }
        MusicEmptyState {
            width: parent.width
            visible: !MusicSources.online && !MusicSources.loading && root.tracks.length === 0
            kind: "empty"
            symbol: "favorite"
            title: Translation.tr("No liked songs yet")
        }
    }
    footer: MusicListFooter {
        width: root.width
        query: query
        endText: Translation.tr("End of your liked songs")
    }
}
