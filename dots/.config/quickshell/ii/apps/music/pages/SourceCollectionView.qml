pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.music

// Collection view for Local and Server albums & playlists.
// Supports sourcePlaylist actions: "add", "remove", "delete".
MixCollectionPage {
    id: root
    readonly property string srcId: {
        if (collectionId.startsWith("local:")) return "local";
        if (collectionId.startsWith("jf-")) {
            const idx = collectionId.indexOf(":");
            return idx > 0 ? collectionId.slice(0, idx) : MusicSources.current;
        }
        return MusicSources.current;
    }
    readonly property var allTracks: {
        void MusicCatalogIndex.catalogVersion;
        return MusicCatalogIndex.tracks();
    }

    readonly property var collection: {
        void MusicCatalogIndex.catalogVersion;
        if (album)
            return MusicCatalogIndex.albumById(collectionId, args.title);
        void MusicCatalogIndex.playlistsVersion;
        return MusicCatalogIndex.playlistById(collectionId);
    }
    readonly property bool isM3uPlaylist: !album && (collectionId.startsWith("m3u:") || collectionId.includes(":m3u:") || String(collection?.id || "").startsWith("m3u:"))
    readonly property bool canRemoteMutate: MusicSources.canRemoteMutate(root.srcId)
    readonly property bool isServerOffline: root.srcId.startsWith("jf-") && !root.canRemoteMutate
    readonly property bool canEditPlaylist: !album && !!collection && !isM3uPlaylist && canRemoteMutate && collection.editable !== false && collection.readOnly !== true
    readonly property bool canDeletePlaylist: !album && !!collection && !isM3uPlaylist && canRemoteMutate && collection.readOnly !== true && (collection.canDelete === true || (collection.canDelete !== false && collection.editable !== false))
    readonly property var rawTracks: collection?.tracks || []
    readonly property int totalCount: !album && collection ? Number(collection.totalCount ?? rawTracks.length) : rawTracks.length
    readonly property int unavailableCount: !album && collection ? Number(collection.unavailableCount ?? 0) : 0
    title: collection?.title || args.title || ""
    readonly property string cover: collection?.thumbnail || ""
    readonly property real totalSeconds: rawTracks.reduce((sum, t) => sum + (Number(t.durationSeconds || t.duration || 0)), 0)
    sourceCollection: true
    showRemove: root.canEditPlaylist
    removePending: root.mutating
    onRemoveRequested: track => root.removeTrack(track.videoId, track.entryId || "")
    raw: root.rawTracks.filter(t => MusicSources.isTrackPlayable(t))
    property bool addingSongs: false
    property string addFilter: ""
    property bool mutating: false
    viewExtras: ({ sort: sort })

    readonly property var playableTracks: root.tracks.filter(t => MusicSources.isTrackPlayable(t))
    readonly property bool anyPlayable: root.playableTracks.length > 0

    function playableIndexFor(trackIndex) {
        if (trackIndex < 0 || trackIndex >= root.tracks.length) return -1;
        if (!MusicSources.isTrackPlayable(root.tracks[trackIndex])) return -1;
        let rel = 0;
        for (let i = 0; i < trackIndex; i++) {
            if (MusicSources.isTrackPlayable(root.tracks[i])) rel++;
        }
        return rel;
    }

    tracks: {
        void MusicMix.stateVersion;
        if (root.mixEnabled) {
            // Keep offline entries removable without making them part of a seam.
            return MusicMix.orderedTracks(root.mixPlaylistId, root.raw)
                .concat(rawTracks.filter(t => !MusicSources.isTrackPlayable(t)));
        }
        const list = rawTracks.slice();
        if (sort === "title") list.sort((a, b) => (a.title || "").localeCompare(b.title || ""));
        else if (sort === "artist") list.sort((a, b) => (a.artist || "").localeCompare(b.artist || ""));
        return list;
    }

    readonly property var addCandidates: {
        void MusicCatalogIndex.catalogVersion;
        const existing = Object.create(null);
        for (const t of rawTracks) existing[t.videoId] = true;
        const q = addFilter.trim();
        if (q) return MusicCatalogIndex.searchTracks(q, 20, existing);
        const out = [];
        for (let i = 0; i < allTracks.length && out.length < 20; i++) {
            const t = allTracks[i];
            if (t && !existing[t.videoId]) out.push(t);
        }
        return out;
    }

    function addTrack(videoId) {
        if (!root.canEditPlaylist || root.mutating) return;
        root.mutating = true;
        MusicSources.mutate({
            op: "sourcePlaylist",
            source: root.srcId,
            action: "add",
            playlistId: root.collectionId,
            videoId: videoId
        }, res => {
            root.mutating = false;
            if (!res?.ok)
                MusicStore.toast(res?.error || Translation.tr("Could not add song"), "error", "error", "", null);
        });
    }

    function removeTrack(videoId, entryId) {
        if (!root.canEditPlaylist || root.mutating) return;
        const eid = String(entryId || "");
        if (root.srcId.startsWith("jf-") && !eid) {
            MusicStore.toast(Translation.tr("Playlist out of date; reloading before removing"), "sync", "info", "", null);
            MusicSources.loadCatalog(root.srcId);
            return;
        }
        const payload = {
            op: "sourcePlaylist",
            source: root.srcId,
            action: "remove",
            playlistId: root.collectionId,
            videoId: videoId
        };
        if (eid) payload.entryId = eid;
        root.mutating = true;
        MusicSources.mutate(payload, res => {
            root.mutating = false;
            if (!res?.ok)
                MusicStore.toast(res?.error || Translation.tr("Could not remove song"), "error", "error", "", null);
        });
    }

    function deletePlaylist() {
        if (!root.canDeletePlaylist || root.mutating) return;
        MusicStore.deletePlaylist(root.collectionId, root.title, root.totalCount);
    }

    function openPlaylistMenu(anchor) {
        const items = [];
        if (root.canEditPlaylist) {
            items.push({
                icon: "add",
                label: Translation.tr("Add songs"),
                disabled: root.mutating,
                run: () => root.addingSongs = !root.addingSongs
            });
        }
        if (root.canDeletePlaylist) {
            items.push({
                icon: "delete",
                label: Translation.tr("Delete playlist"),
                danger: true,
                disabled: root.mutating,
                run: () => root.deletePlaylist()
            });
        }
        if (items.length > 0)
            MusicStore.openActions([items], anchor);
    }

    listRows: root.tracks
    onPlayFromIndex: idx => {
        const playIdx = root.playableIndexFor(idx);
        if (playIdx < 0) {
            MusicStore.toast(root.tracks[idx]?.available === false
                ? Translation.tr("This song is not available") : Translation.tr("Unavailable while offline"),
                "cloud_off", "info", "", null);
            return;
        }
        root.playPlayable(playIdx);
    }

    function playPlayable(playIdx: int): void {
        if (root.mixEnabled)
            MusicPlayer.playMixedCollection(root.mixPlaylistId, root.playableTracks, playIdx, root.title, "playlist", null);
        else
            MusicPlayer.playCollection(root.playableTracks, playIdx, root.title, root.album ? "album" : "playlist", root.collectionId);
    }

    header: Column {
        width: root.width
        spacing: MusicStyle.gap
        bottomPadding: MusicStyle.gap

        SourceStateBanner {
            width: parent.width
        }

        MusicHero {
            width: parent.width
            spec: MusicStyle.heroSpec.album
            minHeight: root.album ? MusicStyle.heroSpec.album.min : 0
            caption: root.album ? (root.rawTracks.length === 1 ? Translation.tr("Single") : Translation.tr("Album")) : Translation.tr("Playlist")
            title: root.title
            meta: {
                const parts = [];
                if (root.album && root.collection?.artist) parts.push(root.collection.artist);
                parts.push(root.totalCount === 1 ? Translation.tr("1 song") : Translation.tr("%1 songs").arg(root.totalCount));
                if (root.unavailableCount > 0) {
                    parts.push(root.unavailableCount === 1
                        ? Translation.tr("1 unavailable")
                        : Translation.tr("%1 unavailable").arg(root.unavailableCount));
                }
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
                isEnabled: root.anyPlayable
                label: Translation.tr("Play")
                onClicked: {
                    if (!root.anyPlayable) return;
                    root.playPlayable(0);
                }
            }
            MixPlaylistPill {
                visible: MusicMix.enabled && !root.album && (root.raw.length > 1 || root.mixEnabled)
                checked: root.mixEnabled
                compact: root.width < 680
                onToggled: root.toggleMixState()
            }
            MusicIconButton {
                visible: root.tracks.length > 1
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "shuffle"
                isEnabled: root.playableTracks.length > 1
                label: Translation.tr("Shuffle")
                onClicked: {
                    if (root.playableTracks.length <= 1) return;
                    MusicPlayer.playShuffled(root.playableTracks, root.title, root.album ? "album" : "playlist", root.collectionId);
                }
            }
            MusicButton {
                visible: !root.album && !!root.collection && !root.isM3uPlaylist && root.collection.editable !== false && root.collection.readOnly !== true
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "add"
                isEnabled: root.canEditPlaylist && !root.mutating
                label: Translation.tr("Add songs")
                onClicked: root.addingSongs = !root.addingSongs
            }
            MusicIconButton {
                id: menuBtn
                visible: !root.album && !!root.collection && !root.isM3uPlaylist && root.collection.readOnly !== true && (root.collection.editable !== false || root.collection.canDelete === true)
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "more_vert"
                isEnabled: (root.canEditPlaylist || root.canDeletePlaylist) && !root.mutating
                label: Translation.tr("More actions")
                onClicked: root.openPlaylistMenu(menuBtn)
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
                            isEnabled: root.canEditPlaylist && !root.mutating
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

        MixStatusBanners {
            id: mixBanners
            width: parent.width
            visible: !root.album && (root.mixEnabled || root.mixWantedUnavailable)
            playlistId: root.mixPlaylistId
            tracks: root.raw
            own: root.canEditPlaylist
            mixWanted: root.mixEnabled || root.mixWantedUnavailable
            showDepsCard: !MusicMix.available && (root.mixEnabled || root.mixWantedUnavailable)
            showNeed2: root.mixEnabled && MusicMix.available && root.raw.length < 2
            onMixerReady: root.mixerBecameReady()
            onAddSongsRequested: root.addingSongs = true
        }

        // Mix toolbar (replaced by the 64px analysing banner while analysing)
        MixToolbar {
            width: parent.width
            visible: root.mixEnabled && MusicMix.available && root.raw.length >= 2 && !root.isAnalyzing && !mixBanners.analysisShown
            playlistId: root.mixPlaylistId
            playlistTitle: root.title
            tracks: root.raw
            compact: root.listWidth < 680
        }

        MusicChipRow {
            width: parent.width
            visible: !root.mixEnabled && root.rawTracks.length > 1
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
                && !(root.srcId === MusicSources.current && MusicSources.currentOffline && !MusicSources.hasCatalogCache)
            kind: "empty"
            symbol: root.album ? "album" : "queue_music"
            title: root.album ? Translation.tr("Album not found in current source") : Translation.tr("No songs in this playlist yet")
            actionLabel: root.canEditPlaylist ? Translation.tr("Add songs") : ""
            onAction: root.addingSongs = true
        }
    }

    footer: Item { width: root.width; height: MusicStyle.gapLarge }
}
