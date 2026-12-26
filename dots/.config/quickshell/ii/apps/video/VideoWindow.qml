pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.video
import qs.modules.common.widgets
import qs.services
import qs.video

ApplicationWindow {
    id: root

    readonly property real screenWidth: Screen.width || 1920
    readonly property real screenHeight: Screen.height || 1080
    readonly property string winStatePath: Directories.appsState ? `${Directories.appsState}/video-window.json` : `${Directories.state}/user/video-window.json`
    readonly property bool hasMediaTitle: Boolean(VideoStore.current && VideoStore.current.title)

    // True from the start when a file was passed, so that Home is not built and thrown away.
    property bool _awaitingOpen: String(Quickshell.env("II_VIDEO_OPEN") ?? "").trim().length > 0
    // The view in memory. Never bound to VideoStore.view: it changes only when the old one has faded out.
    property string _displayedView: String(Quickshell.env("II_VIDEO_OPEN") ?? "").trim().length > 0 ? "player" : "home"
    property real _viewOpacity: 1.0
    property real _viewScale: 1.0
    property bool _geometryTransition: false
    property bool _syncingVisibility: false
    property string _hyprModeBeforeFs: "0"
    property bool _closingNow: false
    property string _pickerPurpose: ""
    property bool urlSheetOpen: false
    property real urlSheetProgress: root.urlSheetOpen ? 1.0 : 0.0

    Behavior on urlSheetProgress {
        enabled: !VideoStyle.reducedMotion
        NumberAnimation {
            duration: root.urlSheetOpen ? VideoStyle.durationEnter : VideoStyle.durationExit
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root.urlSheetOpen ? VideoStyle.curveEnter : VideoStyle.curveExit
        }
    }

    function _focusCurrentView(): void {
        const page = root._displayedView === "player" ? playerLoader.item : homeLoader.item;
        if (page)
            page.forceActiveFocus();
    }

    function _syncView(): void {
        const target = VideoStore.view === "player" ? "player" : "home";
        if (target === "player")
            root._awaitingOpen = false;
        if (VideoStyle.reducedMotion || root._geometryTransition || root._closingNow) {
            viewExitAnim.stop();
            root._showView(target, false);
            return;
        }
        if (target === root._displayedView) {
            viewExitAnim.stop();
            if (root._viewOpacity < 0.999 || Math.abs(root._viewScale - 1.0) > 0.001) {
                viewEnterAnim.startScale = root._viewScale;
                viewEnterAnim.restart();
            }
            return;
        }
        viewEnterAnim.stop();
        viewExitAnim.exitScale = root._displayedView === "home" ? 0.98 : 1.0;
        viewExitAnim.restart();
    }

    function _showView(target: string, animated: bool): void {
        viewEnterAnim.stop();
        viewEnterAnim.startScale = target === "player" ? 1.02 : 0.98;
        root._viewOpacity = animated ? 0.0 : 1.0;
        root._viewScale = animated ? viewEnterAnim.startScale : 1.0;
        root._displayedView = target;
        // Only now: the library must not empty itself while it is still fading out.
        if (target === "player")
            VideoLibrary.release();
        gcTimer.restart();
        Qt.callLater(root._focusCurrentView);
        if (animated)
            viewEnterAnim.restart();
    }

    function _finishViewExit(): void {
        root._showView(VideoStore.view === "player" ? "player" : "home", !VideoStyle.reducedMotion && !root._geometryTransition);
    }

    function _finishViewEnter(): void {
        const target = VideoStore.view === "player" ? "player" : "home";
        if (target !== root._displayedView) {
            root._syncView();
            return;
        }
        Qt.callLater(root._focusCurrentView);
    }

    // Expose dialog/sheet helpers so both home and player pages can invoke them.
    function bringToFront(): void {
        root.show();
        root.raise();
        root.requestActivate();
    }

    function goToPage(id: string): void {
        const p = String(id || "").trim();
        if (p === "player") {
            if (VideoStore.current)
                VideoStore.view = "player";
            return;
        }
        const valid = ["home", "library", "playlists", "settings"];
        if (valid.indexOf(p) >= 0) {
            VideoStore.view = "home";
            VideoStore.page = p;
        }
    }

    function pickFile(): void {
        root._runPicker("pick-files", Translation.tr("Open video"), "open-files");
    }

    // A folder always goes to the library; playing it whole is a button there.
    function pickFolder(): void {
        root._runPicker("pick-folder", Translation.tr("Add folder to library"), "add-folder");
    }

    function pickPlaylistFile(): void {
        root._runPicker("pick-playlist", Translation.tr("Import playlist"), "import-playlist");
    }

    function pickSubtitle(): void {
        root._runPicker("pick-subtitle", Translation.tr("Load subtitle"), "subtitle", true);
    }

    function pickAudio(): void {
        root._runPicker("pick-audio", Translation.tr("Load audio track"), "audio", true);
    }

    function pickQueueFiles(): void {
        root._runPicker("pick-files", Translation.tr("Add videos"), "queue-files", true);
    }

    function pickQueueFolder(): void {
        root._runPicker("pick-folder", Translation.tr("Add folder"), "queue-folder", true);
    }

    function openUrlSheet(): void {
        root.urlSheetOpen = true;
    }

    function closeUrlSheet(): void {
        root.urlSheetOpen = false;
        root._focusCurrentView();
    }

    function _runPicker(cmd: string, dialogTitle: string, purpose: string, besideVideo = false): void {
        if (pickerProc.running)
            return;
        root._pickerPurpose = purpose;
        const command = ["python3", VideoStore.libraryScriptPath, cmd, "--title", dialogTitle];
        const playing = String(VideoStore.current?.path || "");
        if (besideVideo && playing.startsWith("/"))
            command.push("--start", playing.slice(0, playing.lastIndexOf("/")) || "/");
        pickerProc.command = command;
        pickerProc.running = true;
    }

    function _loadWindowSize(): void {
        const raw = winStateFile.text();
        let w = Math.round(Math.min(1320, root.screenWidth * 0.88));
        let h = Math.round(Math.min(800, root.screenHeight * 0.82));
        if (raw && raw.trim().length > 0) {
            try {
                const parsed = JSON.parse(raw);
                if (parsed && typeof parsed.w === "number" && typeof parsed.h === "number") {
                    w = Math.round(Math.max(root.minimumWidth, Math.min(root.screenWidth, parsed.w)));
                    h = Math.round(Math.max(root.minimumHeight, Math.min(root.screenHeight, parsed.h)));
                }
            } catch (e) {}
        }
        root.width = w;
        root.height = h;
    }

    // Hyprland switches its own windows (see window_mode.sh); elsewhere the toolkit asks for it.
    function _applyFullscreen(on: bool): void {
        if (!Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")) {
            root.visibility = on ? Window.FullScreen : Window.Windowed;
            return;
        }
        if (fullscreenProc.running)
            return; // onExited applies the latest wish
        fullscreenProc.entering = on;
        fullscreenProc.command = on
            ? ["bash", Directories.scriptPath + "/video/window_mode.sh", "fullscreen", String(Quickshell.processId)]
            : ["bash", Directories.scriptPath + "/video/window_mode.sh", "unfullscreen", String(Quickshell.processId), root._hyprModeBeforeFs];
        fullscreenProc.running = true;
    }

    Process {
        id: fullscreenProc
        property bool entering: false
        stdout: StdioCollector {
            onStreamFinished: {
                if (fullscreenProc.entering)
                    root._hyprModeBeforeFs = text.trim() === "1" ? "1" : "0";
            }
        }
        onExited: exitCode => {
            if (exitCode !== 0)
                root.visibility = fullscreenProc.entering ? Window.FullScreen : Window.Windowed;
            else if (VideoStore.fullscreen !== fullscreenProc.entering)
                root._applyFullscreen(VideoStore.fullscreen);
        }
    }

    function _saveWindowSize(): void {
        // Persist dimensions only while floating and not in PiP mode.
        if (root.visibility !== Window.Windowed || VideoStore.pip)
            return;
        const payload = JSON.stringify({ w: Math.round(root.width), h: Math.round(root.height) }) + "\n";
        winStateFile.setText(payload);
    }

    visible: true
    title: root.hasMediaTitle ? `${VideoStore.current.title} — ii Video` : "ii Video"
    minimumWidth: VideoStore.pip ? 240 : 380
    minimumHeight: VideoStore.pip ? 100 : 240
    width: 1320
    height: 800
    color: (typeof Appearance.windowColor === "function") ? Appearance.windowColor(VideoStyle.colBackground) : VideoStyle.colBackground

    onClosing: {
        if (root._closingNow)
            return;
        root._closingNow = true;
        root._saveWindowSize();
        VideoStore.flush();
        Qt.quit();
    }

    onVisibilityChanged: {
        if (root._syncingVisibility)
            return;
        const isFs = (root.visibility === Window.FullScreen);
        if (VideoStore.fullscreen !== isFs) {
            root._syncingVisibility = true;
            VideoStore.fullscreen = isFs;
            root._syncingVisibility = false;
        }
    }

    Connections {
        target: VideoStore

        function onFullscreenChanged() {
            root._geometryTransition = true;
            geometrySettleTimer.restart();
            if (root._syncingVisibility)
                return;
            const wantFs = VideoStore.fullscreen;
            const isFs = (root.visibility === Window.FullScreen);
            if (wantFs === isFs)
                return;
            root._syncingVisibility = true;
            root._applyFullscreen(wantFs);
            root._syncingVisibility = false;
        }

        function onPipChanged() {
            root._geometryTransition = true;
            geometrySettleTimer.restart();
        }

        function onViewChanged() {
            root._syncView();
        }

        function onOpenSerialChanged() {
            if (root._awaitingOpen && VideoStore.openSerial > 0)
                root._awaitingOpen = false;
        }
    }

    Component.onCompleted: {
        root._loadWindowSize();
        VideoEngineSetup.ensure();

        const openFile = String(Quickshell.env("II_VIDEO_OPEN") ?? "").trim();
        const openEnqueue = String(Quickshell.env("II_VIDEO_ENQUEUE") ?? "") === "1";
        const initialPage = String(Quickshell.env("II_VIDEO_PAGE") ?? "").trim();

        if (openFile.length > 0) {
            root._awaitingOpen = true;
            VideoStore.view = "player";
            VideoStore.takeOpenRequest(openFile, openEnqueue);
            openFallbackTimer.start();
        } else if (initialPage.length > 0) {
            root.goToPage(initialPage);
        }
    }

    FileView {
        id: winStateFile
        path: root.winStatePath
        printErrors: false
        atomicWrites: true
        blockLoading: true
    }

    // Reclaim memory shortly after switching between home and player views.
    Timer {
        id: gcTimer
        interval: 150
        repeat: false
        onTriggered: gc()
    }

    // Avoid running view fade-through while fullscreen or PiP geometry settles.
    Timer {
        id: geometrySettleTimer
        interval: 260
        repeat: false
        onTriggered: root._geometryTransition = false
    }

    SequentialAnimation {
        id: viewExitAnim
        property real exitScale: 0.98
        ParallelAnimation {
            NumberAnimation {
                target: root
                property: "_viewOpacity"
                to: 0.0
                duration: Math.max(0, Math.round(VideoStyle.durationExit / 2))
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveExit
            }
            NumberAnimation {
                target: root
                property: "_viewScale"
                to: viewExitAnim.exitScale
                duration: Math.max(0, Math.round(VideoStyle.durationExit / 2))
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveExit
            }
        }
        // Lets the empty frame reach the screen: loading the next view holds back whatever was drawn last.
        PauseAnimation { duration: 34 }
        onFinished: root._finishViewExit()
    }

    ParallelAnimation {
        id: viewEnterAnim
        property real startScale: 1.0
        NumberAnimation {
            target: root
            property: "_viewOpacity"
            to: 1.0
            duration: VideoStyle.durationEnter
            easing.type: Easing.BezierSpline
            easing.bezierCurve: VideoStyle.curveEnter
        }
        NumberAnimation {
            target: root
            property: "_viewScale"
            from: viewEnterAnim.startScale
            to: 1.0
            duration: VideoStyle.durationEnter
            easing.type: Easing.BezierSpline
            easing.bezierCurve: VideoStyle.curveEnter
        }
        onFinished: root._finishViewEnter()
    }

    // If II_VIDEO_OPEN pointed to an empty/missing file, fall back to Home.
    Timer {
        id: openFallbackTimer
        interval: 1500
        repeat: false
        onTriggered: {
            if (root._awaitingOpen && !VideoStore.current) {
                root._awaitingOpen = false;
                VideoStore.view = "home";
            }
        }
    }

    Process {
        id: pickerProc
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = String(this.text || "").trim();
                const purpose = root._pickerPurpose;
                root._pickerPurpose = "";
                if (!raw)
                    return;
                const lines = raw.split(/\r?\n/).map(s => s.trim()).filter(Boolean);
                if (lines.length === 0)
                    return;
                if (purpose === "open-files") {
                    VideoStore.open(lines, { play: true });
                } else if (purpose === "queue-files" || purpose === "queue-folder") {
                    VideoStore.open(lines, { enqueue: true, play: false });
                } else if (purpose === "add-folder") {
                    VideoLibrary.addFolder(lines[0]);
                    VideoStore.view = "home";
                    VideoStore.page = "library";
                } else if (purpose === "import-playlist") {
                    if (typeof VideoQueue.importPlaylist === "function")
                        VideoQueue.importPlaylist(lines[0]);
                    else
                        VideoQueue.importM3u(lines[0]);
                } else if (purpose === "subtitle") {
                    playerLoader.item?.playback?.loadSubtitleFile(lines[0]);
                } else if (purpose === "audio") {
                    playerLoader.item?.playback?.loadAudioFile(lines[0]);
                }
            }
        }
    }

    // Global shortcuts
    Shortcut {
        sequence: "Ctrl+O"
        onActivated: root.pickFile()
    }
    Shortcut {
        sequence: "Ctrl+Shift+O"
        onActivated: root.pickFolder()
    }
    Shortcut {
        sequence: "Ctrl+L"
        onActivated: root.openUrlSheet()
    }
    Shortcut {
        sequence: "Ctrl+,"
        onActivated: root.goToPage("settings")
    }
    Shortcut {
        sequence: "Ctrl+W"
        onActivated: root.close()
    }

    // Only one primary view exists in memory at any time.
    Loader {
        id: homeLoader
        anchors.fill: parent
        active: !root._awaitingOpen && root._displayedView === "home"
        asynchronous: false
        focus: active
        opacity: root._viewOpacity
        scale: root._viewScale
        source: Qt.resolvedUrl("home/HomeShell.qml")
        onLoaded: {
            if (item && "hostWindow" in item)
                item.hostWindow = root;
            // Loaders are focus scopes: without this the page's keys never arrive.
            if (item)
                item.forceActiveFocus();
        }

        Binding {
            target: homeLoader.item
            when: homeLoader.item !== null
            property: "sheetInset"
            value: urlSheetLoader.inset
        }
    }

    Loader {
        id: playerLoader
        anchors.fill: parent
        active: root._displayedView === "player"
        asynchronous: false
        focus: active
        opacity: root._viewOpacity
        scale: root._viewScale
        source: Qt.resolvedUrl("stage/StagePage.qml")
        onLoaded: {
            if (item && "window" in item)
                item.window = root;
            // Loaders are focus scopes: without this the page's keys never arrive.
            if (item)
                item.forceActiveFocus();
        }

        Binding {
            target: playerLoader.item
            when: playerLoader.item !== null
            property: "guestSheetOpen"
            value: root.urlSheetOpen
        }
        Binding {
            target: playerLoader.item
            when: playerLoader.item !== null
            property: "guestSheetProgress"
            value: root.urlSheetProgress
        }
    }

    // URL input side sheet, built only while open or sliding out.
    Loader {
        id: urlSheetLoader
        readonly property var home: homeLoader.item
        readonly property real gap: home ? home.pageGap : (root.width < 720 ? 12 : 16)
        // On Home it stands beside the page, under the top bar; over a video, where the player's own sheet goes.
        readonly property bool besidePage: Boolean(home) && root.width >= 900
        readonly property real inset: besidePage ? Math.round(root.urlSheetProgress * (width + gap)) : 0
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: parent.right
        anchors.topMargin: home ? home.sheetTop : gap
        anchors.bottomMargin: home ? home.sheetBottom : gap
        anchors.rightMargin: gap
        width: root.width < 520 ? root.width - gap * 2 : Math.max(320, Math.min(380, Math.round(root.width * 0.28)))
        z: 30
        active: root.urlSheetOpen || root.urlSheetProgress > 0.01
        visible: active
        opacity: root.urlSheetProgress
        transform: Translate {
            x: Math.round((1 - root.urlSheetProgress) * (urlSheetLoader.width + urlSheetLoader.gap))
        }
        asynchronous: false
        source: Qt.resolvedUrl("home/UrlSheet.qml")
        onLoaded: {
            if (!item)
                return;
            item.closeRequested.connect(root.closeUrlSheet);
            item.openRequested.connect(function (url, enqueue) {
                VideoStore.open([url], { enqueue: enqueue, play: !enqueue });
                root.closeUrlSheet();
            });
        }
    }
}
