pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell.Widgets
import qs.modules.common
import qs.modules.common.video
import qs.modules.common.widgets
import qs.services
import qs.video
import "HomeShapes.js" as Shapes

FocusScope {
    id: root

    property var shell: null

    readonly property real dpr: Screen.devicePixelRatio || 1
    readonly property real sidePad: root.width < 600 ? 12 : 20
    readonly property int tilePad: 8
    readonly property bool inFolder: VideoLibrary.currentFolder.length > 0

    readonly property var filterOptions: {
        const base = [
            { id: "all", label: Translation.tr("All"), isFolder: false },
            { id: "unwatched", label: Translation.tr("Unwatched"), isFolder: false },
            { id: "watching", label: Translation.tr("Watching"), isFolder: false },
            { id: "favorites", label: Translation.tr("Favourites"), isFolder: false }
        ];
        const folders = VideoLibrary.folders || [];
        for (let i = 0; i < folders.length; i++) {
            base.push({
                id: folders[i],
                label: Shapes.folderBaseName(folders[i]) || folders[i],
                isFolder: true
            });
        }
        return base;
    }

    readonly property var sortOptions: [
        { id: "recent", label: Translation.tr("Recent") },
        { id: "name", label: Translation.tr("Name") },
        { id: "duration", label: Translation.tr("Duration") },
        { id: "size", label: Translation.tr("Size") },
        { id: "folder", label: Translation.tr("Folder") }
    ]

    // Single combined model: subfolders first, then direct videos (no second GridView).
    readonly property var displayEntries: {
        if (!root.inFolder)
            return VideoLibrary.results || [];
        const subs = VideoLibrary.subfolders || [];
        const vids = VideoLibrary.folderVideos || [];
        const out = new Array(subs.length + vids.length);
        for (let i = 0; i < subs.length; i++) {
            out[i] = {
                _isFolder: true,
                path: subs[i].path,
                name: subs[i].name,
                count: subs[i].count,
                covers: subs[i].covers
            };
        }
        for (let j = 0; j < vids.length; j++)
            out[subs.length + j] = vids[j];
        return out;
    }

    function _coverThumbs(folder: var): var {
        const out = [];
        const n = folder?.covers?.length ?? 0;
        for (let i = 0; i < n; i++) {
            const t = VideoLibrary.thumb(folder.covers[i]);
            if (t)
                out.push(t);
        }
        return out;
    }

    function _requestCovers(folder: var): void {
        const n = folder?.covers?.length ?? 0;
        for (let i = 0; i < n; i++)
            VideoLibrary.requestThumb(folder.covers[i]);
    }

    readonly property int headerCount: root.inFolder
        ? ((VideoLibrary.subfolders || []).length + (VideoLibrary.folderVideos || []).length)
        : (VideoLibrary.results || []).length

    readonly property bool isGrid: Boolean(VideoStore.opt("grid"))
    readonly property int gridGap: 4
    // Columns fill the content row edge-to-edge; 520 px -> 2, 900 px -> 3, 1320 px -> 4.
    readonly property real availWidth: Math.max(200, root.width - root.sidePad * 2)
    readonly property real gridViewWidth: root.availWidth + root.tilePad * 2
    readonly property int gridColumns: Math.max(1, Math.floor((root.availWidth + 8) / 240))
    readonly property real cellW: Math.floor(root.gridViewWidth / root.gridColumns)
    readonly property real tileOuterWidth: Math.max(120, root.cellW - root.gridGap)
    readonly property real tileHeight: Math.round((root.tileOuterWidth - root.tilePad * 2) * 9 / 16 + 72)

    focus: true

    function _scrollKey(): string {
        return root.inFolder ? VideoLibrary.currentFolder : "__all__";
    }

    function _currentScrollY(): real {
        return root.isGrid ? gridView.contentY : listView.contentY;
    }

    function _restoreScroll(folderKey: string): void {
        const y = VideoLibrary.savedScroll(folderKey);
        Qt.callLater(function () {
            if (root.isGrid)
                gridView.contentY = Math.max(0, Math.min(y, Math.max(0, gridView.contentHeight - gridView.height)));
            else
                listView.contentY = Math.max(0, Math.min(y, Math.max(0, listView.contentHeight - listView.height)));
        });
    }

    function enterFolder(path: string): void {
        VideoLibrary.saveScroll(root._scrollKey(), root._currentScrollY());
        VideoLibrary.openFolder(path);
        root._restoreScroll(path);
    }

    function goUp(): void {
        if (!root.inFolder)
            return;
        VideoLibrary.saveScroll(root._scrollKey(), root._currentScrollY());
        VideoLibrary.goUpFolder();
        root._restoreScroll(root._scrollKey());
    }

    function _playVideo(itemData: var): void {
        if (!root.inFolder) {
            VideoStore.open([itemData], { play: true });
            return;
        }
        const list = VideoLibrary.folderVideos || [];
        const idx = list.findIndex(x => x && x.path === itemData.path);
        if (idx >= 0 && list.length > 0) {
            VideoStore.open(list.slice(idx), { play: true, skipExpand: true });
            return;
        }
        VideoStore.open([itemData], { play: true });
    }

    function _folderCountText(count: int): string {
        return count === 1 ? Translation.tr("1 video") : Translation.tr("%1 videos").arg(count);
    }

    function _itemProgress(path: string, pos: real, dur: real): real {
        if (typeof VideoStore.progress === "function")
            return VideoStore.progress(path);
        return (dur > 0 && pos > 0) ? Math.min(1, pos / dur) : 0;
    }

    function _sortLabel(id: string): string {
        for (let i = 0; i < root.sortOptions.length; i++) {
            if (root.sortOptions[i].id === id)
                return root.sortOptions[i].label;
        }
        return Translation.tr("Recent");
    }

    function _chipActive(opt: var): bool {
        if (opt.isFolder)
            return root.inFolder && VideoLibrary.filter === opt.id;
        return !root.inFolder && VideoLibrary.filter === opt.id;
    }

    Keys.onPressed: event => {
        if (!root.inFolder)
            return;
        if (event.key === Qt.Key_Left && (event.modifiers & Qt.AltModifier)) {
            root.goUp();
            event.accepted = true;
        } else if (event.key === Qt.Key_Backspace) {
            root.goUp();
            event.accepted = true;
        }
    }

    TapHandler {
        acceptedButtons: Qt.BackButton
        onTapped: {
            if (root.inFolder)
                root.goUp();
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.topMargin: root.sidePad
        anchors.bottomMargin: 0
        spacing: 12

        // Header row: title, live count, sort menu, grid/list toggle
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: root.sidePad
            Layout.rightMargin: root.sidePad
            spacing: 10

            StyledText {
                text: Translation.tr("Library")
                font.family: Appearance.font.family.title
                font.pixelSize: 22
                font.variableAxes: VideoStyle.axesTitle
                color: VideoStyle.colText
            }

            Rectangle {
                implicitHeight: 26
                implicitWidth: countLbl.implicitWidth + 18
                radius: VideoStyle.pill(height)
                color: VideoStyle.colSecondaryContainer

                StyledText {
                    id: countLbl
                    anchors.centerIn: parent
                    text: String(root.headerCount)
                    font.family: VideoStyle.family
                    font.pixelSize: 13
                    font.variableAxes: VideoStyle.axesDigits
                    color: VideoStyle.colOnSecondaryContainer
                }
            }

            Item { Layout.fillWidth: true }

            HomePillButton {
                id: sortBtn
                implicitHeight: 36
                kind: "field"
                iconName: "sort"
                label: root._sortLabel(VideoLibrary.sort)
                onClicked: sortPopup.open()
            }

            VideoIconButton {
                size: 36
                iconName: root.isGrid ? "view_list" : "grid_view"
                kind: "tonal"
                tooltipText: root.isGrid ? Translation.tr("List view") : Translation.tr("Grid view")
                onClicked: VideoStore.set("grid", !root.isGrid)
            }
        }

        // Filter chips
        Flickable {
            Layout.fillWidth: true
            Layout.leftMargin: root.sidePad
            Layout.rightMargin: root.sidePad
            implicitHeight: 36
            contentWidth: chipRow.implicitWidth
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Row {
                id: chipRow
                spacing: 8

                Repeater {
                    model: root.filterOptions.length

                    HomePillButton {
                        required property int index
                        readonly property var opt: root.filterOptions[index]
                        readonly property bool active: root._chipActive(opt)
                        implicitHeight: 34
                        kind: active ? "tonal" : "field"
                        iconName: opt.isFolder ? "folder" : ""
                        label: opt.label
                        onClicked: {
                            if (opt.isFolder) {
                                root.enterFolder(opt.id);
                            } else {
                                VideoLibrary.saveScroll(root._scrollKey(), root._currentScrollY());
                                VideoLibrary.currentFolder = "";
                                VideoLibrary.filter = opt.id;
                                root._restoreScroll("__all__");
                            }
                        }
                    }
                }
            }
        }

        // Folder navigation bar (back arrow + clickable breadcrumb)
        RowLayout {
            visible: root.inFolder
            Layout.fillWidth: true
            Layout.leftMargin: root.sidePad
            Layout.rightMargin: root.sidePad
            spacing: 6

            VideoIconButton {
                size: 34
                iconName: "arrow_back"
                iconSize: 18
                kind: "tonal"
                tooltipText: Translation.tr("Back (Alt+Left)")
                onClicked: root.goUp()
            }

            Flickable {
                id: crumbFlick
                Layout.fillWidth: true
                implicitHeight: 34
                contentWidth: crumbRow.implicitWidth
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                onContentWidthChanged: {
                    if (contentWidth > width)
                        contentX = contentWidth - width;
                }

                Row {
                    id: crumbRow
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2

                    Repeater {
                        model: (VideoLibrary.breadcrumbs || []).length

                        Row {
                            required property int index
                            readonly property var crumb: VideoLibrary.breadcrumbs[index]
                            readonly property bool isLast: index === VideoLibrary.breadcrumbs.length - 1
                            spacing: 2

                            MaterialSymbol {
                                visible: index > 0
                                anchors.verticalCenter: parent.verticalCenter
                                text: "chevron_right"
                                iconSize: 16
                                color: VideoStyle.colSubtext
                            }

                            AbstractButton {
                                id: crumbBtn
                                anchors.verticalCenter: parent.verticalCenter
                                implicitHeight: 30
                                implicitWidth: Math.min(220, crumbLbl.implicitWidth + 16)
                                hoverEnabled: true
                                focusPolicy: Qt.TabFocus
                                onClicked: {
                                    if (!isLast)
                                        root.enterFolder(crumb.path);
                                }

                                background: Rectangle {
                                    radius: VideoStyle.pill(height)
                                    color: crumbBtn.hovered && !isLast ? VideoStyle.colFieldHover : "transparent"
                                }

                                contentItem: StyledText {
                                    id: crumbLbl
                                    anchors.verticalCenter: parent.verticalCenter
                                    leftPadding: 8
                                    rightPadding: 8
                                    text: String(crumb.label || "")
                                    elide: Text.ElideMiddle
                                    font.family: VideoStyle.family
                                    font.pixelSize: 13
                                    font.variableAxes: isLast ? VideoStyle.axesStrong : VideoStyle.axesText
                                    color: isLast ? VideoStyle.colText : VideoStyle.colSubtext
                                }

                                HoverHandler {
                                    cursorShape: isLast ? Qt.ArrowCursor : Qt.PointingHandCursor
                                }
                            }
                        }
                    }
                }
            }
        }

        // Notice when library scan hit the 5000-item count limit
        Rectangle {
            visible: VideoLibrary.truncated
            Layout.fillWidth: true
            Layout.leftMargin: root.sidePad
            Layout.rightMargin: root.sidePad
            implicitHeight: truncRow.implicitHeight + 12
            radius: VideoStyle.radiusNormal
            color: VideoStyle.colSecondaryContainer

            RowLayout {
                id: truncRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                spacing: 8

                MaterialSymbol {
                    text: "info"
                    iconSize: 18
                    color: VideoStyle.colOnSecondaryContainer
                }

                StyledText {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: Translation.tr("Showing the first %1 of %2 videos.")
                        .arg((VideoLibrary.items || []).length)
                        .arg(VideoLibrary.totalCount)
                    font.family: VideoStyle.family
                    font.pixelSize: 12
                    font.variableAxes: VideoStyle.axesText
                    color: VideoStyle.colOnSecondaryContainer
                }
            }
        }

        // Empty results message
        Item {
            visible: root.displayEntries.length === 0
            Layout.fillWidth: true
            Layout.fillHeight: true

            ColumnLayout {
                anchors.centerIn: parent
                spacing: 8

                MaterialSymbol {
                    Layout.alignment: Qt.AlignHCenter
                    text: VideoLibrary.loading ? "hourglass_empty" : (root.inFolder ? "folder_open" : "video_library")
                    iconSize: 40
                    color: VideoStyle.colSubtext
                }
                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: VideoLibrary.loading
                        ? Translation.tr("Scanning your folders...")
                        : (root.inFolder ? Translation.tr("No videos in this folder.") : Translation.tr("No videos match this filter."))
                    font.family: VideoStyle.family
                    font.pixelSize: 14
                    font.variableAxes: VideoStyle.axesText
                    color: VideoStyle.colSubtext
                }
            }
        }

        // Grid mode: single model with subfolders first, then direct videos.
        GridView {
            id: gridView
            visible: root.isGrid && root.displayEntries.length > 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.leftMargin: Math.max(0, root.sidePad - root.tilePad)
            Layout.rightMargin: Math.max(0, root.sidePad - root.tilePad)
            bottomMargin: 20
            clip: true
            reuseItems: true
            cacheBuffer: 160
            cellWidth: root.cellW
            cellHeight: root.tileHeight + root.gridGap
            model: root.displayEntries

            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

            delegate: Item {
                id: gridSlot
                required property var modelData
                readonly property bool isFolderEntry: Boolean(modelData && modelData._isFolder)
                width: root.tileOuterWidth
                height: root.tileHeight

                Loader {
                    anchors.fill: parent
                    sourceComponent: gridSlot.isFolderEntry ? folderTileComp : videoTileComp
                    onLoaded: {
                        if (item)
                            item.entry = gridSlot.modelData;
                    }
                    onItemChanged: {
                        if (item)
                            item.entry = gridSlot.modelData;
                    }
                }
            }
        }

        Component {
            id: folderTileComp

            Item {
                id: fTile
                property var entry: ({})
                readonly property var thumbs: root._coverThumbs(entry)
                onEntryChanged: root._requestCovers(entry)
                readonly property real thumbH: Math.round((width - root.tilePad * 2) * 9 / 16)

                Rectangle {
                    anchors.fill: parent
                    radius: VideoStyle.radiusLarge
                    color: fHover.hovered ? Appearance.colors.colLayer2Hover : "transparent"

                    Behavior on color {
                        enabled: !VideoStyle.reducedMotion
                        ColorAnimation { duration: VideoStyle.durationFast }
                    }
                }

                Column {
                    anchors.fill: parent
                    anchors.margins: root.tilePad
                    spacing: 8

                    ClippingRectangle {
                        width: parent.width
                        height: fTile.thumbH
                        radius: VideoStyle.radiusNormal
                        color: VideoStyle.colSecondaryContainer

                        // 2x2 collage when 4 cached thumbnails exist
                        Grid {
                            visible: fTile.thumbs.length >= 4
                            anchors.fill: parent
                            columns: 2
                            rows: 2
                            spacing: 2

                            Repeater {
                                model: 4
                                Image {
                                    required property int index
                                    width: Math.floor((parent.width - 2) / 2)
                                    height: Math.floor((parent.height - 2) / 2)
                                    source: fTile.thumbs[index] ? ("file://" + fTile.thumbs[index]) : ""
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    cache: false
                                    sourceSize: Qt.size(Math.round(width * root.dpr), Math.round(height * root.dpr))
                                }
                            }
                        }

                        // Single cached thumbnail preview when 1-3 exist
                        Image {
                            visible: fTile.thumbs.length > 0 && fTile.thumbs.length < 4
                            anchors.fill: parent
                            source: fTile.thumbs.length > 0 ? ("file://" + fTile.thumbs[0]) : ""
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: false
                            sourceSize: Qt.size(Math.round(width * root.dpr), Math.round(height * root.dpr))
                        }

                        // Fallback folder shape when no thumbnails are cached yet
                        Item {
                            visible: fTile.thumbs.length === 0
                            anchors.fill: parent

                            MaterialShape {
                                anchors.centerIn: parent
                                implicitSize: Math.min(72, Math.max(44, Math.round(fTile.thumbH * 0.56)))
                                shape: fHover.hovered ? MaterialShape.Shape.Cookie12Sided : MaterialShape.Shape.Cookie9Sided
                                color: VideoStyle.colPrimaryContainer

                                MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: "folder"
                                    fill: 1
                                    iconSize: Math.round(parent.implicitSize * 0.52)
                                    color: VideoStyle.colOnPrimaryContainer
                                }
                            }
                        }

                        // Small folder badge when showing cached thumbnails
                        Rectangle {
                            visible: fTile.thumbs.length > 0
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.margins: 8
                            width: 28
                            height: 28
                            radius: VideoStyle.radiusSmall
                            color: VideoStyle.colPill

                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: "folder"
                                fill: 1
                                iconSize: 16
                                color: VideoStyle.colText
                            }
                        }
                    }

                    Column {
                        width: parent.width
                        spacing: 2

                        StyledText {
                            width: parent.width
                            text: String(fTile.entry.name || "")
                            elide: Text.ElideRight
                            font.family: VideoStyle.family
                            font.pixelSize: 14
                            font.variableAxes: VideoStyle.axesStrong
                            color: VideoStyle.colText
                        }

                        StyledText {
                            width: parent.width
                            text: root._folderCountText(Number(fTile.entry.count || 0))
                            elide: Text.ElideRight
                            font.family: VideoStyle.family
                            font.pixelSize: 12
                            font.variableAxes: VideoStyle.axesText
                            color: VideoStyle.colSubtext
                        }
                    }
                }

                HoverHandler { id: fHover; cursorShape: Qt.PointingHandCursor }
                TapHandler {
                    acceptedButtons: Qt.LeftButton
                    onTapped: root.enterFolder(String(fTile.entry.path || ""))
                }
            }
        }

        Component {
            id: videoTileComp

            VideoTile {
                property var entry: ({})
                readonly property var m: VideoLibrary.meta(String(entry.path || ""))
                innerPadding: root.tilePad
                videoPath: String(entry.path || "")
                title: String(entry.title || "")
                folder: String(entry.folder || "")
                duration: Number(entry.dur || (m ? m.dur : 0) || 0)
                videoWidth: Number(entry.w || (m ? m.w : 0) || 0)
                videoHeight: Number(entry.h || (m ? m.h : 0) || 0)
                progressValue: root._itemProgress(videoPath, 0, duration)
                watched: {
                    const _ = VideoStore.historyRev;
                    return typeof VideoStore.isWatched === "function" ? VideoStore.isWatched(videoPath) : false;
                }
                favorite: {
                    const _ = VideoStore.historyRev;
                    return VideoStore.isFavorite(videoPath);
                }
                missing: {
                    const _ = VideoStore.historyRev;
                    return Boolean(entry.missing) || VideoStore.isMissing(videoPath);
                }
                onActivated: root._playVideo(entry)
                onMenuRequested: (gx, gy) => {
                    const local = tileMenu.parent ? tileMenu.parent.mapFromItem(null, gx, gy) : Qt.point(gx, gy);
                    tileMenu.openFor(entry, local.x, local.y);
                }
                onForgetRequested: VideoStore.forget(videoPath)
            }
        }

        // List mode
        ListView {
            id: listView
            visible: !root.isGrid && root.displayEntries.length > 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.leftMargin: root.sidePad
            Layout.rightMargin: root.sidePad
            bottomMargin: 20
            clip: true
            reuseItems: true
            cacheBuffer: 160
            spacing: 4
            model: root.displayEntries

            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

            delegate: Item {
                id: listSlot
                required property var modelData
                readonly property bool isFolderEntry: Boolean(modelData && modelData._isFolder)
                width: listView.width
                height: 62

                Loader {
                    anchors.fill: parent
                    sourceComponent: listSlot.isFolderEntry ? folderRowComp : videoRowComp
                    onLoaded: {
                        if (item)
                            item.entry = listSlot.modelData;
                    }
                    onItemChanged: {
                        if (item)
                            item.entry = listSlot.modelData;
                    }
                }
            }
        }

        Component {
            id: folderRowComp

            Rectangle {
                id: fRow
                property var entry: ({})
                readonly property var thumbs: root._coverThumbs(entry)
                onEntryChanged: root._requestCovers(entry)
                radius: VideoStyle.radiusNormal
                color: frHover.hovered ? Appearance.colors.colLayer2Hover : Appearance.colors.colLayer2

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 12
                    spacing: 12

                    ClippingRectangle {
                        Layout.preferredWidth: 82
                        Layout.preferredHeight: 46
                        radius: VideoStyle.radiusSmall
                        color: VideoStyle.colSecondaryContainer

                        Image {
                            visible: fRow.thumbs.length > 0
                            anchors.fill: parent
                            source: fRow.thumbs.length > 0 ? ("file://" + fRow.thumbs[0]) : ""
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: false
                            sourceSize: Qt.size(Math.round(82 * root.dpr), Math.round(46 * root.dpr))
                        }

                        MaterialSymbol {
                            anchors.centerIn: parent
                            visible: fRow.thumbs.length === 0
                            text: "folder"
                            fill: 1
                            iconSize: 22
                            color: VideoStyle.colOnSecondaryContainer
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1

                        StyledText {
                            Layout.fillWidth: true
                            text: String(fRow.entry.name || "")
                            font.family: VideoStyle.family
                            font.pixelSize: 14
                            font.variableAxes: VideoStyle.axesStrong
                            color: VideoStyle.colText
                            elide: Text.ElideRight
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: root._folderCountText(Number(fRow.entry.count || 0))
                            font.family: VideoStyle.family
                            font.pixelSize: 12
                            font.variableAxes: VideoStyle.axesText
                            color: VideoStyle.colSubtext
                            elide: Text.ElideRight
                        }
                    }

                    MaterialSymbol {
                        text: "chevron_right"
                        iconSize: 20
                        color: VideoStyle.colSubtext
                    }
                }

                HoverHandler { id: frHover; cursorShape: Qt.PointingHandCursor }
                TapHandler {
                    acceptedButtons: Qt.LeftButton
                    onTapped: root.enterFolder(String(fRow.entry.path || ""))
                }
            }
        }

        Component {
            id: videoRowComp

            Rectangle {
                id: listRow
                property var entry: ({})
                readonly property string vPath: String(entry.path || "")
                readonly property var m: VideoLibrary.meta(vPath)
                readonly property real vDur: Number(entry.dur || (m ? m.dur : 0) || 0)
                readonly property int vW: Number(entry.w || (m ? m.w : 0) || 0)
                readonly property int vH: Number(entry.h || (m ? m.h : 0) || 0)
                readonly property bool isMissing: {
                    const _ = VideoStore.historyRev;
                    return Boolean(entry.missing) || VideoStore.isMissing(vPath);
                }
                readonly property string thumbPath: {
                    const _ = VideoLibrary.metaRev;
                    return vPath ? VideoLibrary.thumb(vPath) : "";
                }

                onVPathChanged: {
                    if (vPath && !isMissing && !VideoLibrary.thumb(vPath))
                        VideoLibrary.requestThumb(vPath);
                }

                radius: VideoStyle.radiusNormal
                color: rowHover.hovered ? Appearance.colors.colLayer2Hover : Appearance.colors.colLayer2
                opacity: isMissing ? 0.62 : 1.0

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 12
                    spacing: 12

                    ClippingRectangle {
                        Layout.preferredWidth: 82
                        Layout.preferredHeight: 46
                        radius: VideoStyle.radiusSmall
                        color: VideoStyle.colField

                        Image {
                            anchors.fill: parent
                            source: (!listRow.isMissing && listRow.thumbPath) ? ("file://" + listRow.thumbPath) : ""
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: false
                            sourceSize: Qt.size(Math.round(82 * root.dpr), Math.round(46 * root.dpr))
                            visible: status === Image.Ready
                        }

                        MaterialSymbol {
                            anchors.centerIn: parent
                            visible: !listRow.thumbPath || listRow.isMissing
                            text: listRow.isMissing ? "broken_image" : "movie"
                            iconSize: 18
                            color: VideoStyle.colSubtext
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1

                        StyledText {
                            Layout.fillWidth: true
                            text: listRow.entry.title || listRow.vPath
                            font.family: VideoStyle.family
                            font.pixelSize: 14
                            font.variableAxes: VideoStyle.axesStrong
                            color: VideoStyle.colText
                            elide: Text.ElideRight
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: listRow.isMissing
                                ? Translation.tr("File not found")
                                : (Shapes.folderBaseName(listRow.entry.folder) || listRow.entry.folder || "")
                            font.family: VideoStyle.family
                            font.pixelSize: 12
                            font.variableAxes: VideoStyle.axesText
                            color: listRow.isMissing ? VideoStyle.colError : VideoStyle.colSubtext
                            elide: Text.ElideRight
                        }
                    }

                    StyledText {
                        visible: root.width >= 680
                        text: Shapes.resolutionLabel(listRow.vW, listRow.vH)
                        font.family: VideoStyle.family
                        font.pixelSize: 12
                        font.variableAxes: VideoStyle.axesDigits
                        color: VideoStyle.colSubtext
                    }

                    StyledText {
                        visible: root.width >= 760
                        text: Shapes.formatBytes(listRow.entry.size)
                        font.family: VideoStyle.family
                        font.pixelSize: 12
                        font.variableAxes: VideoStyle.axesText
                        color: VideoStyle.colSubtext
                    }

                    StyledText {
                        Layout.preferredWidth: 52
                        horizontalAlignment: Text.AlignRight
                        text: Shapes.formatDuration(listRow.vDur)
                        font.family: VideoStyle.family
                        font.pixelSize: 12
                        font.variableAxes: VideoStyle.axesDigits
                        color: VideoStyle.colText
                    }

                    VideoIconButton {
                        size: 32
                        iconName: "more_vert"
                        iconSize: 18
                        tooltipText: Translation.tr("More options")
                        onClicked: {
                            const pt = mapToItem(root, 0, height);
                            tileMenu.openFor(listRow.entry, pt.x, pt.y);
                        }
                    }
                }

                HoverHandler { id: rowHover; cursorShape: listRow.isMissing ? Qt.ArrowCursor : Qt.PointingHandCursor }
                TapHandler {
                    acceptedButtons: Qt.LeftButton
                    onTapped: if (!listRow.isMissing) root._playVideo(listRow.entry)
                }
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    onTapped: eventPoint => {
                        const pt = listRow.mapToItem(root, eventPoint.position.x, eventPoint.position.y);
                        tileMenu.openFor(listRow.entry, pt.x, pt.y);
                    }
                }
            }
        }
    }

    // Sort menu popup
    function openSortMenu(): void {
        sortPopup.open();
    }

    function openTileMenu(itemData: var, gx: real, gy: real): void {
        tileMenu.openFor(itemData, gx, gy);
    }

    Popup {
        id: sortPopup
        parent: root
        padding: 6
        implicitWidth: 192
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        onAboutToShow: {
            const pt = sortBtn.mapToItem(root, 0, 0);
            const popW = Math.max(180, sortPopup.implicitWidth);
            sortPopup.x = Math.max(8, Math.min(pt.x + sortBtn.width - popW, root.width - popW - 8));
            sortPopup.y = Math.max(8, pt.y + sortBtn.height + 6);
        }

        background: Rectangle {
            radius: VideoStyle.radiusLarge
            color: Appearance.m3colors.m3surfaceContainerHigh
        }

        contentItem: ColumnLayout {
            implicitWidth: 180
            spacing: 2

            Repeater {
                model: root.sortOptions.length

                AbstractButton {
                    id: sOptBtn
                    required property int index
                    readonly property var opt: root.sortOptions[index]
                    readonly property bool active: VideoLibrary.sort === opt.id
                    Layout.fillWidth: true
                    Layout.preferredHeight: 36
                    hoverEnabled: true
                    onClicked: {
                        VideoLibrary.sort = sOptBtn.opt.id;
                        VideoStore.set("sort", sOptBtn.opt.id);
                        sortPopup.close();
                    }

                    background: Rectangle {
                        radius: VideoStyle.radiusSmall
                        color: sOptBtn.active ? VideoStyle.colSecondaryContainer
                            : sOptBtn.hovered ? VideoStyle.colFieldHover
                            : "transparent"
                    }
                    contentItem: RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        StyledText {
                            Layout.fillWidth: true
                            text: sOptBtn.opt.label
                            font.family: VideoStyle.family
                            font.pixelSize: 13
                            font.variableAxes: sOptBtn.active ? VideoStyle.axesStrong : VideoStyle.axesText
                            color: sOptBtn.active ? VideoStyle.colOnSecondaryContainer : VideoStyle.colText
                        }
                        MaterialSymbol {
                            visible: sOptBtn.active
                            text: "check"
                            iconSize: 16
                            color: VideoStyle.colOnSecondaryContainer
                        }
                    }
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                }
            }
        }
    }

    VideoTileMenu {
        id: tileMenu
        parent: root
    }
}
