pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services
import qs.music

// Dedicated Downloads folder in Library: lists subfolders (playlists/albums) and saved
// audio/video files directly from MusicDownloads.path without requiring sign-in or network.
MusicPage {
    id: root

    readonly property string subfolder: String(args.folder || "").trim()
    readonly property bool isSubfolder: root.subfolder.length > 0
    readonly property string folderTitle: {
        if (!root.isSubfolder) return Translation.tr("Downloads");
        const parts = root.subfolder.split("/").filter(Boolean);
        return parts.length > 0 ? parts[parts.length - 1] : Translation.tr("Downloads");
    }
    readonly property string queueTitle: root.isSubfolder
        ? Translation.tr("Downloads · %1").arg(root.folderTitle)
        : Translation.tr("Downloads")

    property bool loading: true
    property bool loadFailed: false
    property string currentDir: MusicDownloads.path
    property string parentSubfolder: ""
    property var folders: []
    property var files: []
    property int totalTracks: 0
    property real totalBytes: 0
    property var hydratedByName: ({})
    property int _loadSeq: 0

    readonly property var audioFiles: root.files.filter(f => !f.isVideo)
    readonly property var mergedFiles: root.files.map(f => {
        if (!f.isVideo) {
            const dto = root.hydratedByName[f.name];
            if (dto) {
                return Object.assign({}, dto, {
                    duration: Number(dto.duration || dto.durationSeconds || 0),
                    path: f.path,
                    ext: f.ext,
                    size: f.size,
                    isVideo: false,
                    available: true
                });
            }
        }
        return {
            videoId: "",
            title: f.title || f.name,
            artistsText: f.artist || "",
            album: root.isSubfolder ? root.folderTitle : "",
            duration: 0,
            path: f.path,
            ext: f.ext,
            size: f.size,
            isVideo: Boolean(f.isVideo),
            available: true
        };
    })
    readonly property var playableTracks: root.mergedFiles.filter(it => !it.isVideo && !!it.videoId)

    function playableIndexForFileIndex(fileIndex): int {
        if (fileIndex < 0 || fileIndex >= root.mergedFiles.length) return -1;
        const target = root.mergedFiles[fileIndex];
        if (!target || target.isVideo || !target.videoId) return -1;
        let rel = 0;
        for (let i = 0; i < fileIndex; i++) {
            const row = root.mergedFiles[i];
            if (row && !row.isVideo && row.videoId) rel++;
        }
        return rel;
    }

    function playFileAt(fileIndex): void {
        const entry = root.files[fileIndex];
        if (!entry) return;
        if (entry.isVideo) {
            Quickshell.execDetached(["sh", "-c", 'exec 9>&-; xdg-open "$1"', "sh", entry.path]);
            return;
        }
        const playIdx = root.playableIndexForFileIndex(fileIndex);
        if (playIdx >= 0 && root.playableTracks.length > 0) {
            MusicPlayer.playCollection(root.playableTracks, playIdx, root.queueTitle, "downloads", root.subfolder, null);
        } else {
            MusicPlayer.playFiles([entry.path]);
        }
    }

    function playAll(shuffled): void {
        if (root.playableTracks.length > 0) {
            if (shuffled && root.playableTracks.length > 1)
                MusicPlayer.playShuffled(root.playableTracks, root.queueTitle, "downloads", root.subfolder, null);
            else
                MusicPlayer.playCollection(root.playableTracks, 0, root.queueTitle, "downloads", root.subfolder, null);
            return;
        }
        if (root.audioFiles.length > 0) {
            const paths = root.audioFiles.slice(0, 500).map(f => f.path);
            MusicPlayer.playFiles(paths);
        }
    }

    function formatSummary(): string {
        if (root.loading) return Translation.tr("Scanning…");
        if (root.loadFailed) return Translation.tr("Could not read %1").arg(root.currentDir);
        const parts = [];
        if (root.folders.length > 0) {
            parts.push(root.folders.length === 1
                ? Translation.tr("1 folder")
                : Translation.tr("%1 folders").arg(root.folders.length));
        }
        parts.push(root.totalTracks === 1
            ? Translation.tr("1 song")
            : Translation.tr("%1 songs").arg(root.totalTracks));
        if (root.totalBytes > 0)
            parts.push(MusicDownloads.formatBytes(root.totalBytes));
        return parts.join(" · ");
    }

    function formatFolderMeta(folder): string {
        const parts = [];
        const n = Number(folder.trackCount || 0);
        const v = Number(folder.videoCount || 0);
        if (n === 0) {
            parts.push(Translation.tr("Empty folder"));
        } else if (v === n) {
            parts.push(n === 1 ? Translation.tr("1 video") : Translation.tr("%1 videos").arg(n));
        } else {
            parts.push(n === 1 ? Translation.tr("1 item") : Translation.tr("%1 items").arg(n));
        }
        if (Number(folder.totalBytes || 0) > 0)
            parts.push(MusicDownloads.formatBytes(folder.totalBytes));
        return parts.join(" · ");
    }

    function reload(): void {
        const seq = ++root._loadSeq;
        root.loading = true;
        root.loadFailed = false;
        if (listProc.running)
            listProc.running = false;
        listProc.targetSeq = seq;
        listProc.command = [
            "sh", "-c",
            'exec 9>&-; exec python3 "$1" --path "$2" --subfolder "$3"',
            "sh",
            Directories.scriptPath + "/ytmusic/list_downloads.py",
            MusicDownloads.path,
            root.subfolder
        ];
        listProc.running = true;
    }

    function _hydrateAudioFiles(seq: int, fileList): void {
        const paths = fileList.filter(f => !f.isVideo).slice(0, 500).map(f => f.path);
        if (!paths.length) {
            root.hydratedByName = ({});
            return;
        }
        MusicStore.backend.call({ op: "sourceCatalog", source: "files", paths: paths }, res => {
            if (seq !== root._loadSeq) return;
            if (!res?.ok || !Array.isArray(res.data?.tracks)) return;
            const next = ({});
            for (let i = 0; i < res.data.tracks.length; i++) {
                const t = res.data.tracks[i];
                if (t && t.filename)
                    next[String(t.filename)] = t;
            }
            root.hydratedByName = next;
        });
    }

    readonly property var combinedRows: {
        const rows = [];
        for (let i = 0; i < root.folders.length; i++) {
            rows.push({ _rowType: "folder", folder: root.folders[i] });
        }
        for (let i = 0; i < root.mergedFiles.length; i++) {
            rows.push({
                _rowType: "file",
                fileIndex: i,
                item: root.mergedFiles[i],
                raw: root.files[i]
            });
        }
        return rows;
    }

    property real _lastOriginY: 0
    property bool _didInitialReset: false
    onOriginYChanged: {
        if (root.pendingY <= 0 && root.contentY <= root._lastOriginY + 2)
            root.positionViewAtBeginning();
        root._lastOriginY = root.originY;
    }

    listRows: root.combinedRows
    rowsKey: root.subfolder
    spacing: MusicStyle.listRowGap

    Component.onCompleted: {
        root._lastOriginY = root.originY;
        root.reload();
    }

    Connections {
        target: MusicDownloads
        function onDownloadFinished() { root.reload(); }
        function onPathChanged() {
            if (!root.isSubfolder)
                root.reload();
        }
    }

    Process {
        id: listProc
        property int targetSeq: 0
        stdout: StdioCollector { id: listOut }
        onExited: code => {
            if (listProc.targetSeq !== root._loadSeq) return;
            root.loading = false;
            if (code !== 0) {
                root.loadFailed = true;
                root.folders = [];
                root.files = [];
                root.totalTracks = 0;
                root.totalBytes = 0;
                return;
            }
            try {
                const parsed = JSON.parse(String(listOut.text || "").trim());
                if (!parsed || !parsed.ok) {
                    root.loadFailed = true;
                    return;
                }
                root.currentDir = String(parsed.currentDir || MusicDownloads.path);
                root.parentSubfolder = String(parsed.parentSubfolder || "");
                root.folders = Array.isArray(parsed.folders) ? parsed.folders : [];
                const fileList = Array.isArray(parsed.files) ? parsed.files : [];
                root.files = fileList;
                root.totalTracks = Number(parsed.totalTracks || 0);
                root.totalBytes = Number(parsed.totalBytes || 0);
                root.hydratedByName = ({});
                root._hydrateAudioFiles(listProc.targetSeq, fileList);
                if (!root._didInitialReset) {
                    root._didInitialReset = true;
                    Qt.callLater(() => {
                        if (root.pendingY <= 0 && root.contentY <= root._lastOriginY + 2)
                            root.positionViewAtBeginning();
                    });
                }
            } catch (_) {
                root.loadFailed = true;
            }
        }
    }

    delegate: Loader {
        id: rowLoader
        readonly property var modelData: root.rowData[index] ?? ({})
        required property int index
        width: root.width
        sourceComponent: modelData._rowType === "folder" ? folderRowComponent : fileRowComponent

        Component {
            id: folderRowComponent
            AbstractButton {
                id: folderBtn
                readonly property var folder: rowLoader.modelData.folder ?? ({})
                implicitHeight: MusicStyle.listRowHeight
                leftPadding: (MusicStyle.listRowHeight - MusicStyle.listRowCover) / 2
                rightPadding: MusicStyle.listRowPadRight
                hoverEnabled: true
                Accessible.name: folder.name || ""
                onClicked: MusicNav.go("downloads", { folder: folder.relPath || folder.name || "" })
                HoverHandler { cursorShape: Qt.PointingHandCursor }

                background: Rectangle {
                    radius: MusicStyle.listRowRadius
                    color: folderBtn.down
                        ? MusicStyle.colSurfaceHighestActive
                        : folderBtn.hovered
                            ? MusicStyle.colSurfaceHighest
                            : MusicStyle.colLayer1
                    Behavior on color {
                        enabled: MusicStyle.animate
                        ColorAnimation { duration: MusicStyle.motionFast.duration }
                    }
                    MusicFocusRing {
                        active: folderBtn.visualFocus || (folderBtn.activeFocus && MusicStore.keyboardNav)
                        inset: true
                        radiusValue: parent.radius
                    }
                }

                contentItem: RowLayout {
                    spacing: MusicStyle.gap
                    MusicShapeIcon {
                        size: MusicStyle.listRowCover
                        iconSize: MusicStyle.iconMedium
                        shape: "Cookie9Sided"
                        symbol: "folder"
                        backgroundColor: MusicStyle.colSecondaryContainer
                        iconColor: MusicStyle.colOnSecondaryContainer
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        MusicText {
                            Layout.fillWidth: true
                            text: folderBtn.folder.name || ""
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: MusicStyle.colOnSurface
                            font.pixelSize: MusicStyle.listTitleSize
                            font.weight: MusicStyle.textSectionWeight
                        }
                        MusicText {
                            Layout.fillWidth: true
                            text: root.formatFolderMeta(folderBtn.folder)
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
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

        Component {
            id: fileRowComponent
            MusicTrackRow {
                readonly property var entry: rowLoader.modelData
                readonly property var trackItem: entry.item ?? ({})
                readonly property bool isVideo: Boolean(trackItem.isVideo)
                item: trackItem
                itemIndex: Number(entry.fileIndex ?? 0)
                count: root.files.length
                numbered: root.isSubfolder
                showCover: true
                showAlbum: true
                showLike: false
                selectable: false
                titleBadge: isVideo ? Translation.tr("Video") : ""
                metaText: isVideo || !trackItem.album
                    ? (String(trackItem.ext || "").toUpperCase() + (Number(trackItem.size || 0) > 0 ? " · " + MusicDownloads.formatBytes(trackItem.size) : ""))
                    : ""
                onActivated: root.playFileAt(Number(entry.fileIndex ?? 0))
            }
        }
    }

    header: Column {
        width: root.width
        spacing: MusicStyle.gapSmall

        MusicHero {
            width: parent.width
            spec: MusicStyle.heroSpec.library
            caption: root.isSubfolder ? Translation.tr("Downloads folder") : Translation.tr("Saved offline")
            title: root.folderTitle
            meta: root.formatSummary()
            side: Rectangle {
                implicitHeight: MusicStyle.shortcutHeight
                radius: MusicStyle.bannerRadius
                color: MusicStyle.colSecondaryContainer
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: MusicStyle.shortcutPad
                    spacing: MusicStyle.gapSmall
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: MusicStyle.gap
                        MusicShapeIcon {
                            size: MusicStyle.shortcutShape
                            iconSize: MusicStyle.iconMedium
                            shape: MusicDownloads.activeCount > 0 ? "SoftBurst" : "Cookie9Sided"
                            symbol: MusicDownloads.activeCount > 0 ? "downloading" : (root.isSubfolder ? "folder_open" : "download_done")
                            backgroundColor: Qt.rgba(MusicStyle.colOnSecondaryContainer.r, MusicStyle.colOnSecondaryContainer.g, MusicStyle.colOnSecondaryContainer.b, 0.14)
                            iconColor: MusicStyle.colOnSecondaryContainer
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            MusicText {
                                Layout.fillWidth: true
                                text: root.totalTracks === 1 ? Translation.tr("1 saved file") : Translation.tr("%1 saved files").arg(root.totalTracks)
                                color: MusicStyle.colOnSecondaryContainer
                                font.pixelSize: MusicStyle.textLabelSize
                                font.weight: MusicStyle.textCardTitleWeight
                                elide: Text.ElideRight
                            }
                            MusicText {
                                Layout.fillWidth: true
                                text: root.totalBytes > 0 ? MusicDownloads.formatBytes(root.totalBytes) : Translation.tr("Ready for offline listening")
                                color: MusicStyle.colOnSecondaryContainer
                                opacity: 0.8
                                font.pixelSize: MusicStyle.textSmallSize
                                elide: Text.ElideRight
                            }
                        }
                    }
                    Item { Layout.fillHeight: true }
                    MusicText {
                        Layout.fillWidth: true
                        text: root.currentDir
                        textFormat: Text.PlainText
                        elide: Text.ElideMiddle
                        color: MusicStyle.colOnSecondaryContainer
                        opacity: 0.72
                        font.pixelSize: MusicStyle.textCaptionSize
                    }
                }
            }

            MusicButton {
                visible: root.isSubfolder
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "arrow_back"
                label: root.parentSubfolder ? Translation.tr("Up one folder") : Translation.tr("Downloads")
                onClicked: MusicNav.go("downloads", root.parentSubfolder ? { folder: root.parentSubfolder } : ({}))
            }
            MusicButton {
                visible: root.audioFiles.length > 0
                kind: "filled"
                size: MusicStyle.heroActionSize
                symbol: "play_arrow"
                label: Translation.tr("Play all")
                onClicked: root.playAll(false)
            }
            MusicIconButton {
                visible: root.audioFiles.length > 1
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "shuffle"
                label: Translation.tr("Shuffle")
                onClicked: root.playAll(true)
            }
            MusicButton {
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "folder_open"
                label: Translation.tr("Open folder")
                onClicked: MusicDownloads.openFolder(root.currentDir)
            }
            MusicButton {
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "history"
                label: MusicDownloads.activeCount > 0
                    ? Translation.tr("Queue & history (%1)").arg(MusicDownloads.activeCount)
                    : Translation.tr("Queue & history")
                onClicked: MusicDownloads.openPanel()
            }
            MusicIconButton {
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "refresh"
                label: Translation.tr("Refresh")
                onClicked: root.reload()
            }
            MusicIconButton {
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "tune"
                label: Translation.tr("Download settings")
                onClicked: MusicNav.go("preferences", { tab: "downloads" })
            }
        }

        MusicDownloadActiveCard {
            width: parent.width
            showQueue: false
            showViewButton: true
        }

        Item { width: 1; height: MusicStyle.gapSmall }

        MusicEmptyState {
            width: parent.width
            visible: !root.loading && !root.loadFailed && root.folders.length === 0 && root.files.length === 0
            kind: "empty"
            symbol: "download"
            title: root.isSubfolder ? Translation.tr("This folder has no media files") : Translation.tr("No downloads yet")
            text: root.isSubfolder
                ? root.currentDir
                : Translation.tr("Songs, albums, and playlists you download will appear here (%1).").arg(MusicDownloads.path)
            actionLabel: Translation.tr("Open folder")
            onAction: MusicDownloads.openFolder(root.currentDir)
        }

        MusicEmptyState {
            width: parent.width
            visible: !root.loading && root.loadFailed
            kind: "error"
            symbol: "error"
            title: Translation.tr("Could not read downloads folder")
            text: root.currentDir
            actionLabel: Translation.tr("Retry")
            onAction: root.reload()
        }
    }

    footer: Item {
        width: root.width
        height: MusicStyle.gapLarge
    }
}
