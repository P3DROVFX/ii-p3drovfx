pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

// 11 Playlist / 12 Álbum (§9.12, §9.13): one component, `album` switches the hero and list.
// With Mix ON (playlists only), switches to the full-width Mix set layout matching MixPlaylist.
// With Mix OFF (and always for albums), preserves the existing sidebar/hero layout with no overflow.
MixCollectionPage {
    id: root
    readonly property var meta: MusicStore.playlists.find(p => (p.id || p.playlistId) === collectionId) || null
    title: query.data?.title || args.title || meta?.title || ""
    property string permission: "unknown"     // unknown | own | readonly
    own: !album && permission === "own"
    readonly property bool canSavePlaylist: !album && permission === "readonly"
        && MusicStore.signedIn && MusicStore.isSaveablePlaylist(collectionId)
    readonly property string playlistSaveState: MusicStore.playlistSavedState(collectionId)
    readonly property bool playlistSaved: playlistSaveState === "yes"
    readonly property bool playlistSavePending: playlistSaveState === "pending"

    raw: query.items
    readonly property bool showMixControls: !root.album && query.ok && root.raw.length > 0
    readonly property bool mixHeroLayout: root.mixEnabled && !root.album
    readonly property bool mixWideHero: root.width >= 900

    // Wide windows with Mix OFF keep the fixed sidebar; Mix ON uses full width like the prototype.
    readonly property bool sideLayout: !root.mixHeroLayout && width >= MusicStyle.collectionSideMin
    readonly property real sideWidth: Math.round(Math.max(MusicStyle.collectionSideWidthMin, Math.min(MusicStyle.collectionSideWidthMax, width * MusicStyle.collectionSideRatio)))
    listWidth: width - leftMargin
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
    viewExtras: ({ sort: sort })
    pager: query
    MusicLoadAll {
        query: query
        active: root.mixEnabled ? root.raw.length < MusicMix.savedOrderSize(root.mixPlaylistId) : root.sort !== "order"
    }

    onPlayFromIndex: idx => {
        if (root.mixEnabled)
            MusicPlayer.playMixedCollection(root.mixPlaylistId, root.tracks, idx, root.title, "playlist", root.playContinuation());
        else
            MusicPlayer.playCollection(root.tracks, idx, root.title, root.album ? "album" : "playlist", root.collectionId, root.playContinuation());
    }
    tracks: {
        void MusicMix.stateVersion;
        if (root.mixEnabled) return MusicMix.orderedTracks(root.mixPlaylistId, raw);
        const list = raw.slice();
        if (sort === "title") list.sort((a, b) => (a.title || "").localeCompare(b.title || ""));
        else if (sort === "artist") list.sort((a, b) => ((a.artists || [])[0] || "").localeCompare((b.artists || [])[0] || ""));
        return list;
    }
    // "Duplicated" on every occurrence after the first.
    duplicates: {
        const seen = {}, dup = {};
        tracks.forEach((t, i) => {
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
            { icon: "edit", label: Translation.tr("Edit"), run: () => MusicStore.openSheet("playlistEdit", { playlistId: root.collectionId, title: root.title, cover: root.cover }) },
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
    // Fixed sidebar (Mix OFF wide windows only — preserves pre-PR look with no overflow)
    Loader {
        parent: root
        active: root.sideLayout
        x: 0
        y: 0
        opacity: root.switchProgress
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
            clip: true
            readonly property real pad: MusicStyle.collectionSidePad
            readonly property real innerW: Math.max(120, width - pad * 2)
            readonly property real fixedH: head.implicitHeight + actionsWrap.implicitHeight + MusicStyle.gapLarge * 2 + (mixHint.visible ? mixHint.implicitHeight + MusicStyle.gapSmall : 0)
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
                // Flow wraps cleanly so nothing ever overflows the sidebar card
                Flow {
                    id: actionsWrap
                    Layout.fillWidth: true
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
                    MixPlaylistPill {
                        visible: MusicMix.enabled && !root.album && root.raw.length > 1
                        checked: root.mixEnabled
                        compact: true
                        onToggled: root.toggleMixState()
                    }
                }
                MusicText {
                    id: mixHint
                    Layout.fillWidth: true
                    Layout.topMargin: -MusicStyle.gapSmall
                    visible: MusicMix.enabled && !root.album && root.raw.length > 1 && !root.mixEnabled
                    text: Translation.tr("Turn Mix on so songs blend on the beat, without pauses.")
                    wrapMode: Text.WordWrap
                    color: MusicStyle.colSubtext
                    font.pixelSize: 13
                    font.weight: 450
                }
                Item { Layout.fillHeight: true }
            }
        }
    }

    header: Column {
        width: root.listWidth
        opacity: root.switchProgress
        spacing: root.mixHeroLayout ? 14 : 0

        // ── MIX ON: Prototype full-width hero + Set rhythm card ──────────────
        GridLayout {
            visible: root.mixHeroLayout
            width: parent.width
            columns: root.mixWideHero ? 2 : 1
            columnSpacing: 16
            rowSpacing: 16

            ColumnLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 8
                Layout.alignment: Qt.AlignVCenter
                Layout.topMargin: root.raw.length < 2 || !root.mixWideHero ? 24 : 0
                spacing: 0

                MusicText {
                    text: Translation.tr("PLAYLIST · MIX ON")
                    font.pixelSize: 13
                    font.weight: 700
                    font.letterSpacing: 1.6
                    lineHeightMode: Text.FixedHeight
                    lineHeight: 18
                    color: MusicStyle.colPrimary
                }

                MixHeroTitle {
                    Layout.fillWidth: true
                    Layout.topMargin: 6
                    text: root.title
                    pixelSize: root.width >= 980 ? 96 : (root.width >= 600 ? 64 : 42)
                }

                MusicText {
                    Layout.fillWidth: true
                    Layout.topMargin: 14
                    visible: root.metaLine.length > 0
                    text: root.metaLine
                    font.pixelSize: 17
                    font.weight: 500
                    color: MusicStyle.colSubtext
                }

                Flow {
                    Layout.fillWidth: true
                    Layout.topMargin: 22
                    spacing: 8

                    RippleButton {
                        visible: root.raw.length > 0
                        height: 52
                        implicitWidth: Math.max(163, playLblRow.implicitWidth + 44)
                        buttonRadius: 26
                        colBackground: MusicStyle.colPrimary
                        colBackgroundHover: MusicStyle.colPrimaryHover
                        colRipple: MusicStyle.colPrimaryActive
                        Accessible.name: Translation.tr("Play")
                        onClicked: root.playFromIndex(0)
                        contentItem: Item {
                            anchors.fill: parent
                            RowLayout {
                                id: playLblRow
                                anchors.centerIn: parent
                                spacing: 8
                                MusicIcon {
                                    symbol: "play_arrow"
                                    filled: true
                                    size: 24
                                    color: MusicStyle.colOnPrimary
                                }
                                MusicText {
                                    text: Translation.tr("Play")
                                    font.pixelSize: 16
                                    font.weight: 650
                                    color: MusicStyle.colOnPrimary
                                }
                            }
                        }
                    }

                    MixPlaylistPill {
                        checked: root.mixEnabled
                        onToggled: root.toggleMixState()
                    }

                    MusicIconButton {
                        visible: root.raw.length > 1 && MusicStore.caps.shuffle
                        kind: "tonal"
                        size: 52
                        iconPx: 24
                        symbol: "shuffle"
                        label: Translation.tr("Shuffle")
                        onClicked: MusicPlayer.playShuffled(root.tracks, root.title, "playlist", root.collectionId, root.playContinuation())
                    }

                    MusicIconButton {
                        visible: root.own
                        kind: "tonal"
                        size: 52
                        iconPx: 24
                        symbol: "playlist_add"
                        label: Translation.tr("Add songs")
                        onClicked: MusicStore.openSheet("addSongs", { playlistId: root.collectionId, title: root.title })
                    }

                    MusicIconButton {
                        id: mixMoreBtn
                        visible: root.permission !== "unknown"
                        kind: "tonal"
                        size: 52
                        iconPx: 24
                        symbol: "more_vert"
                        label: Translation.tr("More options")
                        onClicked: root.openMore(mixMoreBtn)
                    }
                }
            }

            MixSetRhythm {
                visible: root.raw.length >= 2   // One song has no rhythm to show.
                Layout.fillWidth: !root.mixWideHero
                Layout.preferredWidth: root.mixWideHero ? 410 : -1
                Layout.preferredHeight: root.mixWideHero ? 276 : 210
                Layout.alignment: Qt.AlignTop
                playlistId: root.mixPlaylistId
                tracks: root.tracks
                onTrackClicked: idx => root.positionViewAtIndex(idx, ListView.Beginning)
            }
        }

        // ── MIX OFF (or Album): existing MusicHero ───────────────────────────
        MusicHero {
            id: hero
            visible: !root.sideLayout && !root.mixHeroLayout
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
            MixPlaylistPill {
                visible: MusicMix.enabled && !root.album && root.raw.length > 1
                checked: root.mixEnabled
                onToggled: root.toggleMixState()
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

        // Mix off hint line on narrow hero
        MusicText {
            visible: !root.album && !root.sideLayout && !root.mixHeroLayout && root.raw.length > 1
            width: parent.width
            text: Translation.tr("Turn Mix on so songs blend on the beat, without pauses.")
            wrapMode: Text.WordWrap
            color: MusicStyle.colSubtext
            font.pixelSize: 13
            font.weight: 450
            bottomPadding: MusicStyle.gapSmall
        }

        // Status banners (analysing, missing deps card, failures, needs 2 songs)
        MixStatusBanners {
            id: mixBanners
            width: parent.width
            visible: !root.album && (root.mixEnabled || root.mixWantedUnavailable)
            playlistId: root.mixPlaylistId
            tracks: root.raw
            own: root.own
            mixWanted: root.mixEnabled || root.mixWantedUnavailable
            showDepsCard: !MusicMix.available && (root.mixEnabled || root.mixWantedUnavailable)
            showNeed2: root.mixEnabled && MusicMix.available && root.raw.length < 2
            onMixerReady: root.mixerBecameReady()
            onAddSongsRequested: MusicStore.openSheet("addSongs", { playlistId: root.collectionId, title: root.title })
        }

        // Mix toolbar (replaced by the 64px analysing banner while analysing)
        MixToolbar {
            width: parent.width
            visible: root.mixHeroLayout && MusicMix.available && root.raw.length >= 2 && !root.isAnalyzing && !mixBanners.analysisShown
            playlistId: root.mixPlaylistId
            playlistTitle: root.title
            tracks: root.raw
            compact: root.listWidth < 680
        }

        // Sort chips (only when Mix is OFF)
        RowLayout {
            width: parent.width
            visible: !root.album && !root.mixHeroLayout && query.ok && root.raw.length > 1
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
        Item { width: 1; height: root.mixHeroLayout ? 4 : MusicStyle.gap }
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
