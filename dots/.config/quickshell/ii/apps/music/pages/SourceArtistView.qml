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
    readonly property var allTracks: SH.normalizeTracks(MusicSources.tracks, srcId)
    readonly property var artistTracks: {
        const byId = allTracks.filter(t => (t.artistIds || []).includes(artistId));
        if (byId.length > 0) return byId;
        const name = String(args.title || "").trim().toLowerCase();
        if (!name) return [];
        return allTracks.filter(t => t.artist.toLowerCase() === name);
    }
    readonly property string name: args.title || artistTracks[0]?.artist || ""
    readonly property string photo: artistTracks.find(t => t.thumbnail)?.thumbnail || ""
    readonly property var albums: SH.albumsFromTracks(artistTracks, srcId)

    model: root.artistTracks
    delegate: MusicTrackRow {
        required property var modelData
        required property int index
        width: root.width
        opacity: MusicSources.currentOffline ? 0.38 : 1
        item: modelData
        itemIndex: index
        count: root.artistTracks.length
        numbered: true
        showCover: true
        showAlbum: true
        badge: modelData?.format ? String(modelData.format).toUpperCase() : ""
        onActivated: MusicPlayer.playCollection(root.artistTracks, index, root.name, "artist", root.artistId)
    }

    header: Column {
        width: root.width
        spacing: MusicStyle.gapSmall

        SourceStateBanner {
            width: parent.width
        }

        MusicArtistHero {
            width: parent.width
            opacity: MusicSources.currentOffline ? 0.38 : 1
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
                label: Translation.tr("Play")
                onClicked: MusicPlayer.playCollection(root.artistTracks, 0, root.name, "artist", root.artistId)
            }
            MusicIconButton {
                visible: root.artistTracks.length > 1
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "shuffle"
                label: Translation.tr("Shuffle")
                onClicked: MusicPlayer.playShuffled(root.artistTracks, root.name, "artist", root.artistId)
            }
            MusicButton {
                visible: root.artistTracks.length > 0
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "queue_music"
                label: Translation.tr("Add to queue")
                onClicked: {
                    for (const t of root.artistTracks) MusicPlayer.enqueue(t, false);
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
            kind: "empty"
            symbol: "person"
            title: Translation.tr("Nothing from this artist yet")
        }
    }

    footer: Column {
        width: root.width
        topPadding: MusicStyle.sectionTop
        visible: root.albums.length > 0
        opacity: MusicSources.currentOffline ? 0.38 : 1
        MusicShelf {
            width: parent.width
            section: ({
                title: Translation.tr("Albums"),
                items: root.albums
            })
        }
    }
}
