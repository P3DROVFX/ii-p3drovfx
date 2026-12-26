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
    // A name shown on hover goes away as soon as what it names does.
    readonly property bool tipsAllowed: root._pendingSwap === null && VideoStore.view !== "player"

    // What is listed leaves (viewExitAnim), changes, and the new tiles arrive one after the other.
    // One animation for all of them: tiles are reused, and own animations would weigh on each.
    property bool _ready: false
    property real _viewOpacity: 1.0
    property real _viewShiftX: 0.0
    property real _entranceMs: root._entranceTotal
    property int _entranceFirst: 0
    property var _pendingSwap: null
    readonly property int _entranceStep: 25
    readonly property int _entranceTiles: 16
    readonly property real _entranceTotal: VideoStyle.durationEnter + root._entranceStep * root._entranceTiles
    property string _lastFolder: VideoLibrary.currentFolder
    property string _lastFilter: VideoLibrary.filter
    property string _lastSort: VideoLibrary.sort
    property bool _lastGrid: Boolean(VideoStore.opt("grid"))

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

    function _folderOwnCover(folderPath: string): string {
        if (!folderPath || typeof VideoLibrary.folderCover !== "function")
            return "";
        return String(VideoLibrary.folderCover(folderPath) || "");
    }

    function _coverThumbs(folder: var): var {
        const out = [];
        const n = folder?.covers?.length ?? 0;
        for (let i = 0; i < n; i++) {
            const t = VideoLibrary.thumb(folder.covers[i]);
            if (!t)
                continue;
            // Episodes carry the cover of their series: once is enough.
            if (VideoLibrary.meta(folder.covers[i])?.cover)
                return [t];
            out.push(t);
        }
        return out;
    }

    function _requestCovers(folder: var): void {
        if (folder && folder.path && root._folderOwnCover(String(folder.path)))
            return;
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
    readonly property real tileTextReserve: Math.ceil(tileTitleMetrics.height * 2) + Math.ceil(tileSubMetrics.height) + 12 + root.tilePad * 2
    readonly property real tileHeight: Math.round((root.tileOuterWidth - root.tilePad * 2) * 9 / 16 + root.tileTextReserve)

    FontMetrics {
        id: tileTitleMetrics
        font.family: VideoStyle.family
        font.pixelSize: 14
        font.variableAxes: VideoStyle.axesStrong
    }

    FontMetrics {
        id: tileSubMetrics
        font.family: VideoStyle.family
        font.pixelSize: 12
        font.variableAxes: VideoStyle.axesText
    }

    focus: true

    // How far tile `index` has come in, 0 to 1.
    function entered(index: int): real {
        if (root._entranceMs >= root._entranceTotal)
            return 1;
        const order = Math.max(0, Math.min(index - root._entranceFirst, root._entranceTiles));
        const t = Math.max(0, Math.min(1, (root._entranceMs - order * root._entranceStep) / Math.max(1, VideoStyle.durationEnter)));
        return 1 - Math.pow(1 - t, 3);
    }

    // `change` replaces what is listed, once that has gone; direction: 1 deeper, -1 back, 0 in place.
    function _swapContent(direction: int, change: var): void {
        const waiting = root._pendingSwap;
        root._pendingSwap = null;
        viewExitAnim.stop();
        if (waiting)
            waiting();
        if (VideoStyle.reducedMotion) {
            change();
            return;
        }
        viewEnterAnim.stop();
        root._pendingSwap = change;
        viewExitAnim.shift = -direction * VideoStyle.pageShift / 2;
        viewExitAnim.start();
    }

    function _triggerViewEnter(shiftFromX: real): void {
        viewEnterAnim.stop();
        if (VideoStyle.reducedMotion) {
            root._entranceMs = root._entranceTotal;
            root._viewShiftX = 0;
            root._viewOpacity = 1;
            return;
        }
        root._entranceMs = 0;
        root._viewShiftX = shiftFromX;
        root._viewOpacity = 1;
        // Started when the new tiles exist: building them takes longer than their first frames.
        Qt.callLater(root._startEntrance);
    }

    function _startEntrance(): void {
        const view = root.isGrid ? gridView : listView;
        view.forceLayout();
        const perRow = root.isGrid ? Math.max(1, Math.floor(gridView.width / gridView.cellWidth)) : 1;
        const rowHeight = root.isGrid ? gridView.cellHeight : 66;
        root._entranceFirst = Math.floor(Math.max(0, view.contentY) / rowHeight) * perRow;
        viewEnterAnim.restart();
    }

    SequentialAnimation {
        id: viewExitAnim
        property real shift: 0
        ParallelAnimation {
            NumberAnimation {
                target: root
                property: "_viewOpacity"
                to: 0
                duration: Math.round(VideoStyle.durationExit / 2)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveExit
            }
            NumberAnimation {
                target: root
                property: "_viewShiftX"
                to: viewExitAnim.shift
                duration: Math.round(VideoStyle.durationExit / 2)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveExit
            }
        }
        ScriptAction {
            script: {
                const change = root._pendingSwap;
                root._pendingSwap = null;
                if (change)
                    change();
                // The change may have been none at all: never leave the page empty.
                if (root._viewOpacity < 1)
                    root._triggerViewEnter(0);
            }
        }
    }

    ParallelAnimation {
        id: viewEnterAnim
        NumberAnimation {
            target: root
            property: "_viewShiftX"
            to: 0
            duration: VideoStyle.durationEnter
            easing.type: Easing.BezierSpline
            easing.bezierCurve: VideoStyle.curveEnter
        }
        NumberAnimation {
            target: root
            property: "_entranceMs"
            from: 0
            to: root._entranceTotal
            duration: root._entranceTotal
        }
    }

    Connections {
        target: VideoLibrary
        function onCurrentFolderChanged() {
            const next = VideoLibrary.currentFolder || "";
            if (next === root._lastFolder)
                return;
            const goingDeeper = next.length > 0 && (root._lastFolder.length === 0 || next.indexOf(root._lastFolder) === 0);
            const goingBack = root._lastFolder.length > 0 && (next.length === 0 || root._lastFolder.indexOf(next) === 0);
            root._lastFolder = next;
            if (root._ready)
                root._triggerViewEnter(goingDeeper ? VideoStyle.pageShift : (goingBack ? -VideoStyle.pageShift : VideoStyle.pageShift));
        }
        function onFilterChanged() {
            const next = VideoLibrary.filter || "";
            if (next === root._lastFilter)
                return;
            root._lastFilter = next;
            if (root._ready && !root.inFolder)
                root._triggerViewEnter(0);
        }
        function onSortChanged() {
            const next = VideoLibrary.sort || "";
            if (next === root._lastSort)
                return;
            root._lastSort = next;
            if (root._ready)
                root._triggerViewEnter(0);
        }
    }

    onIsGridChanged: {
        if (root.isGrid === root._lastGrid)
            return;
        root._lastGrid = root.isGrid;
        if (root._ready)
            root._triggerViewEnter(0);
    }

    Component.onCompleted: {
        root._triggerViewEnter(0);
        Qt.callLater(function () { root._ready = true; });
    }

    Component.onDestruction: {
        viewExitAnim.stop();
        viewEnterAnim.stop();
    }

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
        const here = VideoLibrary.currentFolder;
        root._swapContent(here.length > path.length ? -1 : 1, () => {
            VideoLibrary.openFolder(path);
            root._restoreScroll(path);
        });
    }

    function goUp(): void {
        if (!root.inFolder)
            return;
        VideoLibrary.saveScroll(root._scrollKey(), root._currentScrollY());
        root._swapContent(-1, () => {
            VideoLibrary.goUpFolder();
            root._restoreScroll(root._scrollKey());
        });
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

                Behavior on implicitWidth {
                    enabled: root._ready && !VideoStyle.reducedMotion
                    NumberAnimation {
                        duration: VideoStyle.durationSmall
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveSmall
                    }
                }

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
                onClicked: root._swapContent(0, () => VideoStore.set("grid", !root.isGrid))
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
                        morphOnPress: active
                        iconName: opt.isFolder ? "folder" : ""
                        label: opt.label
                        onClicked: {
                            if (opt.isFolder) {
                                root.enterFolder(opt.id);
                            } else {
                                VideoLibrary.saveScroll(root._scrollKey(), root._currentScrollY());
                                root._swapContent(0, () => {
                                    VideoLibrary.currentFolder = "";
                                    VideoLibrary.filter = opt.id;
                                    root._restoreScroll("__all__");
                                });
                            }
                        }
                    }
                }

                HomePillButton {
                    implicitHeight: 34
                    kind: "field"
                    iconName: "create_new_folder"
                    label: Translation.tr("Add folder")
                    onClicked: if (root.shell) root.shell.addFolder()
                }
            }
        }

        // Folder navigation bar (back arrow + clickable breadcrumb) with slide/fade
        Item {
            id: crumbSlot
            Layout.fillWidth: true
            Layout.leftMargin: root.sidePad
            Layout.rightMargin: root.sidePad
            Layout.preferredHeight: root.inFolder ? 36 : 0
            clip: true
            visible: Layout.preferredHeight > 0 || root.inFolder

            Behavior on Layout.preferredHeight {
                enabled: root._ready && !VideoStyle.reducedMotion
                NumberAnimation {
                    duration: VideoStyle.durationDefault
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: VideoStyle.curveDefault
                }
            }

            RowLayout {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                opacity: root.inFolder ? 1.0 : 0.0
                transform: Translate {
                    x: root.inFolder ? 0 : -12
                    Behavior on x {
                        enabled: root._ready && !VideoStyle.reducedMotion
                        NumberAnimation {
                            duration: VideoStyle.durationDefault
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: VideoStyle.curveDefault
                        }
                    }
                }
                Behavior on opacity {
                    enabled: root._ready && !VideoStyle.reducedMotion
                    NumberAnimation {
                        duration: VideoStyle.durationFast
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveFast
                    }
                }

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
                                        Behavior on color {
                                            enabled: !VideoStyle.reducedMotion
                                            ColorAnimation {
                                                duration: VideoStyle.durationFast
                                                easing.type: Easing.BezierSpline
                                                easing.bezierCurve: VideoStyle.curveFast
                                            }
                                        }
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

                                    Loader {
                                        active: crumbBtn.hovered && root.tipsAllowed && !tileMenu.opened && String(crumb.label || "").length > 0
                                        sourceComponent: VideoToolTip {
                                            target: crumbBtn
                                            active: true
                                            text: String(crumb.label || "")
                                            side: "bottom"
                                            delay: 500
                                            maxTextWidth: 420
                                        }
                                    }

                                    HoverHandler {
                                        cursorShape: isLast ? Qt.ArrowCursor : Qt.PointingHandCursor
                                    }
                                }
                            }
                        }
                    }
                }

                HomePillButton {
                    visible: root.displayEntries.length > 0
                    implicitHeight: 34
                    kind: "tonal"
                    iconName: "play_arrow"
                    iconFill: 1
                    label: Translation.tr("Play all")
                    onClicked: VideoStore.open([VideoLibrary.currentFolder], { play: true, expand: true })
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

        // Animated view container (folder slide / filter fade-through / grid-list cross-fade)
        Item {
            id: viewStage
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            opacity: root._viewOpacity
            transform: Translate {
                x: root._viewShiftX
            }

            // Empty results message with staggered shape & text
            Item {
                id: emptyWrap
                anchors.fill: parent
                visible: root.displayEntries.length === 0

                property bool _shown: false
                onVisibleChanged: {
                    if (visible) {
                        if (VideoStyle.reducedMotion) {
                            _shown = true;
                        } else {
                            _shown = false;
                            Qt.callLater(function () { if (emptyWrap.visible) emptyWrap._shown = true; });
                        }
                    } else {
                        _shown = false;
                    }
                }
                Component.onCompleted: {
                    if (visible)
                        _shown = VideoStyle.reducedMotion ? true : false;
                    if (visible && !VideoStyle.reducedMotion)
                        Qt.callLater(function () { if (emptyWrap.visible) emptyWrap._shown = true; });
                }

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 10

                    MaterialShape {
                        Layout.alignment: Qt.AlignHCenter
                        implicitSize: 76
                        shape: MaterialShape.Shape.Cookie7Sided
                        color: VideoStyle.colSecondaryContainer
                        opacity: emptyWrap._shown ? 1.0 : 0.0
                        scale: emptyWrap._shown ? 1.0 : 0.85

                        Behavior on opacity {
                            enabled: !VideoStyle.reducedMotion
                            NumberAnimation {
                                duration: VideoStyle.durationEnter
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: VideoStyle.curveEnter
                            }
                        }
                        Behavior on scale {
                            enabled: !VideoStyle.reducedMotion
                            NumberAnimation {
                                duration: VideoStyle.durationEnter
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: VideoStyle.curveEnter
                            }
                        }

                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: VideoLibrary.loading ? "hourglass_empty" : (root.inFolder ? "folder_open" : "video_library")
                            iconSize: 34
                            color: VideoStyle.colOnSecondaryContainer
                        }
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
                        opacity: emptyWrap._shown ? 1.0 : 0.0
                        transform: Translate {
                            y: emptyWrap._shown ? 0 : 12
                            Behavior on y {
                                enabled: !VideoStyle.reducedMotion
                                NumberAnimation {
                                    duration: VideoStyle.durationEnter
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: VideoStyle.curveEnter
                                }
                            }
                        }
                        Behavior on opacity {
                            enabled: !VideoStyle.reducedMotion
                            NumberAnimation {
                                duration: VideoStyle.durationEnter
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: VideoStyle.curveEnter
                            }
                        }
                    }
                }
            }

            // Grid mode: single model with subfolders first, then direct videos.
            GridView {
                id: gridView
                anchors.fill: parent
                anchors.leftMargin: Math.max(0, root.sidePad - root.tilePad)
                anchors.rightMargin: Math.max(0, root.sidePad - root.tilePad)
                visible: root.isGrid && root.displayEntries.length > 0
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
                    required property int index
                    required property var modelData
                    readonly property bool isFolderEntry: Boolean(modelData && modelData._isFolder)
                    readonly property real entered: root.entered(index)

                    width: root.tileOuterWidth
                    height: root.tileHeight
                    opacity: entered
                    transform: Translate { y: 16 * (1 - gridSlot.entered) }

                    onModelDataChanged: {
                        if (gridSlotContent.item)
                            gridSlotContent.item.entry = gridSlot.modelData;
                    }

                    Loader {
                        id: gridSlotContent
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

            // List mode
            ListView {
                id: listView
                anchors.fill: parent
                anchors.leftMargin: root.sidePad
                anchors.rightMargin: root.sidePad
                visible: !root.isGrid && root.displayEntries.length > 0
                bottomMargin: 20
                clip: true
                reuseItems: true
                cacheBuffer: 160
                spacing: 4
                model: root.displayEntries

                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                delegate: Item {
                    id: listSlot
                    required property int index
                    required property var modelData
                    readonly property bool isFolderEntry: Boolean(modelData && modelData._isFolder)
                    readonly property real entered: root.entered(index)

                    width: listView.width
                    height: 62
                    opacity: entered
                    transform: Translate { y: 16 * (1 - listSlot.entered) }

                    onModelDataChanged: {
                        if (listSlotContent.item)
                            listSlotContent.item.entry = listSlot.modelData;
                    }

                    Loader {
                        id: listSlotContent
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
        }
    }

    Component {
        id: folderTileComp

        Item {
            id: fTile
            property var entry: ({})
            property bool _ready: false
            readonly property string fPath: String(entry.path || "")
            readonly property string fName: String(entry.name || "")
            readonly property string ownCover: root._folderOwnCover(fPath)
            readonly property var thumbs: ownCover ? [] : root._coverThumbs(entry)
            readonly property real thumbH: Math.round((width - root.tilePad * 2) * 9 / 16)

            onEntryChanged: root._requestCovers(entry)
            Component.onCompleted: Qt.callLater(function () { fTile._ready = true; })

            scale: fTap.pressed ? 0.98 : 1.0
            Behavior on scale {
                enabled: fTile._ready && !VideoStyle.reducedMotion
                NumberAnimation {
                    duration: VideoStyle.durationSmall
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: VideoStyle.curveSmall
                }
            }

            Rectangle {
                anchors.fill: parent
                radius: VideoStyle.radiusLarge
                color: fHover.hovered ? Appearance.colors.colLayer2Hover : "transparent"

                Behavior on color {
                    enabled: fTile._ready && !VideoStyle.reducedMotion
                    ColorAnimation {
                        duration: VideoStyle.durationFast
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveFast
                    }
                }
            }

            Column {
                anchors.fill: parent
                anchors.margins: root.tilePad
                spacing: 8

                ClippingRectangle {
                    id: fFrame
                    width: parent.width
                    height: fTile.thumbH
                    radius: fHover.hovered ? VideoStyle.radiusSmall : VideoStyle.radiusLarge
                    color: VideoStyle.colSecondaryContainer

                    Behavior on radius {
                        enabled: fTile._ready && !VideoStyle.reducedMotion
                        NumberAnimation {
                            duration: VideoStyle.durationDefault
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: VideoStyle.curveDefault
                        }
                    }

                    // Folder's own cover image when present (folder.jpg, cover.png, ...)
                    Image {
                        visible: fTile.ownCover.length > 0
                        anchors.fill: parent
                        source: fTile.ownCover ? ("file://" + fTile.ownCover) : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: false
                        retainWhileLoading: true
                        sourceSize: Qt.size(Shapes.decodeSize(width * root.dpr), Shapes.decodeSize(height * root.dpr))
                        scale: fHover.hovered ? 1.05 : 1.0

                        Behavior on scale {
                            enabled: fTile._ready && !VideoStyle.reducedMotion
                            NumberAnimation {
                                duration: VideoStyle.durationDefault
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: VideoStyle.curveDefault
                            }
                        }
                    }

                    // 2x2 collage when 4 cached thumbnails exist and no own cover
                    Grid {
                        visible: fTile.ownCover.length === 0 && fTile.thumbs.length >= 4
                        anchors.fill: parent
                        columns: 2
                        rows: 2
                        spacing: fHover.hovered ? 4 : 2

                        Behavior on spacing {
                            enabled: fTile._ready && !VideoStyle.reducedMotion
                            NumberAnimation {
                                duration: VideoStyle.durationDefault
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: VideoStyle.curveDefault
                            }
                        }

                        Repeater {
                            model: 4
                            Image {
                                required property int index
                                width: Math.floor((parent.width - parent.spacing) / 2)
                                height: Math.floor((parent.height - parent.spacing) / 2)
                                source: fTile.thumbs[index] ? ("file://" + fTile.thumbs[index]) : ""
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                cache: false
                                retainWhileLoading: true
                                sourceSize: Qt.size(Shapes.decodeSize(width * root.dpr), Shapes.decodeSize(height * root.dpr))
                                scale: fHover.hovered ? 1.04 : 1.0

                                Behavior on scale {
                                    enabled: fTile._ready && !VideoStyle.reducedMotion
                                    NumberAnimation {
                                        duration: VideoStyle.durationDefault
                                        easing.type: Easing.BezierSpline
                                        easing.bezierCurve: VideoStyle.curveDefault
                                    }
                                }
                            }
                        }
                    }

                    // Single cached thumbnail preview when 1-3 exist and no own cover
                    Image {
                        visible: fTile.ownCover.length === 0 && fTile.thumbs.length > 0 && fTile.thumbs.length < 4
                        anchors.fill: parent
                        source: fTile.thumbs.length > 0 ? ("file://" + fTile.thumbs[0]) : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: false
                        retainWhileLoading: true
                        sourceSize: Qt.size(Shapes.decodeSize(width * root.dpr), Shapes.decodeSize(height * root.dpr))
                        scale: fHover.hovered ? 1.05 : 1.0

                        Behavior on scale {
                            enabled: fTile._ready && !VideoStyle.reducedMotion
                            NumberAnimation {
                                duration: VideoStyle.durationDefault
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: VideoStyle.curveDefault
                            }
                        }
                    }

                    // Fallback folder shape when no thumbnails or cover exist
                    Item {
                        visible: fTile.ownCover.length === 0 && fTile.thumbs.length === 0
                        anchors.fill: parent

                        MaterialShape {
                            anchors.centerIn: parent
                            implicitSize: Math.min(72, Math.max(44, Math.round(fTile.thumbH * 0.56)))
                            shape: fHover.hovered ? MaterialShape.Shape.Cookie12Sided : MaterialShape.Shape.Cookie9Sided
                            color: VideoStyle.colPrimaryContainer
                            scale: fHover.hovered ? 1.06 : 1.0

                            Behavior on scale {
                                enabled: fTile._ready && !VideoStyle.reducedMotion
                                NumberAnimation {
                                    duration: VideoStyle.durationDefault
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: VideoStyle.curveDefault
                                }
                            }

                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: fHover.hovered ? "folder_open" : "folder"
                                fill: 1
                                iconSize: Math.round(parent.implicitSize * 0.52)
                                color: VideoStyle.colOnPrimaryContainer
                            }
                        }
                    }

                    // Small folder badge when showing cover or cached thumbnails
                    Rectangle {
                        visible: fTile.ownCover.length > 0 || fTile.thumbs.length > 0
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.margins: 8
                        width: 28
                        height: 28
                        radius: fHover.hovered ? VideoStyle.pill(height) : VideoStyle.radiusSmall
                        color: VideoStyle.colPill

                        Behavior on radius {
                            enabled: fTile._ready && !VideoStyle.reducedMotion
                            NumberAnimation {
                                duration: VideoStyle.durationSmall
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: VideoStyle.curveSmall
                            }
                        }

                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: fHover.hovered ? "folder_open" : "folder"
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
                        id: fTitleTxt
                        width: parent.width
                        text: fTile.fName
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        verticalAlignment: Text.AlignTop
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

            Loader {
                active: fHover.hovered && root.tipsAllowed && !tileMenu.opened && !gridView.moving && !gridView.dragging && fTile.fName.length > 0
                sourceComponent: VideoToolTip {
                    target: fTitleTxt
                    active: true
                    text: fTile.fName
                    side: "below"
                    delay: 500
                    maxTextWidth: 420
                }
            }

            HoverHandler { id: fHover; cursorShape: Qt.PointingHandCursor }
            TapHandler {
                id: fTap
                acceptedButtons: Qt.LeftButton
                onTapped: root.enterFolder(fTile.fPath)
            }
        }
    }

    Component {
        id: videoTileComp

        VideoTile {
            property var entry: ({})
            readonly property var m: VideoLibrary.meta(String(entry.path || ""))
            innerPadding: root.tilePad
            tooltipAllowed: !tileMenu.opened && !gridView.moving && !gridView.dragging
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

    Component {
        id: folderRowComp

        Rectangle {
            id: fRow
            property var entry: ({})
            property bool _ready: false
            readonly property string fPath: String(entry.path || "")
            readonly property string fName: String(entry.name || "")
            readonly property string ownCover: root._folderOwnCover(fPath)
            readonly property var thumbs: ownCover ? [] : root._coverThumbs(entry)

            onEntryChanged: root._requestCovers(entry)
            Component.onCompleted: Qt.callLater(function () { fRow._ready = true; })

            radius: VideoStyle.radiusNormal
            color: frHover.hovered ? Appearance.colors.colLayer2Hover : Appearance.colors.colLayer2
            scale: frTap.pressed ? 0.99 : 1.0

            Behavior on color {
                enabled: fRow._ready && !VideoStyle.reducedMotion
                ColorAnimation {
                    duration: VideoStyle.durationFast
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: VideoStyle.curveFast
                }
            }
            Behavior on scale {
                enabled: fRow._ready && !VideoStyle.reducedMotion
                NumberAnimation {
                    duration: VideoStyle.durationSmall
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: VideoStyle.curveSmall
                }
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 8
                anchors.rightMargin: 12
                spacing: 12
                transform: Translate {
                    x: frHover.hovered ? 4 : 0
                    Behavior on x {
                        enabled: fRow._ready && !VideoStyle.reducedMotion
                        NumberAnimation {
                            duration: VideoStyle.durationFast
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: VideoStyle.curveFast
                        }
                    }
                }

                ClippingRectangle {
                    Layout.preferredWidth: 82
                    Layout.preferredHeight: 46
                    radius: frHover.hovered ? VideoStyle.radiusNormal : VideoStyle.radiusSmall
                    color: VideoStyle.colSecondaryContainer

                    Behavior on radius {
                        enabled: fRow._ready && !VideoStyle.reducedMotion
                        NumberAnimation {
                            duration: VideoStyle.durationFast
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: VideoStyle.curveFast
                        }
                    }

                    Image {
                        visible: fRow.ownCover.length > 0 || fRow.thumbs.length > 0
                        anchors.fill: parent
                        source: fRow.ownCover ? ("file://" + fRow.ownCover) : (fRow.thumbs.length > 0 ? ("file://" + fRow.thumbs[0]) : "")
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: false
                        sourceSize: Qt.size(Math.round(82 * root.dpr), Math.round(46 * root.dpr))
                        scale: frHover.hovered ? 1.05 : 1.0
                        Behavior on scale {
                            enabled: fRow._ready && !VideoStyle.reducedMotion
                            NumberAnimation {
                                duration: VideoStyle.durationDefault
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: VideoStyle.curveDefault
                            }
                        }
                    }

                    MaterialSymbol {
                        anchors.centerIn: parent
                        visible: fRow.ownCover.length === 0 && fRow.thumbs.length === 0
                        text: frHover.hovered ? "folder_open" : "folder"
                        fill: 1
                        iconSize: 22
                        color: VideoStyle.colOnSecondaryContainer
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1

                    StyledText {
                        id: frTitleTxt
                        Layout.fillWidth: true
                        text: fRow.fName
                        wrapMode: Text.Wrap
                        maximumLineCount: 1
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

            Loader {
                active: frHover.hovered && root.tipsAllowed && !tileMenu.opened && !listView.moving && !listView.dragging && fRow.fName.length > 0
                sourceComponent: VideoToolTip {
                    target: frTitleTxt
                    active: true
                    text: fRow.fName
                    side: "below"
                    delay: 500
                    maxTextWidth: 420
                }
            }

            HoverHandler { id: frHover; cursorShape: Qt.PointingHandCursor }
            TapHandler {
                id: frTap
                acceptedButtons: Qt.LeftButton
                onTapped: root.enterFolder(fRow.fPath)
            }
        }
    }

    Component {
        id: videoRowComp

        Rectangle {
            id: listRow
            property var entry: ({})
            property bool _ready: false
            readonly property string vPath: String(entry.path || "")
            readonly property string fullTipText: Shapes.fileBaseName(vPath) || String(entry.title || "")
            readonly property var m: VideoLibrary.meta(vPath)
            readonly property real vDur: Number(entry.dur || (m ? m.dur : 0) || 0)
            readonly property int vW: Number(entry.w || (m ? m.w : 0) || 0)
            readonly property int vH: Number(entry.h || (m ? m.h : 0) || 0)
            readonly property bool unreadable: VideoLibrary.unreadable(vPath)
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
            Component.onCompleted: Qt.callLater(function () { listRow._ready = true; })

            radius: VideoStyle.radiusNormal
            color: rowHover.hovered ? Appearance.colors.colLayer2Hover : Appearance.colors.colLayer2
            opacity: isMissing ? 0.62 : 1.0
            scale: rowTap.pressed && !isMissing ? 0.99 : 1.0

            Behavior on color {
                enabled: listRow._ready && !VideoStyle.reducedMotion
                ColorAnimation {
                    duration: VideoStyle.durationFast
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: VideoStyle.curveFast
                }
            }
            Behavior on scale {
                enabled: listRow._ready && !VideoStyle.reducedMotion
                NumberAnimation {
                    duration: VideoStyle.durationSmall
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: VideoStyle.curveSmall
                }
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 8
                anchors.rightMargin: 12
                spacing: 12
                transform: Translate {
                    x: rowHover.hovered ? 4 : 0
                    Behavior on x {
                        enabled: listRow._ready && !VideoStyle.reducedMotion
                        NumberAnimation {
                            duration: VideoStyle.durationFast
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: VideoStyle.curveFast
                        }
                    }
                }

                ClippingRectangle {
                    Layout.preferredWidth: 82
                    Layout.preferredHeight: 46
                    radius: rowHover.hovered ? VideoStyle.radiusNormal : VideoStyle.radiusSmall
                    color: VideoStyle.colField

                    Behavior on radius {
                        enabled: listRow._ready && !VideoStyle.reducedMotion
                        NumberAnimation {
                            duration: VideoStyle.durationFast
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: VideoStyle.curveFast
                        }
                    }

                    Image {
                        anchors.fill: parent
                        source: (!listRow.isMissing && listRow.thumbPath) ? ("file://" + listRow.thumbPath) : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: false
                        sourceSize: Qt.size(Math.round(82 * root.dpr), Math.round(46 * root.dpr))
                        visible: status === Image.Ready
                        scale: rowHover.hovered && !listRow.isMissing ? 1.05 : 1.0
                        Behavior on scale {
                            enabled: listRow._ready && !VideoStyle.reducedMotion
                            NumberAnimation {
                                duration: VideoStyle.durationDefault
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: VideoStyle.curveDefault
                            }
                        }
                    }

                    MaterialSymbol {
                        anchors.centerIn: parent
                        visible: !listRow.thumbPath || listRow.isMissing
                        text: listRow.isMissing || listRow.unreadable ? "broken_image" : (rowHover.hovered ? "play_arrow" : "movie")
                        fill: rowHover.hovered && !listRow.isMissing ? 1 : 0
                        iconSize: 18
                        color: VideoStyle.colSubtext
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1

                    StyledText {
                        id: vrTitleTxt
                        Layout.fillWidth: true
                        text: listRow.entry.title || listRow.vPath
                        wrapMode: Text.Wrap
                        maximumLineCount: 1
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
                            : listRow.unreadable ? Translation.tr("Damaged or incomplete file")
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

            Loader {
                active: rowHover.hovered && root.tipsAllowed && !tileMenu.opened && !listView.moving && !listView.dragging && listRow.fullTipText.length > 0
                sourceComponent: VideoToolTip {
                    target: vrTitleTxt
                    active: true
                    text: listRow.fullTipText
                    side: "below"
                    delay: 500
                    maxTextWidth: 420
                }
            }

            HoverHandler { id: rowHover; cursorShape: listRow.isMissing ? Qt.ArrowCursor : Qt.PointingHandCursor }
            TapHandler {
                id: rowTap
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
        transformOrigin: Item.TopRight
        property int _openSeq: 0

        onAboutToShow: {
            const pt = sortBtn.mapToItem(root, 0, 0);
            const popW = Math.max(180, sortPopup.implicitWidth);
            sortPopup.x = Math.max(8, Math.min(pt.x + sortBtn.width - popW, root.width - popW - 8));
            sortPopup.y = Math.max(8, Math.min(pt.y + sortBtn.height + 6, root.height - sortPopup.implicitHeight - 8));
            sortPopup._openSeq = sortPopup._openSeq + 1;
        }

        enter: Transition {
            enabled: !VideoStyle.reducedMotion
            ParallelAnimation {
                NumberAnimation {
                    property: "opacity"
                    from: 0.0
                    to: 1.0
                    duration: VideoStyle.durationEnter
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: VideoStyle.curveEnter
                }
                NumberAnimation {
                    property: "scale"
                    from: 0.86
                    to: 1.0
                    duration: VideoStyle.durationEnter
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: VideoStyle.curveEnter
                }
            }
        }

        exit: Transition {
            enabled: !VideoStyle.reducedMotion
            ParallelAnimation {
                NumberAnimation {
                    property: "opacity"
                    to: 0.0
                    duration: VideoStyle.durationExit
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: VideoStyle.curveExit
                }
                NumberAnimation {
                    property: "scale"
                    to: 0.94
                    duration: VideoStyle.durationExit
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: VideoStyle.curveExit
                }
            }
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
                    readonly property bool isFirst: index === 0
                    readonly property bool isLast: index === root.sortOptions.length - 1
                    property real _enterX: 0
                    property real _enterOpacity: 1

                    Layout.fillWidth: true
                    Layout.preferredHeight: 36
                    hoverEnabled: true
                    opacity: _enterOpacity
                    transform: Translate { x: sOptBtn._enterX }

                    SequentialAnimation {
                        id: sStagger
                        PauseAnimation { duration: sOptBtn.index * 15 }
                        ParallelAnimation {
                            NumberAnimation {
                                target: sOptBtn
                                property: "_enterX"
                                from: 8
                                to: 0
                                duration: VideoStyle.durationEnter
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: VideoStyle.curveEnter
                            }
                            NumberAnimation {
                                target: sOptBtn
                                property: "_enterOpacity"
                                from: 0
                                to: 1
                                duration: VideoStyle.durationFast
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: VideoStyle.curveFast
                            }
                        }
                    }

                    Connections {
                        target: sortPopup
                        function on_OpenSeqChanged() {
                            sStagger.stop();
                            if (VideoStyle.reducedMotion) {
                                sOptBtn._enterX = 0;
                                sOptBtn._enterOpacity = 1;
                            } else {
                                sOptBtn._enterX = 8;
                                sOptBtn._enterOpacity = 0;
                                sStagger.start();
                            }
                        }
                    }

                    onClicked: {
                        const id = sOptBtn.opt.id;
                        root._swapContent(0, () => {
                            VideoLibrary.sort = id;
                            VideoStore.set("sort", id);
                        });
                        sortPopup.close();
                    }

                    background: Rectangle {
                        readonly property real outerR: VideoStyle.roundingScale === 0 ? 0 : Math.max(8, VideoStyle.radiusLarge - 6)
                        readonly property real innerR: VideoStyle.roundingScale === 0 ? 0 : 6
                        topLeftRadius: sOptBtn.isFirst ? outerR : innerR
                        topRightRadius: sOptBtn.isFirst ? outerR : innerR
                        bottomLeftRadius: sOptBtn.isLast ? outerR : innerR
                        bottomRightRadius: sOptBtn.isLast ? outerR : innerR
                        color: sOptBtn.active ? VideoStyle.colSecondaryContainer
                            : sOptBtn.hovered ? VideoStyle.colFieldHover
                            : "transparent"

                        Behavior on color {
                            enabled: !VideoStyle.reducedMotion
                            ColorAnimation {
                                duration: VideoStyle.durationFast
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: VideoStyle.curveFast
                            }
                        }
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
