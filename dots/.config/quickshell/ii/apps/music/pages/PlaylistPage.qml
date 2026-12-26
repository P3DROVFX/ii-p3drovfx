pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.music
import "../MusicMixLogic.js" as MixLogic

// 11 Playlist / 12 Álbum (§9.12, §9.13): one component, `album` switches the hero and list.
// Edit actions appear only once playlistPermissions says canEdit (never shown then hidden).
// Sort chips reorder locally what is loaded; removal drops only that occurrence (setVideoId).
MusicPage {
    id: root
    property bool album: false
    readonly property string collectionId: args.id || ""
    readonly property var meta: MusicStore.playlists.find(p => (p.id || p.playlistId) === collectionId) || null
    readonly property string title: query.data?.title || args.title || meta?.title || ""
    property string permission: "unknown"     // unknown | own | readonly
    readonly property bool own: !album && permission === "own"
    readonly property bool canSavePlaylist: !album && permission === "readonly"
        && MusicStore.signedIn && MusicStore.isSaveablePlaylist(collectionId)
    readonly property string playlistSaveState: MusicStore.playlistSavedState(collectionId)
    readonly property bool playlistSaved: playlistSaveState === "yes"
    readonly property bool playlistSavePending: playlistSaveState === "pending"
    // Wide windows: the collection's identity lives in a fixed sidebar (never scrolls, never
    // clips: the cover gives way first, then the description) and the songs scroll beside it.
    readonly property bool sideLayout: width >= MusicStyle.collectionSideMin
    readonly property real sideWidth: Math.round(Math.max(MusicStyle.collectionSideWidthMin, Math.min(MusicStyle.collectionSideWidthMax, width * MusicStyle.collectionSideRatio)))
    readonly property real listWidth: width - leftMargin
    leftMargin: sideLayout ? sideWidth + MusicStyle.paneGap : 0
    readonly property string yearText: String(query.data?.year || "")
    readonly property bool anyExplicit: raw.some(t => t?.explicit === true)
    readonly property string description: String(query.data?.description || "").replace(/\s+/g, " ").trim()
    readonly property string kindLine: [root.album ? (root.raw.length === 1 ? Translation.tr("Single") : Translation.tr("Album"))
        : root.own ? Translation.tr("Playlist · yours") : Translation.tr("Playlist"), root.yearText].filter(Boolean).join(" • ")
    readonly property string countLine: {
        const n = query.data?.trackCount || (!query.hasMore ? raw.length : 0);
        const parts = [];
        if (n) parts.push(n === 1 ? Translation.tr("1 song") : Translation.tr("%1 songs").arg(n));
        if (!query.hasMore && totalMs > 0) parts.push(MusicStyle.longDuration(Math.round(totalMs / 1000)));
        return parts.join(" • ");
    }
    property string sort: initialView.sort || "order"
    viewExtras: ({ sort: sort })
    pager: query
    MusicLoadAll { query: query; active: root.sort !== "order" }

    readonly property var raw: query.items
    readonly property string mixPlaylistId: !root.album ? (root.collectionId || "") : ""
    readonly property bool mixEnabled: root.mixPlaylistId.length > 0 && MusicMix.isMixEnabled(root.mixPlaylistId)
    onMixPlaylistIdChanged: if (root.mixPlaylistId) MusicMix.ensurePlaylistLoaded(root.mixPlaylistId, root.raw)
    onRawChanged: if (root.mixPlaylistId && root.raw.length > 0) MusicMix.ensurePlaylistLoaded(root.mixPlaylistId, root.raw)
    function playFromIndex(idx: int): void {
        if (root.mixEnabled)
            MusicPlayer.playMixedCollection(root.mixPlaylistId, root.tracks, idx, root.title, "playlist", root.playContinuation());
        else
            MusicPlayer.playCollection(root.tracks, idx, root.title, root.album ? "album" : "playlist", root.collectionId, root.playContinuation());
    }
    readonly property var tracks: {
        void MusicMix.stateVersion;
        const base = (!root.album && root.sort === "order" && root.mixEnabled)
            ? MusicMix.orderedTracks(root.mixPlaylistId, raw)
            : raw.slice();
        const list = base.slice();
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
    readonly property bool hasAlbumArtists: album && (query.data?.artists?.length || 0) > 0
    readonly property var artistNames: album ? (hasAlbumArtists ? query.data.artists : (raw[0]?.artists || [])) : []
    readonly property var artistIds: album ? (hasAlbumArtists ? (query.data?.artistIds || []) : (raw[0]?.artistIds || [])) : []
    readonly property var heroMetaArtists: album ? MusicNav.artistsOf({ artists: artistNames, artistIds: artistIds }) : []
    readonly property string cover: query.data?.thumbnail || meta?.coverUrl || meta?.thumbnail || ""
    readonly property string metaLine: {
        const parts = [];
        if (own) parts.push(Translation.tr("You"));
        if (!query.hasMore && raw.length) parts.push(raw.length === 1 ? Translation.tr("1 song") : Translation.tr("%1 songs").arg(raw.length));
        if (!query.hasMore && totalMs > 0) parts.push(MusicStyle.longDuration(Math.round(totalMs / 1000)));
        return parts.join(" · ");
    }

    function hydrateAlbumSaved() {
        if (!root.album || !root.collectionId) return;
        if (typeof query.data?.liked !== "boolean") return;
        const cur = MusicStore.saved[root.collectionId];
        if (!cur || cur === "unknown")
            MusicStore.setMap("saved", root.collectionId, query.data.liked ? "yes" : "no");
    }

    MusicQuery {
        id: query
        params: root.collectionId ? (root.album ? { op: "album", browseId: root.collectionId } : { op: "page", playlistId: root.collectionId }) : null
        extract: d => (d?.tracks?.length ? d.tracks : d?.items?.length ? d.items : [])
    }
    Component.onCompleted: {
        hydrateAlbumSaved();
        if (album || !collectionId) return;
        if (!MusicStore.isSaveablePlaylist(collectionId)) {
            permission = "readonly";
            return;
        }
        MusicStore.backend.call({ op: "playlistPermissions", playlistId: collectionId }, result => {
            permission = result.ok ? (result.data?.canEdit ? "own" : "readonly") : "readonly";
        });
    }
    Connections {
        target: query
        function onDataChanged() {
            root.hydrateAlbumSaved();
        }
    }
    Connections {
        target: MusicStore
        function onPlaylistChanged(id) {
            if (id === root.collectionId) query.load(true);
        }
    }

    function playContinuation() {
        return !root.album ? { query: query } : null;
    }
    function openMore(anchor) {
        const groups = [[
            { icon: "queue_music", label: Translation.tr("Add to queue"), run: () => root.enqueueAll() }
        ]];
        if (root.raw.length > 1 && MusicStore.caps.shuffle) groups[0].push(
            { icon: "shuffle", label: Translation.tr("Shuffle"), run: () => MusicPlayer.playShuffled(root.tracks, root.title, root.album ? "album" : "playlist", root.collectionId, root.playContinuation()) }
        );
        if (root.own) groups.push([
            { icon: "delete", label: Translation.tr("Delete playlist"), danger: true, run: () => MusicStore.deletePlaylist(root.collectionId, root.title, query.hasMore ? 0 : root.raw.length) }
        ]);
        else if (root.album && MusicStore.caps.saveAlbum) groups.push([
            {
                icon: MusicStore.saved[root.collectionId] === "yes" ? "library_add_check" : "library_add",
                label: MusicStore.saved[root.collectionId] === "yes" ? Translation.tr("Saved") : Translation.tr("Save to library"),
                run: () => MusicStore.toggleSaved(root.collectionId)
            }
        ]);
        else if (root.canSavePlaylist) groups.push([
            {
                icon: root.playlistSaved ? "library_add_check" : "library_add",
                label: root.playlistSaved ? Translation.tr("Remove from library") : Translation.tr("Save to library"),
                run: () => MusicStore.toggleSavedPlaylist(root.collectionId)
            }
        ]);
        if (root.artistNames[0]) groups.push([
            { icon: "person", label: Translation.tr("Go to artist"), run: () => MusicNav.openArtist(root.artistNames[0], root.artistIds[0]) }
        ]);
        MusicStore.openActions(groups, anchor);
    }
    function enqueueAll() {
        MusicPlayer.enqueueMany(root.tracks, false);
    }

    listRows: query.ok ? root.tracks : []
    delegate: Column {
        id: rowWrap
        readonly property var modelData: root.rowData[index] ?? ({})
        readonly property var nextTrack: (index + 1 < root.tracks.length) ? root.tracks[index + 1] : null
        readonly property var mixAnalysis: {
            void MusicMix.analysis.analysisVersion;
            return (root.mixEnabled && modelData?.videoId) ? MusicMix.analysis.analysisOf(modelData.videoId) : null;
        }
        required property int index
        width: root.listWidth
        spacing: 0

        MusicTrackRow {
            width: parent.width
            item: rowWrap.modelData
            itemIndex: rowWrap.index
            count: root.tracks.length
            numbered: true
            showCover: !root.album
            showAlbum: !root.album
            mixMode: root.mixEnabled
            mixBpm: MixLogic.formatBpm(rowWrap.mixAnalysis?.bpm)
            mixCamelot: rowWrap.mixAnalysis?.camelot || ""
            badge: root.sort === "order" && root.duplicates[rowWrap.index] ? Translation.tr("Duplicated") : ""
            menuContext: root.own ? "playlistOwn" : "track"
            menuExtra: root.own ? { ownPlaylistId: root.collectionId, ownPlaylistTitle: root.title } : null
            onActivated: root.playFromIndex(rowWrap.index)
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

    // Fixed sidebar: parented to the view itself (not its content item), so it stays put.
    Loader {
        parent: root
        active: root.sideLayout
        x: 0
        y: 0
        width: root.sideWidth
        height: root.height - root.bottomMargin + MusicStyle.listRowGap
        sourceComponent: collectionSide
    }
    Component {
        id: collectionSide
        Rectangle {
            id: side
            radius: MusicStyle.radiusHuge
            color: MusicStyle.colLayer1
            readonly property real pad: MusicStyle.collectionSidePad
            readonly property real innerW: width - pad * 2
            // Height left for the cover once the text is laid out; the description goes
            // first when the cover would drop under its minimum. Implicit heights only, so
            // hiding the description does not feed back into the decision.
            readonly property real fixedH: head.implicitHeight + actionsRow.implicitHeight + actionsRow.Layout.topMargin + MusicStyle.gapLarge * 2
            readonly property real descH: desc.implicitHeight + MusicStyle.gapSmall
            readonly property bool descFits: root.description.length > 0
                && height - pad * 2 - fixedH - descH >= MusicStyle.collectionCoverMin
            readonly property real coverRoom: height - pad * 2 - fixedH - (descFits ? descH : 0)
            readonly property real coverSize: Math.max(0, Math.min(innerW, coverRoom))

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: side.pad
                spacing: MusicStyle.gapLarge
                MusicCoverComposite {
                    visible: side.coverSize >= MusicStyle.collectionCoverHide
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: side.coverSize
                    Layout.preferredHeight: side.coverSize
                    size: side.coverSize
                    radius: MusicStyle.radiusLarge
                    url: root.cover
                    urls: root.album ? [] : root.raw.map(t => t.thumbnail)
                }
                ColumnLayout {
                    id: head
                    Layout.fillWidth: true
                    Layout.fillHeight: false
                    spacing: MusicStyle.gapSmall
                    // Artist chip (album) – photo-less avatar plus name.
                    AbstractButton {
                        id: chip
                        visible: root.artistNames.length > 0
                        Layout.maximumWidth: side.innerW
                        implicitHeight: MusicStyle.collectionChipHeight
                        implicitWidth: chipRow.implicitWidth + MusicStyle.gapLarge + (MusicStyle.collectionChipHeight - MusicStyle.collectionChipAvatar) / 2
                        hoverEnabled: true
                        onClicked: MusicNav.openArtist(root.artistNames[0], root.artistIds[0])
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        background: Rectangle {
                            radius: height / 2
                            color: chip.down ? MusicStyle.colSecondaryContainerActive
                                : chip.hovered || chip.visualFocus ? MusicStyle.colSecondaryContainerHover : MusicStyle.colSecondaryContainer
                            Behavior on color {
                                enabled: MusicStyle.animate
                                ColorAnimation { duration: MusicStyle.motionFast.duration }
                            }
                            MusicFocusRing {
                                active: chip.visualFocus
                                radiusValue: parent.radius
                            }
                        }
                        contentItem: Item {
                            RowLayout {
                                id: chipRow
                                anchors.verticalCenter: parent.verticalCenter
                                x: (MusicStyle.collectionChipHeight - MusicStyle.collectionChipAvatar) / 2
                                width: Math.min(implicitWidth, chip.width - x - MusicStyle.gapLarge)
                                spacing: MusicStyle.gapSmall
                                MusicShapeIcon {
                                    size: MusicStyle.collectionChipAvatar
                                    shape: "Circle"
                                    symbol: "person"
                                    backgroundColor: MusicStyle.colOnSecondaryContainer
                                    iconColor: MusicStyle.colSecondaryContainer
                                }
                                MusicText {
                                    Layout.fillWidth: true
                                    text: root.artistNames.join(", ")
                                    elide: Text.ElideRight
                                    color: MusicStyle.colOnSecondaryContainer
                                    font.pixelSize: MusicStyle.textLabelSize
                                    font.weight: MusicStyle.textLabelWeight
                                }
                            }
                        }
                    }
                    MusicText {
                        Layout.fillWidth: true
                        text: root.title
                        textFormat: Text.PlainText
                        wrapMode: Text.WordWrap
                        maximumLineCount: 3
                        elide: Text.ElideRight
                        axes: MusicStyle.axesDisplay
                        color: MusicStyle.colOnSurface
                        // Long titles step down instead of fitting (fit keeps the tall box).
                        font.pixelSize: root.title.length > MusicStyle.collectionTitleLong ? MusicStyle.collectionTitleMin : MusicStyle.collectionTitleSize
                        lineHeightMode: Text.ProportionalHeight
                        lineHeight: MusicStyle.collectionTitleLine
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: MusicStyle.gapTiny + 2
                        MusicBadge {
                            visible: root.anyExplicit
                            variant: "explicit"
                            text: "E"
                        }
                        MusicText {
                            Layout.fillWidth: true
                            text: root.kindLine
                            elide: Text.ElideRight
                            axes: MusicStyle.axesRowTitle
                            color: MusicStyle.colOnSurface
                            font.pixelSize: MusicStyle.textBodySize
                        }
                    }
                    MusicText {
                        Layout.fillWidth: true
                        Layout.topMargin: -MusicStyle.gapTiny
                        visible: text.length > 0
                        text: root.countLine
                        elide: Text.ElideRight
                        color: MusicStyle.colSubtext
                        font.pixelSize: MusicStyle.textSmallSize
                        font.weight: MusicStyle.listSubtitleWeight
                    }
                }
                MusicText {
                        id: desc
                        Layout.fillWidth: true
                        Layout.topMargin: -MusicStyle.gapSmall
                        visible: side.descFits
                        text: root.description
                        wrapMode: Text.WordWrap
                        maximumLineCount: 3
                        elide: Text.ElideRight
                        color: MusicStyle.colSubtext
                        font.pixelSize: MusicStyle.textSmallSize
                    }
                // Actions: the big play circle leads; the rest are tonal circles.
                RowLayout {
                        id: actionsRow
                        Layout.fillWidth: true
                        Layout.topMargin: 0
                        spacing: MusicStyle.gapSmall
                        MusicIconButton {
                            visible: root.raw.length > 0
                            kind: "filled"
                            size: MusicStyle.collectionPlaySize
                            iconPx: MusicStyle.iconXL
                            symbol: "play_arrow"
                            label: Translation.tr("Play")
                            onClicked: root.playFromIndex(0)
                        }
                        MusicIconButton {
                            visible: !root.album && root.raw.length > 1
                            kind: root.mixEnabled ? "filled" : "tonal"
                            size: MusicStyle.collectionActionSize
                            symbol: "graphic_eq"
                            label: root.mixEnabled ? Translation.tr("Mix activo") : Translation.tr("Mixear")
                            onClicked: MusicMix.toggleMix(root.mixPlaylistId, root.raw)
                        }
                        MusicIconButton {
                            visible: root.raw.length > 1 && MusicStore.caps.shuffle
                            kind: "tonal"
                            size: MusicStyle.collectionActionSize
                            symbol: "shuffle"
                            label: Translation.tr("Shuffle")
                            onClicked: MusicPlayer.playShuffled(root.tracks, root.title, root.album ? "album" : "playlist", root.collectionId, root.playContinuation())
                        }
                        MusicIconButton {
                            visible: root.album && MusicStore.caps.saveAlbum
                            kind: MusicStore.saved[root.collectionId] === "yes" ? "filled" : "tonal"
                            size: MusicStyle.collectionActionSize
                            symbol: MusicStore.saved[root.collectionId] === "yes" ? "library_add_check" : "library_add"
                            busy: MusicStore.saved[root.collectionId] === "pending"
                            label: MusicStore.saved[root.collectionId] === "yes" ? Translation.tr("Saved") : Translation.tr("Save to library")
                            onClicked: MusicStore.toggleSaved(root.collectionId)
                        }
                        MusicIconButton {
                            visible: root.canSavePlaylist
                            kind: root.playlistSaved ? "filled" : "tonal"
                            size: MusicStyle.collectionActionSize
                            symbol: root.playlistSaved ? "library_add_check" : "library_add"
                            busy: root.playlistSavePending
                            label: root.playlistSaved ? Translation.tr("Saved") : Translation.tr("Save to library")
                            onClicked: MusicStore.toggleSavedPlaylist(root.collectionId)
                        }
                        MusicIconButton {
                            visible: root.own
                            kind: "tonal"
                            size: MusicStyle.collectionActionSize
                            symbol: "playlist_add"
                            label: Translation.tr("Add songs")
                            onClicked: MusicStore.openSheet("addSongs", { playlistId: root.collectionId, title: root.title })
                        }
                        MusicIconButton {
                            visible: root.own
                            kind: "tonal"
                            size: MusicStyle.collectionActionSize
                            symbol: "edit"
                            label: Translation.tr("Edit")
                            onClicked: MusicStore.openSheet("playlistEdit", { playlistId: root.collectionId, title: root.title, cover: root.cover })
                        }
                        MusicIconButton {
                            id: sideMore
                            visible: root.album || root.permission !== "unknown"
                            kind: "tonal"
                            size: MusicStyle.collectionActionSize
                            symbol: "more_vert"
                            label: Translation.tr("More options")
                            onClicked: root.openMore(sideMore)
                        }
                }
                Item { Layout.fillHeight: true }
            }
        }
    }

    header: Column {
        width: root.listWidth
        MusicHero {
            id: hero
            visible: !root.sideLayout
            width: parent.width
            spec: root.album ? MusicStyle.heroSpec.album : MusicStyle.heroSpec.playlist
            caption: root.album ? (root.raw.length === 1 ? Translation.tr("Single") : Translation.tr("Album"))
                : root.own ? Translation.tr("Playlist · yours") : Translation.tr("Playlist")
            title: root.title
            metaArtists: root.heroMetaArtists
            meta: root.metaLine
            side: root.album ? albumSide : playlistSide
            narrowSide: narrowCover
            MusicButton {
                visible: root.raw.length > 0
                kind: "filled"
                size: MusicStyle.heroActionSize
                symbol: "play_arrow"
                label: Translation.tr("Play")
                onClicked: root.playFromIndex(0)
            }
            MusicButton {
                visible: !hero.narrow && root.album && root.raw.length > 1 && MusicStore.caps.shuffle
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "shuffle"
                label: Translation.tr("Shuffle")
                onClicked: MusicPlayer.playShuffled(root.tracks, root.title, root.album ? "album" : "playlist", root.collectionId, root.playContinuation())
            }
            MusicIconButton {
                visible: (hero.narrow || !root.album) && root.raw.length > 1 && MusicStore.caps.shuffle
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "shuffle"
                label: Translation.tr("Shuffle")
                onClicked: MusicPlayer.playShuffled(root.tracks, root.title, root.album ? "album" : "playlist", root.collectionId, root.playContinuation())
            }
            MusicButton {
                visible: !hero.narrow && root.raw.length > 0 && !root.album
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "queue_music"
                label: Translation.tr("Add to queue")
                onClicked: root.enqueueAll()
            }
            MusicIconButton {
                visible: hero.narrow && root.raw.length > 0 && !root.album
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "queue_music"
                label: Translation.tr("Add to queue")
                onClicked: root.enqueueAll()
            }
            MusicButton {
                visible: !hero.narrow && root.album && MusicStore.caps.saveAlbum
                kind: MusicStore.saved[root.collectionId] === "yes" ? "filled" : "tonal"
                size: MusicStyle.heroActionSize
                symbol: MusicStore.saved[root.collectionId] === "yes" ? "library_add_check" : "library_add"
                busy: MusicStore.saved[root.collectionId] === "pending"
                label: MusicStore.saved[root.collectionId] === "yes" ? Translation.tr("Saved") : Translation.tr("Save to library")
                onClicked: MusicStore.toggleSaved(root.collectionId)
            }
            MusicIconButton {
                visible: hero.narrow && root.album && MusicStore.caps.saveAlbum
                kind: MusicStore.saved[root.collectionId] === "yes" ? "filled" : "tonal"
                size: MusicStyle.heroActionSize
                symbol: MusicStore.saved[root.collectionId] === "yes" ? "library_add_check" : "library_add"
                busy: MusicStore.saved[root.collectionId] === "pending"
                label: MusicStore.saved[root.collectionId] === "yes" ? Translation.tr("Saved") : Translation.tr("Save to library")
                onClicked: MusicStore.toggleSaved(root.collectionId)
            }
            MusicButton {
                visible: !hero.narrow && root.canSavePlaylist
                kind: root.playlistSaved ? "filled" : "tonal"
                size: MusicStyle.heroActionSize
                symbol: root.playlistSaved ? "library_add_check" : "library_add"
                busy: root.playlistSavePending
                label: root.playlistSaved ? Translation.tr("Saved") : Translation.tr("Save to library")
                onClicked: MusicStore.toggleSavedPlaylist(root.collectionId)
            }
            MusicIconButton {
                visible: hero.narrow && root.canSavePlaylist
                kind: root.playlistSaved ? "filled" : "tonal"
                size: MusicStyle.heroActionSize
                symbol: root.playlistSaved ? "library_add_check" : "library_add"
                busy: root.playlistSavePending
                label: root.playlistSaved ? Translation.tr("Saved") : Translation.tr("Save to library")
                onClicked: MusicStore.toggleSavedPlaylist(root.collectionId)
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
                // Artist chip over the cover's lower-left corner.
                AbstractButton {
                    id: albumArtistChip
                    visible: root.artistNames.length > 0
                    anchors.bottom: parent.bottom
                    x: parent.width - MusicStyle.heroSideCover - MusicStyle.gapHuge
                    width: chipRow.implicitWidth + MusicStyle.gapLarge * 2
                    height: MusicStyle.artistChipHeight
                    padding: 0
                    hoverEnabled: true
                    Accessible.role: Accessible.Link
                    Accessible.name: root.artistNames[0] || ""
                    onClicked: MusicNav.openArtist(root.artistNames[0], root.artistIds[0])
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    background: Rectangle {
                        radius: height / 2
                        color: albumArtistChip.down ? MusicStyle.colTertiaryContainerActive
                            : albumArtistChip.hovered || albumArtistChip.visualFocus ? MusicStyle.colTertiaryContainerHover
                            : MusicStyle.colTertiaryContainer
                        Behavior on color {
                            enabled: MusicStyle.animate
                            ColorAnimation { duration: MusicStyle.motionFast.duration }
                        }
                        MusicFocusRing {
                            active: albumArtistChip.visualFocus
                            radiusValue: parent.radius
                        }
                    }
                    contentItem: Item {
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
                text: Translation.tr("Loading the rest…")
                color: MusicStyle.colSubtext
                font.pixelSize: MusicStyle.textSmallSize
            }
        }
        Item { width: 1; height: MusicStyle.gapSmall }
        MusicMixBar {
            width: parent.width
            visible: !root.album && query.ok && root.raw.length > 1
            playlistId: root.mixPlaylistId
            playlistTitle: root.title
            tracks: root.raw
            compact: root.listWidth < 540
        }
        Item {
            width: 1
            height: MusicStyle.gap
            visible: !root.album && query.ok && root.raw.length > 1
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
        width: root.listWidth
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
