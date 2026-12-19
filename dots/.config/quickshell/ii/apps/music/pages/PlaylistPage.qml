pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// 11 Playlist / 12 Álbum (§9.12, §9.13): one component, `album` switches the hero and list.
// Edit actions appear only once playlistPermissions says canEdit (never shown then hidden).
// Sort chips reorder locally what is loaded; removal drops only that occurrence (setVideoId).
MusicPage {
    id: root
    property bool album: false
    readonly property string collectionId: args.id || ""
    readonly property var meta: MusicStore.playlists.find(p => p.playlistId === collectionId) || null
    readonly property string title: query.data?.title || args.title || meta?.title || ""
    property string permission: "unknown"     // unknown | own | readonly
    readonly property bool own: !album && permission === "own"
    property string sort: initialView.sort || "order"
    viewExtras: ({ sort: sort })
    pager: query

    readonly property var raw: query.items
    readonly property var tracks: {
        const list = raw.slice();
        if (sort === "title") list.sort((a, b) => (a.title || "").localeCompare(b.title || ""));
        else if (sort === "artist") list.sort((a, b) => ((a.artists || [])[0] || "").localeCompare((b.artists || [])[0] || ""));
        return list;
    }
    // "Duplicated" on every occurrence after the first.
    readonly property var duplicates: {
        const seen = {}, dup = {};
        raw.forEach((t, i) => {
            if (!t.videoId) return;
            if (seen[t.videoId]) dup[i] = true;
            seen[t.videoId] = true;
        });
        return dup;
    }
    readonly property real totalMs: raw.reduce((sum, t) => sum + (typeof t.duration === "number" ? t.duration * 1000 : 0), 0)
    readonly property var artistNames: album ? ((raw[0]?.artists) || []) : []
    readonly property var artistIds: album ? ((raw[0]?.artistIds) || []) : []
    readonly property string cover: query.data?.thumbnail || meta?.thumbnail || ""
    readonly property string metaLine: {
        const parts = [];
        if (album && artistNames.length) parts.push(artistNames.join(", "));
        if (own) parts.push(Translation.tr("You"));
        if (!query.hasMore && raw.length) parts.push(raw.length === 1 ? Translation.tr("1 song") : Translation.tr("%1 songs").arg(raw.length));
        if (!query.hasMore && totalMs > 0) parts.push(MusicStyle.longDuration(Math.round(totalMs / 1000)));
        return parts.join(" · ");
    }

    MusicQuery {
        id: query
        params: root.collectionId ? (root.album ? { op: "album", browseId: root.collectionId } : { op: "page", playlistId: root.collectionId }) : null
        extract: d => d?.items || d?.tracks || []
    }
    Component.onCompleted: {
        if (album || !collectionId) return;
        if (collectionId === "LM" || collectionId === "SE") {
            permission = "readonly";
            return;
        }
        MusicStore.backend.call({ op: "playlistPermissions", playlistId: collectionId }, result => {
            permission = result.ok ? (result.data?.canEdit ? "own" : "readonly") : "readonly";
        });
    }
    Connections {
        target: MusicStore
        function onPlaylistChanged(id) {
            if (id === root.collectionId) query.load(true);
        }
    }

    function openMore(anchor) {
        const groups = [[
            { icon: "queue_music", label: Translation.tr("Add to queue"), run: () => root.enqueueAll() }
        ]];
        if (root.own) groups.push([
            { icon: "delete", label: Translation.tr("Delete playlist"), danger: true, run: () => MusicStore.deletePlaylist(root.collectionId, root.title, query.hasMore ? 0 : root.raw.length) }
        ]);
        else if (root.album && MusicStore.caps.saveAlbum) groups.push([
            { icon: "library_add", label: Translation.tr("Save to library"), run: () => MusicStore.toggleSaved(root.collectionId) }
        ]);
        if (root.artistIds[0]) groups.push([
            { icon: "person", label: Translation.tr("Go to artist"), run: () => MusicNav.go("artist", { id: root.artistIds[0], title: root.artistNames[0] }) }
        ]);
        MusicStore.openActions(groups, anchor);
    }
    function enqueueAll() {
        for (const t of root.tracks) MusicPlayer.enqueue(t, false);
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
        showCover: !root.album
        showAlbum: !root.album
        showHandle: false
        badge: root.sort === "order" && root.duplicates[index] ? Translation.tr("Duplicated") : ""
        menuContext: root.own ? "playlistOwn" : "track"
        menuExtra: root.own ? { ownPlaylistId: root.collectionId, ownPlaylistTitle: root.title } : null
        onActivated: MusicPlayer.playCollection(root.tracks, index, root.title)
    }

    header: Column {
        width: root.width
        MusicHero {
            id: hero
            width: parent.width
            spec: root.album ? MusicStyle.heroSpec.album : MusicStyle.heroSpec.playlist
            caption: root.album ? (root.raw.length === 1 ? Translation.tr("Single") : Translation.tr("Album"))
                : root.own ? Translation.tr("Playlist · yours") : Translation.tr("Playlist")
            title: root.title
            meta: root.metaLine
            side: root.album ? albumSide : playlistSide
            narrowSide: narrowCover
            MusicButton {
                visible: root.raw.length > 0
                kind: "filled"
                size: MusicStyle.heroActionSize
                symbol: "play_arrow"
                label: Translation.tr("Play")
                onClicked: MusicPlayer.playCollection(root.tracks, 0, root.title)
            }
            MusicButton {
                visible: root.raw.length > 0
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "queue_music"
                label: Translation.tr("Add to queue")
                onClicked: root.enqueueAll()
            }
            MusicButton {
                visible: root.album && MusicStore.caps.saveAlbum
                kind: MusicStore.saved[root.collectionId] === "yes" ? "filled" : "tonal"
                size: MusicStyle.heroActionSize
                symbol: MusicStore.saved[root.collectionId] === "yes" ? "library_add_check" : "library_add"
                busy: MusicStore.saved[root.collectionId] === "pending"
                label: MusicStore.saved[root.collectionId] === "yes" ? Translation.tr("Saved") : Translation.tr("Save to library")
                onClicked: MusicStore.toggleSaved(root.collectionId)
            }
            MusicIconButton {
                visible: root.own
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "playlist_add"
                label: Translation.tr("Add songs")
                onClicked: MusicStore.openSheet("addSongs", { playlistId: root.collectionId, title: root.title })
            }
            MusicIconButton {
                visible: root.own
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "edit"
                label: Translation.tr("Edit")
                onClicked: MusicStore.openSheet("playlistEdit", { playlistId: root.collectionId, title: root.title, cover: root.cover })
            }
            MusicIconButton {
                id: moreButton
                visible: root.album || root.permission !== "unknown"
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "more_vert"
                label: Translation.tr("More options")
                onClicked: root.openMore(moreButton)
            }
        }
        Component {
            id: narrowCover
            MusicCoverComposite {
                size: MusicStyle.heroNarrowCover
                url: root.cover
                urls: root.raw.map(t => t.thumbnail)
            }
        }
        Component {
            id: playlistSide
            RowLayout {
                spacing: MusicStyle.gap
                MusicCoverComposite {
                    Layout.alignment: Qt.AlignTop
                    size: MusicStyle.heroSideCoverPlaylist
                    url: root.cover
                    urls: root.raw.map(t => t.thumbnail)
                }
                Rectangle {
                    visible: root.own
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignBottom
                    implicitHeight: MusicStyle.formRowMinHeight
                    radius: MusicStyle.trackGroupRadius
                    color: MusicStyle.colSurfaceHighest
                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: MusicStyle.gapLarge
                        spacing: MusicStyle.gap
                        MusicIcon {
                            symbol: "lock"
                            size: MusicStyle.iconSmall
                            color: MusicStyle.colOnSurface
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            MusicText {
                                text: Translation.tr("Your playlist")
                                color: MusicStyle.colOnSurface
                                font.pixelSize: MusicStyle.textLabelSize
                                font.weight: MusicStyle.textLabelWeight
                            }
                            MusicText {
                                Layout.fillWidth: true
                                text: Translation.tr("You can edit it")
                                wrapMode: Text.Wrap
                                color: MusicStyle.colSubtext
                                font.pixelSize: MusicStyle.textSmallSize
                            }
                        }
                    }
                }
            }
        }
        Component {
            id: albumSide
            Item {
                implicitHeight: MusicStyle.heroSideCover + MusicStyle.artistChipHeight / 2
                MusicCover {
                    anchors.right: parent.right
                    size: MusicStyle.heroSideCover
                    radius: MusicStyle.bannerRadius
                    url: root.cover
                }
                // Artist chip over the cover's lower-left corner; a link only with an id.
                Rectangle {
                    visible: root.artistNames.length > 0
                    anchors.bottom: parent.bottom
                    x: parent.width - MusicStyle.heroSideCover - MusicStyle.gapHuge
                    width: chipRow.implicitWidth + MusicStyle.gapLarge * 2
                    height: MusicStyle.artistChipHeight
                    radius: height / 2
                    color: chipHover.hovered && root.artistIds[0] ? Qt.darker(MusicStyle.colTertiaryContainer, 1.05) : MusicStyle.colTertiaryContainer
                    HoverHandler {
                        id: chipHover
                        enabled: !!root.artistIds[0]
                        cursorShape: Qt.PointingHandCursor
                    }
                    TapHandler {
                        enabled: !!root.artistIds[0]
                        onTapped: MusicNav.go("artist", { id: root.artistIds[0], title: root.artistNames[0] })
                    }
                    RowLayout {
                        id: chipRow
                        anchors.verticalCenter: parent.verticalCenter
                        x: (MusicStyle.artistChipHeight - MusicStyle.artistChipAvatar) / 2
                        spacing: MusicStyle.gap
                        MusicShapeIcon {
                            size: MusicStyle.artistChipAvatar
                            shape: "Circle"
                            symbol: "person"
                            backgroundColor: MusicStyle.colOnTertiaryContainer
                            iconColor: MusicStyle.colTertiaryContainer
                        }
                        MusicText {
                            text: root.artistNames[0] || ""
                            color: MusicStyle.colOnTertiaryContainer
                            font.pixelSize: MusicStyle.textLabelSize
                            font.weight: MusicStyle.textLabelWeight
                        }
                    }
                }
            }
        }
        RowLayout {
            width: parent.width
            visible: !root.album && query.ok && root.raw.length > 1
            spacing: MusicStyle.gap
            MusicChipRow {
                items: [
                    { id: "order", label: Translation.tr("Playlist order") },
                    { id: "title", label: Translation.tr("Title") },
                    { id: "artist", label: Translation.tr("Artist") }
                ]
                selectedId: root.sort
                onSelected: id => root.sort = id
            }
            Item { Layout.fillWidth: true }
            MusicText {
                visible: root.sort !== "order" && query.hasMore
                text: Translation.tr("Sorting what is already loaded")
                color: MusicStyle.colSubtext
                font.pixelSize: MusicStyle.textSmallSize
            }
        }
        Item { width: 1; height: MusicStyle.gap }
        MusicTrackHeader {
            width: parent.width
            visible: query.ok && root.raw.length > 0
            numbered: true
            showCover: !root.album
            showAlbum: !root.album
        }
        MusicQueryState {
            width: parent.width
            query: query
            emptySymbol: root.own ? "playlist_add" : "queue_music"
            emptyTitle: root.own ? Translation.tr("This playlist is empty") : Translation.tr("Nothing here yet")
            emptyAction: root.own ? Translation.tr("Add songs") : ""
            onEmptyActivated: MusicStore.openSheet("addSongs", { playlistId: root.collectionId, title: root.title })
        }
    }
    footer: Column {
        width: root.width
        MusicListFooter {
            width: parent.width
            query: query
            endText: root.album ? "" : Translation.tr("End of the playlist")
            visible: !root.album || state !== "end"
        }
        Loader {
            width: parent.width
            active: root.own && !query.hasMore && root.raw.length > 0
            sourceComponent: MusicPlaylistSuggestions {
                playlistId: root.collectionId
                playlistTitle: root.title
                seed: root.raw[0]
                exclude: root.raw.map(t => t.videoId)
            }
        }
    }
}
