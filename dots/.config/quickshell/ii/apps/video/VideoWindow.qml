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
    property bool _syncingVisibility: false
    property string _hyprModeBeforeFs: "0"
    property bool _closingNow: false
    property string _pickerPurpose: ""
    property bool urlSheetOpen: false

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

    function pickFolder(addToLibrary: bool): void {
        root._runPicker("pick-folder", Translation.tr("Open folder"), addToLibrary ? "add-folder" : "open-folder");
    }

    function pickPlaylistFile(): void {
        root._runPicker("pick-file", Translation.tr("Import playlist"), "import-playlist");
    }

    function pickSubtitle(): void {
        root._runPicker("pick-subtitle", Translation.tr("Select subtitle"), "subtitle");
    }

    function pickAudio(): void {
        root._runPicker("pick-audio", Translation.tr("Select audio track"), "audio");
    }

    function openUrlSheet(): void {
        root.urlSheetOpen = true;
    }

    function closeUrlSheet(): void {
        root.urlSheetOpen = false;
        const page = playerLoader.item ?? homeLoader.item;
        if (page)
            page.forceActiveFocus();
    }

    function _runPicker(cmd: string, dialogTitle: string, purpose: string): void {
        if (pickerProc.running)
            return;
        root._pickerPurpose = purpose;
        pickerProc.command = ["python3", VideoStore.libraryScriptPath, cmd, "--title", dialogTitle];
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

        function onViewChanged() {
            if (VideoStore.view === "player") {
                root._awaitingOpen = false;
                VideoLibrary.release();
            }
            gcTimer.restart();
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
                } else if (purpose === "open-folder") {
                    VideoStore.open([lines[0]], { play: true, expand: true });
                } else if (purpose === "add-folder") {
                    const current = (VideoStore.opt("folders") || []).slice();
                    if (current.indexOf(lines[0]) < 0) {
                        current.push(lines[0]);
                        VideoStore.set("folders", current);
                        VideoLibrary.scan(true);
                    }
                    VideoLibrary.openFolder(lines[0]);
                    VideoStore.view = "home";
                    VideoStore.page = "library";
                } else if (purpose === "import-playlist") {
                    if (typeof VideoQueue.importPlaylist === "function")
                        VideoQueue.importPlaylist(lines[0]);
                    else
                        VideoQueue.importM3u(lines[0]);
                } else if (purpose === "subtitle") {
                    if (playerLoader.item && typeof playerLoader.item.loadSubtitleFile === "function")
                        playerLoader.item.loadSubtitleFile(lines[0]);
                } else if (purpose === "audio") {
                    if (playerLoader.item && typeof playerLoader.item.loadAudioFile === "function")
                        playerLoader.item.loadAudioFile(lines[0]);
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
        onActivated: root.pickFolder(false)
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
        active: !root._awaitingOpen && VideoStore.view !== "player"
        asynchronous: false
        focus: active
        source: Qt.resolvedUrl("home/HomeShell.qml")
        onLoaded: {
            if (item && "hostWindow" in item)
                item.hostWindow = root;
            // Loaders are focus scopes: without this the page's keys never arrive.
            if (item)
                item.forceActiveFocus();
        }
    }

    Loader {
        id: playerLoader
        anchors.fill: parent
        active: VideoStore.view === "player"
        asynchronous: false
        focus: active
        source: Qt.resolvedUrl("stage/StagePage.qml")
        onLoaded: {
            if (item && "window" in item)
                item.window = root;
            // Loaders are focus scopes: without this the page's keys never arrive.
            if (item)
                item.forceActiveFocus();
        }
    }

    // URL input side sheet, built only while open.
    Loader {
        id: urlSheetLoader
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: parent.right
        width: Math.min(root.width, Math.max(300, Math.min(360, Math.round(root.width * 0.28))))
        z: 30
        active: root.urlSheetOpen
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
