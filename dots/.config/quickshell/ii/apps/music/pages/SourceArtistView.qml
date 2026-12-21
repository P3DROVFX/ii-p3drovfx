pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music
import "SourceHelpers.js" as SH

// Artist view for Local and Server sources.
MusicPage {
    id: root
    readonly property string artistId: args.id || ""
    readonly property string srcId: {
        if (artistId.startsWith("local:")) return "local";
        if (artistId.startsWith("jf-")) {
            const idx = artistId.indexOf(":");
            return idx > 0 ? artistId.slice(0, idx) : MusicSources.current;
        }
        return MusicSources.current;
    }
    readonly property var artistTracks: {
        void MusicCatalogIndex.catalogVersion;
        return MusicCatalogIndex.artistTracks(artistId, args.title);
    }
    readonly property string name: args.title || artistTracks[0]?.artist || ""
    readonly property string photo: artistTracks.find(t => t.thumbnail)?.thumbnail || ""
    readonly property var albums: SH.albumsFromTracks(artistTracks, srcId)
    readonly property var playableTracks: root.artistTracks.filter(t => MusicSources.isTrackPlayable(t))
    readonly property bool anyPlayable: root.playableTracks.length > 0

    function playableIndexFor(trackIndex) {
        if (trackIndex < 0 || trackIndex >= root.artistTracks.length) return -1;
        if (!MusicSources.isTrackPlayable(root.artistTracks[trackIndex])) return -1;
        let rel = 0;
        for (let i = 0; i < trackIndex; i++) {
            if (MusicSources.isTrackPlayable(root.artistTracks[i])) rel++;
        }
        return rel;
    }

    model: root.artistTracks
    delegate: MusicTrackRow {
        required property var modelData
        required property int index
        width: root.width
        item: modelData
        itemIndex: index
        count: root.artistTracks.length
        numbered: true
        showCover: true
        showAlbum: true
        badge: modelData?.localCopy
            ? Translation.tr("Local")
            : (modelData?.format ? String(modelData.format).toUpperCase() : "")
        onActivated: {
            const playIdx = root.playableIndexFor(index);
            if (playIdx < 0) {
                MusicStore.toast(
                    modelData?.available === false
                        ? Translation.tr("This song is not available")
                        : Translation.tr("Unavailable while offline"),
                    "cloud_off", "info", "", null
                );
                return;
            }
            MusicPlayer.playCollection(root.playableTracks, playIdx, root.name, "artist", root.artistId);
        }
    }

    header: Column {
        width: root.width
        spacing: MusicStyle.gapSmall

        SourceStateBanner {
            width: parent.width
        }

        MusicArtistHero {
            width: parent.width
            name: root.name
            photo: root.photo
            description: root.artistTracks.length === 1
                ? Translation.tr("1 song")
                : Translation.tr("%1 songs").arg(root.artistTracks.length)
            MusicButton {
                visible: root.artistTracks.length > 0
                kind: "filled"
                size: MusicStyle.heroActionSize
                symbol: "play_arrow"
                fillIcon: true
                isEnabled: root.anyPlayable
                label: Translation.tr("Play")
                onClicked: {
                    if (!root.anyPlayable) return;
                    MusicPlayer.playCollection(root.playableTracks, 0, root.name, "artist", root.artistId);
                }
            }
            MusicIconButton {
                visible: root.artistTracks.length > 1
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "shuffle"
                isEnabled: root.playableTracks.length > 1
                label: Translation.tr("Shuffle")
                onClicked: {
                    if (root.playableTracks.length <= 1) return;
                    MusicPlayer.playShuffled(root.playableTracks, root.name, "artist", root.artistId);
                }
            }
            MusicButton {
                visible: root.artistTracks.length > 0
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "queue_music"
                isEnabled: root.anyPlayable
                label: Translation.tr("Add to queue")
                onClicked: {
                    if (!root.anyPlayable) return;
                    for (const t of root.playableTracks)
                        MusicPlayer.enqueue(t, false);
                }
            }
        }

        MusicSectionHead {
            width: parent.width
            visible: root.artistTracks.length > 0
            title: Translation.tr("Songs")
        }

        MusicEmptyState {
            width: parent.width
            visible: !MusicSources.loading && root.artistTracks.length === 0
                && !(MusicSources.isServer && MusicSources.currentOffline && !MusicSources.hasCatalogCache)
            kind: "empty"
            symbol: "person"
            title: Translation.tr("Nothing from this artist yet")
        }
    }

    footer: Column {
        width: root.width
        topPadding: MusicStyle.sectionTop
        visible: root.albums.length > 0
        MusicShelf {
            width: parent.width
            section: ({
                title: Translation.tr("Albums"),
                items: root.albums
            })
        }
    }
}
