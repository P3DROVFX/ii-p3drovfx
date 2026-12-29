pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.music
import "SourceHelpers.js" as SH

// Library view for Local and Server sources, matching 07 · Biblioteca — Pastas (Local).
// Tabs: songs, playlists, albums, artists, folders (server only when tracks have folder paths).
// An open folder can be mixed: the set is what "Play folder" plays, with its subfolders.
MixCollectionPage {
    id: root
    readonly property string srcId: MusicSources.current
    readonly property var allTracks: {
        void MusicCatalogIndex.catalogVersion;
        return MusicCatalogIndex.tracks();
    }
    readonly property var allAlbums: {
        void MusicCatalogIndex.catalogVersion;
        return tab === "albums" ? MusicCatalogIndex.albums() : [];
    }
    readonly property var allArtists: {
        void MusicCatalogIndex.catalogVersion;
        return tab === "artists" ? MusicCatalogIndex.artists() : [];
    }
    readonly property var allPlaylists: {
        void MusicCatalogIndex.catalogVersion;
        void MusicCatalogIndex.playlistsVersion;
        return tab === "playlists" ? MusicCatalogIndex.playlists() : [];
    }
    readonly property bool foldersSupported: MusicSources.local || SH.hasFolders(allTracks)

    readonly property var validTabs: {
        const base = ["songs", "playlists", "albums", "artists"];
        if (foldersSupported) base.push("folders");
        return base;
    }

    property string tab: {
        const t = initialView.tab || args.tab || "playlists";
        return validTabs.includes(t) ? t : "playlists";
    }
    property string currentFolder: initialView.folder || args.folder || ""
    property string folderViewMode: initialView.folderViewMode || "list" // "list" | "grid"
    property bool creatingPlaylist: false
    property string newPlaylistTitle: ""

    viewExtras: ({ tab: tab, folder: currentFolder, folderViewMode: folderViewMode })

    readonly property var sourceFolders: MusicSources.local ? (MusicSources.folders || []) : []
    readonly property var rootPaths: {
        void MusicCatalogIndex.catalogVersion;
        return MusicCatalogIndex.rootFolders(sourceFolders);
    }
    readonly property var subfolders: SH.directSubfolders(allTracks, sourceFolders, currentFolder)
    readonly property var folderTracks: SH.tracksInFolder(allTracks, currentFolder, false)
    readonly property var folderRecursiveTracks: SH.tracksInFolder(allTracks, currentFolder, true)
    readonly property var crumbs: SH.breadcrumbs(rootPaths, currentFolder)
    readonly property string parentPath: SH.parentFolder(rootPaths, currentFolder)

    readonly property bool localNoFolders: MusicSources.local && (MusicSources.folders || []).length === 0
    readonly property bool canRemoteMutate: MusicSources.canRemoteMutate(root.srcId)
    readonly property bool listTab: tab === "songs" || (tab === "folders" && folderViewMode === "list")
    readonly property bool foldersTab: tab === "folders"
    readonly property bool playlistsTab: tab === "playlists"

    readonly property var activeItems: {
        if (tab === "songs") return allTracks;
        if (tab === "playlists") return allPlaylists;
        if (tab === "albums") return allAlbums;
        if (tab === "artists") return allArtists;
        if (tab === "folders") return folderTracks;
        return [];
    }

    function tabLabel(id) {
        switch (id) {
        case "songs": return Translation.tr("Songs");
        case "albums": return Translation.tr("Albums");
        case "artists": return Translation.tr("Artists");
        case "folders": return Translation.tr("Folders");
        default: return Translation.tr("Playlists");
        }
    }

    function openFolder(path) {
        root.currentFolder = path || "";
        root.scrollToTop();
    }

    function isUnsupportedTrack(t) {
        if (!t) return false;
        return t.available === false || t.unsupported === true;
    }

    function isUntaggedTrack(t) {
        if (!t) return false;
        if (t.untagged === true) return true;
        const artist = String(t.artist || "").trim().toLowerCase();
        const album = String(t.album || "").trim();
        const title = String(t.title || "").trim();
        const fn = String(t.filename || "").trim();
        return !artist && !album && (!title || title === fn);
    }

    function trackWarningBadge(t) {
        if (root.isUnsupportedTrack(t)) return Translation.tr("Unsupported format");
        if (root.isUntaggedTrack(t)) return Translation.tr("No tags");
        return "";
    }

    readonly property int folderAttentionCount: {
        let n = 0;
        for (const t of (root.folderTracks || [])) {
            if (root.trackWarningBadge(t).length > 0) n += 1;
        }
        return n;
    }

    function formatFileUrl(path) {
        const clean = String(path || "").trim();
        if (!clean) return "";
        const encoded = clean.split("/").map(seg => encodeURIComponent(seg)).join("/");
        return "file://" + (encoded.startsWith("/") ? encoded : "/" + encoded);
    }

    readonly property var playableFolderTracks: root.folderRecursiveTracks.filter(t => MusicSources.isTrackPlayable(t))
    readonly property string folderName: root.currentFolder ? SH.basename(root.currentFolder) : MusicSources.name
    readonly property string folderSetId: root.foldersTab ? SH.folderSetId(root.srcId, root.currentFolder) : ""

    sourceCollection: true
    title: root.folderName
    mixPlaylistId: root.folderSetId
    raw: root.folderSetId ? root.playableFolderTracks : []
    tracks: root.mixEnabled ? MusicMix.orderedTracks(root.mixPlaylistId, root.raw) : []
    listRows: root.tracks
    rowsKey: root.mixPlaylistId
    onPlayFromIndex: idx => root.playFolder(root.tracks, idx)

    function playFolder(list, index) {
        if (list.length === 0) return;
        if (root.mixEnabled)
            MusicPlayer.playMixedCollection(root.mixPlaylistId, list, index, root.folderName, "folder", null);
        else
            MusicPlayer.playCollection(list, index, root.folderName, root.folderSetId ? "folder" : "", root.folderSetId);
    }

    function playableTracksOf(list) {
        return (list || []).filter(t => MusicSources.isTrackPlayable(t));
    }

    function playableIndexFor(list, trackIndex) {
        if (!list || trackIndex < 0 || trackIndex >= list.length) return -1;
        if (!MusicSources.isTrackPlayable(list[trackIndex])) return -1;
        let rel = 0;
        for (let i = 0; i < trackIndex; i++) {
            if (MusicSources.isTrackPlayable(list[i])) rel++;
        }
        return rel;
    }

    function createPlaylist() {
        if (!root.canRemoteMutate) return;
        const title = root.newPlaylistTitle.trim();
        if (!title) return;
        root.creatingPlaylist = false;
        root.newPlaylistTitle = "";
        MusicSources.mutate({
            op: "sourcePlaylist",
            source: MusicSources.current,
            action: "create",
            title: title
        }, res => {
            if (res?.ok)
                MusicStore.toast(Translation.tr("Playlist created"), "playlist_add_check", "info", "", null);
            else
                MusicStore.toast(res?.error || Translation.tr("Could not create playlist"), "error", "error", "", null);
        });
    }

    MusicGrid {
        id: grid
        width: root.width
    }

    readonly property var gridRows: {
        if (root.tab === "playlists") {
            const first = root.allPlaylists.slice(0, grid.columns - 1);
            const rest = grid.rows(root.allPlaylists.slice(grid.columns - 1)).map(r => ({ offset: r.offset + first.length, items: r.items }));
            return [{ offset: 0, items: first, leadingNew: true }].concat(rest);
        }
        return grid.rows(root.activeItems);
    }

    // The rows and what draws them change together, with the list empty in between. Bound to the
    // Mix, the delegate changed with rows on screen, in the middle of the bindings that follow a
    // change of folder or of page, and Qt read rows it had just thrown away: a crash.
    property bool mixRows: false
    readonly property var rows: root.localNoFolders ? [] : root.mixRows ? root.rowsModel : root.listTab ? root.activeItems : root.gridRows
    function takeRows(): void {
        root.model = [];
        root.mixRows = root.mixEnabled;
        root.delegate = root.mixRows ? root.mixRow : libraryCell;
        root.model = Qt.binding(() => root.rows);
    }
    onMixEnabledChanged: if (root.mixRows !== root.mixEnabled) root.takeRows()
    model: []
    spacing: root.mixRows ? MusicStyle.mixGroupGap : root.listTab ? MusicStyle.listRowGap : 0

    Component.onCompleted: {
        root.takeRows();
        if (root.pendingY <= 0)
            Qt.callLater(() => root.positionViewAtBeginning());
    }
    Connections {
        target: root.headerItem
        ignoreUnknownSignals: true
        function onHeightChanged() {
            if (root.pendingY <= 0 && !root.moving && !root.dragging && root.contentY <= root.originY + 60)
                Qt.callLater(() => root.positionViewAtBeginning());
        }
    }

    delegate: libraryCell
    Component {
        id: libraryCell
        Loader {
            id: cell
            required property var modelData
            required property int index
            width: root.width
            sourceComponent: root.listTab ? trackRow : cardRow
            Component {
                id: trackRow
                MusicTrackRow {
                    item: cell.modelData
                    itemIndex: cell.index
                    count: root.activeItems.length
                    numbered: root.foldersTab
                    showCover: true
                    showAlbum: true
                    badge: cell.modelData?.localCopy ? Translation.tr("Local") : ""
                    metaText: root.foldersTab ? String(cell.modelData?.format || "") : ""
                    titleBadge: root.foldersTab ? root.trackWarningBadge(cell.modelData) : ""
                    onActivated: {
                        const playIdx = root.playableIndexFor(root.activeItems, cell.index);
                        if (playIdx < 0) {
                            MusicStore.toast(
                                cell.modelData?.available === false
                                    ? Translation.tr("This song is not available")
                                    : Translation.tr("Unavailable while offline"),
                                "cloud_off", "info", "", null
                            );
                            return;
                        }
                        if (root.foldersTab)
                            root.playFolder(root.playableTracksOf(root.activeItems), playIdx);
                        else
                            MusicPlayer.playCollection(root.playableTracksOf(root.activeItems), playIdx, MusicSources.name);
                    }
                }
            }
            Component {
                id: cardRow
                MusicCardRow {
                    items: cell.modelData.items
                    offset: cell.modelData.offset
                    leadingNew: !!cell.modelData.leadingNew
                    list: root.activeItems
                    cardWidth: grid.cellWidth
                    sourceName: MusicSources.name
                }
            }
        }
    }

    header: Column {
        width: root.width
        spacing: MusicStyle.gapSmall

        SourceStateBanner {
            width: parent.width
        }

        MusicHero {
            id: sourceLibHero
            width: parent.width
            spec: MusicStyle.heroSpec.library
            caption: MusicSources.local ? Translation.tr("Local library") : MusicSources.name
            title: Translation.tr("Library")
            side: GridLayout {
                id: sourceLibSideGrid
                columns: width < 360 ? 1 : 2
                columnSpacing: MusicStyle.gap
                rowSpacing: MusicStyle.gap
                MusicShortcutCard {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    title: Translation.tr("Liked songs")
                    subtitle: MusicSources.local ? Translation.tr("Saved in this app") : Translation.tr("Favorites on server")
                    symbol: "favorite"
                    shape: "Sunny"
                    fill: MusicStyle.colPrimaryContainer
                    foreground: MusicStyle.colOnPrimaryContainer
                    onClicked: MusicNav.go("liked")
                }
                MusicShortcutCard {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    title: Translation.tr("Downloads")
                    subtitle: MusicDownloads.activeCount > 0
                        ? Translation.tr("%1 downloading").arg(MusicDownloads.activeCount)
                        : Translation.tr("Saved offline")
                    symbol: MusicDownloads.activeCount > 0 ? "downloading" : "download_done"
                    shape: "Cookie9Sided"
                    fill: MusicStyle.colSecondaryContainer
                    foreground: MusicStyle.colOnSecondaryContainer
                    onClicked: MusicNav.go("downloads")
                }
                MusicShortcutCard {
                    Layout.fillWidth: true
                    Layout.columnSpan: sourceLibSideGrid.columns
                    Layout.preferredWidth: 1
                    title: Translation.tr("History")
                    subtitle: Translation.tr("Played & downloaded")
                    symbol: "history"
                    shape: "Clover4Leaf"
                    fill: MusicStyle.colTertiaryContainer
                    foreground: MusicStyle.colOnTertiaryContainer
                    onClicked: MusicNav.go("history")
                }
            }
            MusicButton {
                kind: "filled"
                symbol: "add"
                isEnabled: root.canRemoteMutate
                label: Translation.tr("New playlist")
                onClicked: {
                    if (!root.canRemoteMutate) return;
                    root.creatingPlaylist = !root.creatingPlaylist;
                    if (root.creatingPlaylist) newPlField.forceActiveFocus();
                }
            }
            MusicButton {
                visible: MusicSources.local
                kind: "tonal"
                symbol: "create_new_folder"
                label: Translation.tr("Add folder")
                onClicked: MusicSources.addFolder()
            }
            MusicButton {
                visible: sourceLibHero.narrow
                kind: "tonal"
                symbol: MusicDownloads.activeCount > 0 ? "downloading" : "download_done"
                label: MusicDownloads.activeCount > 0
                    ? Translation.tr("Downloads (%1)").arg(MusicDownloads.activeCount)
                    : Translation.tr("Downloads")
                onClicked: MusicNav.go("downloads")
            }
            MusicButton {
                visible: sourceLibHero.narrow
                kind: "tonal"
                symbol: "history"
                label: Translation.tr("History")
                onClicked: MusicNav.go("history")
            }
        }

        // Inline create playlist bar
        Rectangle {
            width: parent.width
            visible: root.creatingPlaylist && root.canRemoteMutate
            radius: MusicStyle.bannerRadius
            color: MusicStyle.colLayer1
            implicitHeight: createRow.implicitHeight + MusicStyle.gap * 2
            RowLayout {
                id: createRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: MusicStyle.gap
                spacing: MusicStyle.gapSmall
                MusicField {
                    id: newPlField
                    Layout.fillWidth: true
                    placeholder: Translation.tr("Playlist name")
                    text: root.newPlaylistTitle
                    onTextChanged: root.newPlaylistTitle = text
                    onAccepted: root.createPlaylist()
                }
                MusicButton {
                    kind: "filled"
                    isEnabled: root.canRemoteMutate && root.newPlaylistTitle.trim().length > 0
                    label: Translation.tr("Create")
                    onClicked: root.createPlaylist()
                }
                MusicButton {
                    kind: "text"
                    label: Translation.tr("Cancel")
                    onClicked: {
                        root.creatingPlaylist = false;
                        root.newPlaylistTitle = "";
                    }
                }
            }
        }

        MusicChipRow {
            width: parent.width
            visible: !root.localNoFolders
            items: root.validTabs.map(id => ({ id: id, label: root.tabLabel(id) }))
            selectedId: root.tab
            onSelected: id => {
                root.tab = id;
                root.scrollToTop();
            }
        }

        // Folder toolbar: up arrow + clickable breadcrumbs + Play folder + Shuffle + list/grid toggle
        Column {
            width: parent.width
            visible: root.foldersTab && !root.localNoFolders
            spacing: MusicStyle.gap
            topPadding: MusicStyle.gapSmall

            Flow {
                width: parent.width
                spacing: MusicStyle.gapSmall

                MusicIconButton {
                    symbol: "arrow_upward"
                    label: Translation.tr("Parent folder")
                    kind: "tonal"
                    size: MusicStyle.buttonHeightSmall
                    isEnabled: root.currentFolder.length > 0
                    onClicked: root.openFolder(root.parentPath)
                }
                MusicChip {
                    label: Translation.tr("All folders")
                    symbol: "folder"
                    selected: root.currentFolder.length === 0
                    onClicked: root.openFolder("")
                }
                Repeater {
                    model: root.crumbs
                    Row {
                        required property var modelData
                        required property int index
                        spacing: MusicStyle.gapTiny
                        MusicIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            symbol: "chevron_right"
                            size: MusicStyle.iconNormal
                            color: MusicStyle.colSubtext
                        }
                        MusicChip {
                            label: modelData.label
                            selected: index === root.crumbs.length - 1
                            onClicked: root.openFolder(modelData.path)
                        }
                    }
                }
                Item { width: MusicStyle.gapSmall; height: 1 }
                MusicButton {
                    visible: root.folderRecursiveTracks.length > 0
                    kind: "filled"
                    symbol: "play_arrow"
                    fillIcon: true
                    isEnabled: root.playableFolderTracks.length > 0
                    size: MusicStyle.buttonHeightSmall
                    label: Translation.tr("Play folder")
                    onClicked: root.playFolder(root.mixEnabled ? root.tracks : root.playableFolderTracks, 0)
                }
                MixPlaylistPill {
                    visible: MusicMix.enabled && root.folderSetId.length > 0 && (root.raw.length > 1 || root.mixEnabled)
                    height: MusicStyle.buttonHeightSmall
                    compact: true
                    checked: root.mixEnabled
                    onToggled: root.toggleMixState()
                }
                MusicIconButton {
                    visible: root.folderRecursiveTracks.length > 1
                    symbol: "shuffle"
                    label: Translation.tr("Shuffle")
                    kind: "tonal"
                    isEnabled: root.playableFolderTracks.length > 1
                    size: MusicStyle.buttonHeightSmall
                    onClicked: {
                        if (root.playableFolderTracks.length <= 1) return;
                        MusicPlayer.playShuffled(root.playableFolderTracks, root.folderName, root.folderSetId ? "folder" : "", root.folderSetId);
                    }
                }
                MusicIconButton {
                    visible: !root.mixEnabled
                    symbol: "view_list"
                    label: Translation.tr("List view")
                    kind: root.folderViewMode === "list" ? "filled" : "tonal"
                    size: MusicStyle.buttonHeightSmall
                    onClicked: root.folderViewMode = "list"
                }
                MusicIconButton {
                    visible: !root.mixEnabled
                    symbol: "grid_view"
                    label: Translation.tr("Grid view")
                    kind: root.folderViewMode === "grid" ? "filled" : "tonal"
                    size: MusicStyle.buttonHeightSmall
                    onClicked: root.folderViewMode = "grid"
                }
            }

            MixStatusBanners {
                id: mixBanners
                width: parent.width
                visible: root.folderSetId.length > 0 && (root.mixEnabled || root.mixWantedUnavailable)
                playlistId: root.mixPlaylistId
                tracks: root.raw
                own: false
                mixWanted: root.mixEnabled || root.mixWantedUnavailable
                showDepsCard: !MusicMix.available && (root.mixEnabled || root.mixWantedUnavailable)
                showNeed2: root.mixEnabled && MusicMix.available && root.raw.length < 2
                onMixerReady: root.mixerBecameReady()
            }

            MixToolbar {
                width: parent.width
                visible: root.mixEnabled && MusicMix.available && root.raw.length >= 2 && !root.isAnalyzing && !mixBanners.analysisShown
                playlistId: root.mixPlaylistId
                playlistTitle: root.folderName
                tracks: root.raw
                compact: root.width < 680
            }

            // Subfolders section
            Column {
                width: parent.width
                visible: root.subfolders.length > 0
                spacing: MusicStyle.sectionHeadGap
                MusicSectionHead {
                    width: parent.width
                    title: Translation.tr("Folders")
                    subtitle: root.subfolders.length === 1
                        ? Translation.tr("1 subfolder")
                        : Translation.tr("%1 subfolders").arg(root.subfolders.length)
                }
                GridLayout {
                    width: parent.width
                    columns: root.width < MusicStyle.narrowBreakpoint ? 1 : 3
                    columnSpacing: MusicStyle.gap
                    rowSpacing: MusicStyle.gap
                    Repeater {
                        model: root.subfolders
                        AbstractButton {
                            id: subCard
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            implicitHeight: 68
                            padding: MusicStyle.gapSmall
                            hoverEnabled: true
                            onClicked: root.openFolder(subCard.modelData.path)
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            background: Rectangle {
                                radius: MusicStyle.quickRowRadius
                                color: subCard.down ? MusicStyle.colLayer2Active
                                    : subCard.hovered || subCard.visualFocus ? MusicStyle.colLayer2Hover : MusicStyle.colLayer2
                                Behavior on color {
                                    enabled: MusicStyle.animate
                                    ColorAnimation { duration: MusicStyle.motionFast.duration }
                                }
                                MusicFocusRing {
                                    active: subCard.visualFocus
                                    radiusValue: parent.radius
                                }
                            }
                            contentItem: RowLayout {
                                spacing: MusicStyle.gap
                                Item {
                                    Layout.preferredWidth: MusicStyle.quickRowCover
                                    Layout.preferredHeight: MusicStyle.quickRowCover
                                    scale: subCard.down ? 0.96 : (subCard.hovered || subCard.visualFocus ? 1.04 : 1)
                                    Behavior on scale {
                                        enabled: MusicStyle.animate
                                        NumberAnimation {
                                            duration: MusicStyle.motionFast.duration
                                            easing.type: MusicStyle.motionFast.type
                                            easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                                        }
                                    }
                                    MusicCover {
                                        anchors.fill: parent
                                        visible: !!subCard.modelData.thumbnail
                                        size: MusicStyle.quickRowCover
                                        radius: MusicStyle.quickRowCoverRadius
                                        url: subCard.modelData.thumbnail || ""
                                    }
                                    Rectangle {
                                        anchors.fill: parent
                                        visible: !subCard.modelData.thumbnail
                                        radius: MusicStyle.quickRowCoverRadius
                                        color: MusicStyle.colSecondaryContainer
                                        MusicIcon {
                                            anchors.centerIn: parent
                                            symbol: "folder"
                                            size: MusicStyle.iconMedium
                                            color: MusicStyle.colOnSecondaryContainer
                                        }
                                    }
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: MusicStyle.gapTiny
                                        MusicText {
                                            Layout.fillWidth: true
                                            text: subCard.modelData.name
                                            textFormat: Text.PlainText
                                            elide: Text.ElideRight
                                            color: subCard.hovered || subCard.visualFocus ? MusicStyle.colPrimary : MusicStyle.colOnSurface
                                            Behavior on color {
                                                enabled: MusicStyle.animate
                                                ColorAnimation { duration: MusicStyle.motionFast.duration }
                                            }
                                            font.pixelSize: MusicStyle.textLabelSize
                                            font.weight: MusicStyle.textLabelWeight
                                        }
                                        MusicBadge {
                                            visible: !!subCard.modelData.offline
                                            text: Translation.tr("Offline")
                                        }
                                    }
                                    MusicText {
                                        Layout.fillWidth: true
                                        text: Translation.tr("%1 songs").arg(subCard.modelData.count)
                                        textFormat: Text.PlainText
                                        color: MusicStyle.colSubtext
                                        font.pixelSize: MusicStyle.textSmallSize
                                    }
                                }
                                MusicIcon {
                                    symbol: "chevron_right"
                                    size: MusicStyle.iconNormal
                                    color: MusicStyle.colSubtext
                                }
                            }
                        }
                    }
                }
            }

            MusicSectionHead {
                width: parent.width
                visible: root.mixEnabled ? root.raw.length > 0 : root.folderTracks.length > 0
                title: root.mixEnabled ? Translation.tr("Songs") : Translation.tr("Files in this folder")
                subtitle: {
                    // With the songs of the subfolders.
                    if (root.mixEnabled)
                        return root.raw.length === 1 ? Translation.tr("1 song") : Translation.tr("%1 songs").arg(root.raw.length);
                    const base = root.folderTracks.length === 1
                        ? Translation.tr("1 file")
                        : Translation.tr("%1 files").arg(root.folderTracks.length);
                    if (root.folderAttentionCount <= 0) return base;
                    const attn = root.folderAttentionCount === 1
                        ? Translation.tr("1 needs attention")
                        : Translation.tr("%1 need attention").arg(root.folderAttentionCount);
                    return base + " · " + attn;
                }
            }
        }

        // Empty state when Local has no folders configured
        MusicEmptyState {
            width: parent.width
            visible: root.localNoFolders
            kind: "empty"
            symbol: "create_new_folder"
            title: Translation.tr("Choose your music folders")
            text: Translation.tr("The app reads tags and covers from your files. Nothing leaves this computer.")
            actionLabel: Translation.tr("Choose folder")
            onAction: MusicSources.addFolder()
        }

        // Empty state for empty tabs (not folders when subfolders exist)
        MusicEmptyState {
            width: parent.width
            visible: !root.localNoFolders && !MusicSources.loading && !root.mixEnabled && root.activeItems.length === 0
                && !(root.foldersTab && root.subfolders.length > 0)
                && !(MusicSources.isServer && MusicSources.currentOffline && !MusicSources.hasCatalogCache)
            kind: "empty"
            symbol: root.foldersTab ? "folder_open" : "music_note"
            title: root.foldersTab ? Translation.tr("No audio files in this folder")
                : root.tab === "playlists" ? Translation.tr("No playlists yet")
                : root.tab === "albums" ? Translation.tr("No albums found")
                : root.tab === "artists" ? Translation.tr("No artists found")
                : Translation.tr("No songs yet")
            actionLabel: root.tab === "playlists" && root.canRemoteMutate ? Translation.tr("New playlist") : ""
            onAction: {
                if (!root.canRemoteMutate) return;
                root.creatingPlaylist = true;
                newPlField.forceActiveFocus();
            }
        }

        Item { width: 1; height: MusicStyle.gapSmall }
    }

    footer: Column {
        width: root.width
        topPadding: MusicStyle.gapLarge
        spacing: MusicStyle.gap

        // Watched folder notice bar for Local folders tab (matching PNG)
        Rectangle {
            width: parent.width
            visible: root.foldersTab && MusicSources.local && !root.localNoFolders
            radius: MusicStyle.bannerRadius
            color: MusicStyle.colLayer1
            implicitHeight: watchRow.implicitHeight + MusicStyle.gap * 2

            RowLayout {
                id: watchRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: MusicStyle.gap
                spacing: MusicStyle.gap

                MusicIcon {
                    symbol: "visibility"
                    size: MusicStyle.iconMedium
                    color: MusicStyle.colSubtext
                }
                MusicText {
                    Layout.fillWidth: true
                    text: MusicSources.settings?.watch
                        ? Translation.tr("Watched folder: file changes appear automatically.")
                        : Translation.tr("Folder watching is off. Run a scan after changing files.")
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    color: MusicStyle.colSubtext
                    font.pixelSize: MusicStyle.textSmallSize
                }
                MusicButton {
                    visible: root.currentFolder.length > 0
                    kind: "tonal"
                    symbol: "open_in_new"
                    size: MusicStyle.buttonHeightSmall
                    label: Translation.tr("Open in file manager")
                    onClicked: Qt.openUrlExternally(root.formatFileUrl(root.currentFolder))
                }
            }
        }
    }
}
