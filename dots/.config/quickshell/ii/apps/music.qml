//@ pragma UseQApplication
//@ pragma AppId ii-music
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

// ii Música: player standalone Material 3 Expressive.
//   qs -p ~/.config/quickshell/ii/apps/music.qml [ipc call music open|mini|background|quit]

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services
import qs.music

// What lives as long as the app: the player, MPRIS and one of three faces — the window, the
// mini player or the tray icon. Leaving a face destroys it, so its memory comes back.
Scope {
    id: root
    property var window: null
    readonly property bool background: MusicStore.background
    // Started by MusicHandoff to play from the tray: no window until one is asked for, and with it
    // none of the memory that drawing takes.
    property bool lean: MusicHandoff.incoming !== null
    Component.onCompleted: {
        if (root.lean) {
            root.placement = MusicHandoff.incoming.placement || "";
            MusicNav.adoptState(MusicHandoff.incoming.nav);
            // Later: a loader inside its parent's completion has no item yet.
            Qt.callLater(() => MusicStore.background = true);
        } else root.makeWindow();
        MusicStore.start();
        MusicMpris.start();
        root.openRequest(Quickshell.env("II_MUSIC_OPEN") || "");
    }

    // ── Files opened from outside (launch.sh) ───────────────────────────────
    // `listFile`: NUL-separated paths in the runtime folder, deleted once read.
    property var pendingPaths: []
    FileView { id: openFile; blockLoading: true; preload: false; printErrors: false }
    function openRequest(listFile: string): void {
        if (!/\/ii-music-open\.[A-Za-z0-9]+$/.test(listFile)) return;
        openFile.path = listFile;
        const paths = openFile.text().split("\0").filter(p => p.startsWith("/"));
        openFile.path = "";
        Quickshell.execDetached(["rm", "-f", "--", listFile]);
        if (!paths.length) return;
        root.pendingPaths = paths;
        root.playPending();
    }
    // After the saved queue is back, or it would replace what was asked for.
    function playPending(): void {
        if (!root.pendingPaths.length || !MusicStore.sessionRestored) return;
        const paths = root.pendingPaths;
        root.pendingPaths = [];
        MusicPlayer.playFiles(paths);
    }
    Connections {
        target: MusicStore
        function onSessionRestoredChanged() { root.playPending(); }
    }

    MusicSwap { id: swapper }
    Component {
        id: windowComponent
        MusicWindow { onCloseWanted: Qt.callLater(root.quitApp) }
    }
    function makeWindow(): void { if (!root.window) root.window = windowComponent.createObject(root); }
    function dropWindow(): void {
        MusicMix.preview.stop();        // its controls go with the window; the set goes on
        const old = root.window;
        root.window = null;
        if (old) old.destroy();
    }
    // By address, not by type: without a layer-shell compositor PanelWindow does not exist, and
    // naming the mini player here would keep the whole app from opening.
    LazyLoader { id: miniLoader }
    LazyLoader { id: trayLoader }
    Connections {
        target: trayLoader.item
        function onOpenWanted() { root.openWindow(); }
        function onQuitWanted() { root.quitApp(); }
    }

    // ── Faces ────────────────────────────────────────────────────────────────
    property string placement: ""       // where the window was, for the next one
    property bool quitting: false
    readonly property string appName: Qt.application.name
    function openWindow(): void {
        if (swapper.leaving || root.quitting) return;
        root.lean = false;
        MusicStore.background = false;
        MusicStore.miniOpen = false;
        placeReader.running = false;
        // Later: the call may come from a button of the face that goes away.
        Qt.callLater(root.dropFaces);
        if (!root.window) {
            root.makeWindow();
            MusicStore.renewHome();
            const p = root.placement.split(" ");
            if (p.length === 5) Quickshell.execDetached([root.placeScript, "set", String(Quickshell.processId), ...p]);
            else if (Config.options?.musicApp?.openFloating ?? true)
                Quickshell.execDetached([root.placeScript, "center", String(Quickshell.processId),
                    String(Math.round(root.window.width)), String(Math.round(root.window.height))]);
        }
        root.window.raise();
        root.window.requestActivate();
    }
    // To the tray in a fresh process; in this one if that fails.
    function swap(): void {
        if (root.quitting) return;
        Qt.callLater(root.dropFaces);
        swapper.leave({ placement: root.placement }, () => {
            if (!root.leaveWindow(trayLoader, "MusicTray.qml", Translation.tr("Could not keep the app in the system tray")))
                MusicStore.background = false;
        });
    }
    function dropFaces(): void {
        if (!MusicStore.miniOpen) miniLoader.active = false;
        if (!MusicStore.background) trayLoader.active = false;
    }
    // Leaves the window for `loader`; stays put when that face cannot load.
    function leaveWindow(loader, file, failure): bool {
        loader.source = Qt.resolvedUrl("music/chrome/" + file);
        loader.active = true;
        if (!loader.item) {
            loader.active = false;
            MusicStore.toast(failure, "error", "error", "", null);
            return false;
        }
        Qt.callLater(root.dropFaces);
        if (root.window) {
            MusicStore.ambientOpen = false;
            MusicStore.nowPlayingOpen = false;
            MusicNav.keepView();
            placeReader.running = true;
        } else gcTimer.restart();
        return true;
    }
    Connections {
        target: MusicStore
        function onMiniOpenChanged() {
            if (MusicStore.miniOpen) {
                root.lean = false;
                if (root.leaveWindow(miniLoader, "MusicMiniPlayer.qml", Translation.tr("The mini player is not available on this desktop")))
                    MusicStore.background = false;
                else MusicStore.miniOpen = false;
            } else if (!MusicStore.background) root.openWindow();
        }
        function onBackgroundChanged() {
            // The tray names its items after the application. Only while it is there: the name
            // also picks the cache folder that compiled pages are read from.
            Qt.application.name = MusicStore.background ? "ii-music" : root.appName;
            if (MusicStore.background && !root.lean && swapper.possible) {
                MusicStore.miniOpen = false;
                MusicStore.ambientOpen = false;
                MusicStore.nowPlayingOpen = false;
                MusicNav.keepView();
                if (root.window) placeReader.running = true;
                else root.swap();
            } else if (MusicStore.background) {
                if (root.leaveWindow(trayLoader, "MusicTray.qml", Translation.tr("Could not keep the app in the system tray")))
                    MusicStore.miniOpen = false;
                else MusicStore.background = false;
            } else if (!MusicStore.miniOpen) root.openWindow();
        }
    }
    readonly property string placeScript: Directories.scriptPath + "/ytmusic/window-place.sh"
    Process {
        id: placeReader
        command: [root.placeScript, "get", String(Quickshell.processId)]
        stdout: StdioCollector { id: placeText }
        onExited: {
            if (placeText.text.trim()) root.placement = placeText.text.trim();
            if (!MusicStore.miniOpen && !MusicStore.background) return;
            root.dropWindow();
            MusicPlayer.windowVisible = MusicStore.miniOpen;
            gcTimer.restart();
            if (MusicStore.background && !trayLoader.active) root.swap();
        }
    }
    // Twice: the first pass frees what the window owned, the second what that kept alive.
    Timer {
        id: gcTimer
        property bool again: true
        interval: 600
        onTriggered: {
            gc();
            if (again) restart();
            again = !again;
        }
    }

    Connections {
        target: MusicMpris
        function onRaiseRequested() { root.openWindow(); }
    }
    // Closing the window ends the app: the music and every process it started. What keeps the
    // music without a window is minimizing (MusicStore.background).
    function quitApp(): void {
        if (root.quitting) return;      // quitting closes the window too
        root.quitting = true;
        MusicMix.shutdown();
        MusicStore.shutdown();
        if (!MusicMix.backend.daemon.running) return Qt.quit();
        // Quitting kills the mixer outright and leaves what it started behind (a yt-dlp, an
        // ffmpeg writing a set), so it gets a moment to end them.
        if (root.window) root.window.visible = false;
        lastWait.start();
    }
    Timer { id: lastWait; interval: 3000; onTriggered: Qt.quit() }
    Connections {
        target: MusicMix.backend
        function onClosed() { Qt.quit(); }
    }
    IpcHandler {
        target: "music"
        function open(): void { root.openWindow(); }
        // "busy" while the app changes process: launch.sh asks again.
        function openFiles(listFile: string): string {
            if (swapper.leaving || root.quitting) return "busy";
            root.openWindow();
            root.openRequest(listFile);
            return "ok";
        }
        function mini(): void { MusicStore.miniOpen = !MusicStore.miniOpen; }
        function background(): void { MusicStore.background = true; }
        function quit(): void { root.quitApp(); }
        function toggle(): void { MusicPlayer.togglePlay(); }
        function next(): void { MusicPlayer.next(); }
        function previous(): void { MusicPlayer.previous(); }
    }
}
