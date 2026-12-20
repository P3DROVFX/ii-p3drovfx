pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.music
import "SourceHelpers.js" as SH

// Collection view for Local and Server albums & playlists.
// Supports sourcePlaylist actions: "add", "remove", "delete".
MusicPage {
    id: root
    property bool album: false
    readonly property string collectionId: args.id || ""
    readonly property string srcId: {
        if (collectionId.startsWith("local:")) return "local";
        if (collectionId.startsWith("jf-")) {
            const idx = collectionId.indexOf(":");
            return idx > 0 ? collectionId.slice(0, idx) : MusicSources.current;
        }
        return MusicSources.current;
    }
    readonly property var allTracks: SH.normalizeTracks(MusicSources.tracks, srcId)
    readonly property var allAlbums: SH.albumsFromTracks(allTracks, srcId)
    readonly property var allPlaylists: SH.playlistsFromSource(MusicSources.playlists, MusicSources.tracksById)

    readonly property var collection: {
        if (album) {
            if (collectionId)
                return allAlbums.find(a => a.id === collectionId) || null;
            const t = String(args.title || "").trim();
            return t ? (allAlbums.find(a => a.title === t) || null) : null;
        }
        return allPlaylists.find(p => p.id === collectionId || p.playlistId === collectionId) || null;
    }
    readonly property bool isM3uPlaylist: !album && (collectionId.startsWith("m3u:") || collectionId.includes(":m3u:") || String(collection?.id || "").startsWith("m3u:"))
    readonly property bool canEditPlaylist: !album && !isM3uPlaylist && collection?.editable !== false && collection?.readOnly !== true
    readonly property var rawTracks: collection?.tracks || []
    readonly property string title: collection?.title || args.title || ""
    readonly property string cover: collection?.thumbnail || ""
    readonly property real totalSeconds: rawTracks.reduce((sum, t) => sum + (Number(t.durationSeconds || t.duration || 0)), 0)
    property string sort: initialView.sort || "order"
    property bool addingSongs: false
    property string addFilter: ""
    viewExtras: ({ sort: sort })

    readonly property var tracks: {
        const list = rawTracks.slice();
        if (sort === "title") list.sort((a, b) => (a.title || "").localeCompare(b.title || ""));
        else if (sort === "artist") list.sort((a, b) => (a.artist || "").localeCompare(b.artist || ""));
        return list;
    }

    readonly property var addCandidates: {
        const existing = {};
        for (const t of rawTracks) existing[t.videoId] = true;
        const q = addFilter.trim().toLowerCase();
        return allTracks.filter(t => {
            if (existing[t.videoId]) return false;
            if (!q) return true;
            return t.title.toLowerCase().includes(q) || t.artist.toLowerCase().includes(q) || t.album.toLowerCase().includes(q);
        }).slice(0, 20);
    }

    function addTrack(videoId) {
        if (!root.canEditPlaylist) return;
        MusicSources.mutate({
            op: "sourcePlaylist",
            source: root.srcId,
            action: "add",
            playlistId: root.collectionId,
            videoId: videoId
        }, res => {
            if (!res?.ok)
                MusicStore.toast(res?.error || Translation.tr("Could not add song"), "error", "error", "", null);
        });
    }

    function removeTrack(videoId) {
        if (!root.canEditPlaylist) return;
        MusicSources.mutate({
            op: "sourcePlaylist",
            source: root.srcId,
            action: "remove",
            playlistId: root.collectionId,
            videoId: videoId
        }, res => {
            if (!res?.ok)
                MusicStore.toast(res?.error || Translation.tr("Could not remove song"), "error", "error", "", null);
        });
    }

    function deletePlaylist() {
        if (!root.canEditPlaylist) return;
        MusicSources.mutate({
            op: "sourcePlaylist",
            source: root.srcId,
            action: "delete",
            playlistId: root.collectionId
        }, res => {
            if (res?.ok) {
                MusicStore.toast(Translation.tr("Playlist deleted"), "delete", "info", "", null);
                if (MusicNav.canGoBack) MusicNav.back();
                else MusicNav.go("library", { tab: "playlists" });
            } else {
                MusicStore.toast(res?.error || Translation.tr("Could not delete playlist"), "error", "error", "", null);
            }
        });
    }

    model: root.tracks
    delegate: RowLayout {
        id: rowWrap
        required property var modelData
        required property int index
        width: root.width
        spacing: MusicStyle.gapTiny
        opacity: MusicSources.currentOffline ? 0.38 : 1

        MusicTrackRow {
            Layout.fillWidth: true
            item: rowWrap.modelData
            itemIndex: rowWrap.index
            count: root.tracks.length
            numbered: true
            showCover: !root.album
            showAlbum: !root.album
            badge: rowWrap.modelData?.format ? String(rowWrap.modelData.format).toUpperCase() : ""
            onActivated: MusicPlayer.playCollection(root.tracks, rowWrap.index, root.title, root.album ? "album" : "playlist", root.collectionId)
        }

        MusicIconButton {
            visible: root.canEditPlaylist
            symbol: "remove_circle_outline"
            label: Translation.tr("Remove from playlist")
            kind: "layer"
            size: MusicStyle.iconButtonSmall
            onClicked: root.removeTrack(rowWrap.modelData.videoId)
        }
    }

    header: Column {
        width: root.width
        spacing: MusicStyle.gapSmall

        SourceStateBanner {
            width: parent.width
        }

        MusicHero {
            width: parent.width
            opacity: MusicSources.currentOffline ? 0.38 : 1
            spec: MusicStyle.heroSpec.album
            caption: root.album ? (root.rawTracks.length === 1 ? Translation.tr("Single") : Translation.tr("Album")) : Translation.tr("Playlist")
            title: root.title
            meta: {
                const parts = [];
                if (root.album && root.collection?.artist) parts.push(root.collection.artist);
                parts.push(root.rawTracks.length === 1 ? Translation.tr("1 song") : Translation.tr("%1 songs").arg(root.rawTracks.length));
                if (root.totalSeconds > 0) parts.push(MusicStyle.longDuration(Math.round(root.totalSeconds)));
                return parts.join(" · ");
            }
            side: Item {
                implicitHeight: 200
                MusicCover {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    size: 196
                    radius: MusicStyle.bannerRadius
                    url: root.cover
                }
            }
            MusicButton {
                visible: root.tracks.length > 0
                kind: "filled"
                size: MusicStyle.heroActionSize
                symbol: "play_arrow"
                fillIcon: true
                label: Translation.tr("Play")
                onClicked: MusicPlayer.playCollection(root.tracks, 0, root.title, root.album ? "album" : "playlist", root.collectionId)
            }
            MusicIconButton {
                visible: root.tracks.length > 1
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "shuffle"
                label: Translation.tr("Shuffle")
                onClicked: MusicPlayer.playShuffled(root.tracks, root.title, root.album ? "album" : "playlist", root.collectionId)
            }
            MusicButton {
                visible: root.canEditPlaylist
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "add"
                label: Translation.tr("Add songs")
                onClicked: root.addingSongs = !root.addingSongs
            }
            MusicIconButton {
                visible: root.canEditPlaylist
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "delete"
                label: Translation.tr("Delete playlist")
                onClicked: root.deletePlaylist()
            }
        }

        // Inline add-songs picker for source playlists
        Rectangle {
            width: parent.width
            visible: root.canEditPlaylist && root.addingSongs
            radius: MusicStyle.bannerRadius
            color: MusicStyle.colLayer1
            implicitHeight: addCol.implicitHeight + MusicStyle.gap * 2
            ColumnLayout {
                id: addCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: MusicStyle.gap
                spacing: MusicStyle.gapSmall
                RowLayout {
                    Layout.fillWidth: true
                    spacing: MusicStyle.gapSmall
                    MusicField {
                        Layout.fillWidth: true
                        placeholder: Translation.tr("Filter songs to add")
                        text: root.addFilter
                        onTextChanged: root.addFilter = text
                    }
                    MusicButton {
                        kind: "text"
                        label: Translation.tr("Done")
                        onClicked: {
                            root.addingSongs = false;
                            root.addFilter = "";
                        }
                    }
                }
                Repeater {
                    model: root.addCandidates
                    RowLayout {
                        id: candRow
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: MusicStyle.gapSmall
                        MusicCover {
                            size: 36
                            radius: MusicStyle.quickRowCoverRadius
                            url: candRow.modelData.thumbnail || ""
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            MusicText {
                                Layout.fillWidth: true
                                text: candRow.modelData.title
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                font.pixelSize: MusicStyle.textSmallSize
                                font.weight: MusicStyle.textLabelWeight
                            }
                            MusicText {
                                Layout.fillWidth: true
                                text: [candRow.modelData.artist, candRow.modelData.album].filter(Boolean).join(" · ")
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                color: MusicStyle.colSubtext
                                font.pixelSize: MusicStyle.textCaptionSize
                            }
                        }
                        MusicIconButton {
                            symbol: "add"
                            label: Translation.tr("Add")
                            kind: "tonal"
                            size: MusicStyle.iconButtonSmall
                            onClicked: root.addTrack(candRow.modelData.videoId)
                        }
                    }
                }
                MusicText {
                    visible: root.addCandidates.length === 0
                    text: Translation.tr("No matching songs available to add")
                    color: MusicStyle.colSubtext
                    font.pixelSize: MusicStyle.textSmallSize
                }
            }
        }

        MusicChipRow {
            width: parent.width
            visible: root.rawTracks.length > 1
            items: [
                { id: "order", label: Translation.tr("Default order") },
                { id: "title", label: Translation.tr("Title") },
                { id: "artist", label: Translation.tr("Artist") }
            ]
            selectedId: root.sort
            onSelected: id => root.sort = id
        }

        MusicEmptyState {
            width: parent.width
            visible: !MusicSources.loading && root.rawTracks.length === 0
            kind: "empty"
            symbol: root.album ? "album" : "queue_music"
            title: root.album ? Translation.tr("Album not found in current source") : Translation.tr("No songs in this playlist yet")
            actionLabel: root.canEditPlaylist ? Translation.tr("Add songs") : ""
            onAction: root.addingSongs = true
        }
    }

    footer: Item { width: root.width; height: MusicStyle.gapLarge }
}
