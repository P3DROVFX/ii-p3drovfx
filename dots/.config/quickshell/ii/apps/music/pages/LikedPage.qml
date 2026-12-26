pragma ComponentBehavior: Bound
import QtQuick
import qs.services
import qs.music
import "SourceHelpers.js" as SH
import "ListLogic.js" as ListLogic
import "../MusicMixLogic.js" as MixLogic

// 08 Músicas curtidas (§9.9): automatic playlist, numbered, paged. The first page size is
// never shown as a total. Rows whose like was removed leave the list.
MusicPage {
    id: root
    pager: query
    property string sort: initialView.sort || "order"
    property string filter: initialView.filter || ""
    readonly property bool arranged: sort !== "order" || filter.trim().length > 0
    viewExtras: ({ sort: sort, filter: filter })
    MusicLoadAll {
        id: loadAll
        query: query
        active: root.arranged
    }
    readonly property var sourceTracks: MusicSources.online ? [] : SH.normalizeTracks(MusicSources.tracks, MusicSources.current).filter(t => {
        const st = MusicStore.likeState(t);
        return st === "yes" || (st === "unknown" && t.liked);
    })
    readonly property var all: MusicSources.online ? query.items.filter(t => MusicStore.likeState(t) !== "no") : sourceTracks
    readonly property string mixPlaylistId: "LM"
    readonly property bool mixEnabled: MusicMix.isMixEnabled(root.mixPlaylistId)
    onAllChanged: if (root.all.length > 0) MusicMix.ensurePlaylistLoaded(root.mixPlaylistId, root.all)
    Component.onCompleted: MusicMix.ensurePlaylistLoaded(root.mixPlaylistId, root.all)
    readonly property var tracks: {
        void MusicMix.stateVersion;
        if (arranged) return ListLogic.apply(all, sort, filter, t => MusicStats.playsOf(t.videoId));
        return root.mixEnabled ? MusicMix.orderedTracks(root.mixPlaylistId, all) : all;
    }
    readonly property var playableTracks: root.tracks.filter(t => MusicSources.isTrackPlayable(t))
    function playFromPlayableIndex(playIdx: int): void {
        if (playIdx < 0) return;
        if (root.mixEnabled)
            MusicPlayer.playMixedCollection(root.mixPlaylistId, root.playableTracks, playIdx, Translation.tr("Liked songs"), "liked", root.playContinuation());
        else
            MusicPlayer.playCollection(root.playableTracks, playIdx, Translation.tr("Liked songs"), "liked", "LM", root.playContinuation());
    }
    function playableIndexFor(trackIndex) {
        if (trackIndex < 0 || trackIndex >= root.tracks.length) return -1;
        if (!MusicSources.isTrackPlayable(root.tracks[trackIndex])) return -1;
        let rel = 0;
        for (let i = 0; i < trackIndex; i++) {
            if (MusicSources.isTrackPlayable(root.tracks[i])) rel++;
        }
        return rel;
    }
    MusicQuery {
        id: query
        params: MusicSources.online && MusicStore.signedIn ? { op: "page", section: "liked" } : null
    }
    function playContinuation() {
        return MusicSources.online && !root.arranged ? { query: query, filter: t => MusicStore.likeState(t) !== "no" } : null;
    }
    listRows: (!MusicSources.online || query.ok) ? root.tracks : []
    delegate: Column {
        id: rowWrap
        readonly property var modelData: root.rowData[index] ?? ({})
        readonly property var nextTrack: (index + 1 < root.tracks.length) ? root.tracks[index + 1] : null
        readonly property var mixAnalysis: {
            void MusicMix.analysis.analysisVersion;
            return (root.mixEnabled && modelData?.videoId) ? MusicMix.analysis.analysisOf(modelData.videoId) : null;
        }
        required property int index
        width: root.width
        spacing: 0

        MusicTrackRow {
            width: parent.width
            item: rowWrap.modelData
            itemIndex: rowWrap.index
            count: root.tracks.length
            numbered: true
            showCover: true
            showAlbum: true
            mixMode: root.mixEnabled
            mixBpm: MixLogic.formatBpm(rowWrap.mixAnalysis?.bpm)
            mixCamelot: rowWrap.mixAnalysis?.camelot || ""
            badge: MusicStore.likeState(rowWrap.modelData) === "pending" ? Translation.tr("Removing") : ""
            onActivated: root.playFromPlayableIndex(root.playableIndexFor(rowWrap.index))
        }

        Loader {
            width: parent.width
            active: root.mixEnabled && rowWrap.nextTrack !== null
            visible: active
            sourceComponent: MusicTransitionPill {
                playlistId: root.mixPlaylistId
                fromTrack: rowWrap.modelData
                toTrack: rowWrap.nextTrack
            }
        }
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
                isEnabled: root.playableTracks.length > 0
                kind: "filled"
                size: MusicStyle.heroActionSize
                symbol: "play_arrow"
                label: Translation.tr("Play")
                onClicked: root.playFromPlayableIndex(0)
            }
            MusicIconButton {
                visible: root.tracks.length > 1 && MusicStore.caps.shuffle
                isEnabled: root.playableTracks.length > 1
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "shuffle"
                label: Translation.tr("Shuffle")
                onClicked: MusicPlayer.playShuffled(root.playableTracks, Translation.tr("Liked songs"), "liked", "LM", root.playContinuation())
            }
            MusicButton {
                visible: root.tracks.length > 0
                isEnabled: root.playableTracks.length > 0
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "queue_music"
                label: Translation.tr("Add to queue")
                onClicked: {
                    MusicPlayer.enqueueMany(root.playableTracks, false);
                }
            }
        }
        MusicListTools {
            width: parent.width
            visible: root.all.length > 1
            sort: root.sort
            filter: root.filter
            loadingAll: loadAll.working
            onSortPicked: id => root.sort = id
            onFilterPicked: text => root.filter = text
        }
        Item { width: 1; height: MusicStyle.gapSmall }
        MusicMixBar {
            width: parent.width
            visible: root.all.length > 1
            playlistId: root.mixPlaylistId
            playlistTitle: Translation.tr("Liked songs")
            tracks: root.playableTracks
            compact: root.width < 560
        }
        Item { width: 1; height: MusicStyle.gapSmall; visible: root.all.length > 1 }
        MusicEmptyState {
            width: parent.width
            visible: root.all.length > 0 && root.tracks.length === 0 && !loadAll.working
            kind: "empty"
            symbol: "search_off"
            title: Translation.tr("No song matches the filter")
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
            visible: !MusicSources.online && !MusicSources.loading && root.all.length === 0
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
