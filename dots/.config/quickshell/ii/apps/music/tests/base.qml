//@ pragma UseQApplication
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
// Loaded from a temporary standalone root by test_base.py.
import QtQuick
import Quickshell
import qs.modules.common.widgets
import qs.music

ShellRoot {
    id: test
    property var window
    property int stage: 0
    readonly property string mode: Quickshell.env("MUSIC_FAKE") || "live"
    readonly property string expectSource: Quickshell.env("MUSIC_EXPECT_SOURCE") || "online"

    Component.onCompleted: {
        const entry = Qt.createComponent("music.qml");
        if (entry.status !== Component.Ready) {
            console.error(entry.errorString());
            Qt.quit();
            return;
        }
        window = entry.createObject(test).window;
        window.width = 720;
        window.height = 800;
    }

    function contentFits() {
        const shell = window.contentItem.children.find(child => child.pageSubtitle !== undefined);
        return !!shell && shell.width === window.width && shell.height === window.height;
    }

    function findChild(node, name) {
        if (node.objectName === name && node.visible) return node;
        for (let child of node.children) {
            const result = findChild(child, name);
            if (result) return result;
        }
        return null;
    }

    function exerciseCatalog() {
        const catalog = findChild(window.contentItem, "musicCatalog");
        if (!catalog) return false;
        switch (stage) {
        case 1:
            if (!catalog.itemAtIndex(0)) return false;
            const search = findChild(window.contentItem, "musicSearchInput");
            if (!search) return false;
            search.text = "Daft Punk One More Time";
            search.accepted();
            stage++;
            break;
        case 2:
            if (MusicNav.currentPage !== "search" || MusicStore.pageStatus !== "ready") return false;
            const row = catalog.itemAtIndex(0);
            if (!row || !row.item?.videoId) return false;
            row.clicked();
            stage++;
            break;
        case 3:
            if (MusicPlayer.state === "error") {
                console.error("Audio failed");
                return true;
            }
            if (!MusicPlayer.isPlaying || MusicPlayer.positionMs <= 0) return false;
            MusicPlayer.pause();
            MusicNav.go("queue");
            stage++;
            break;
        case 4:
            if (MusicPlayer.state !== "paused" || !catalog.itemAtIndex(0)) return false;
            MusicPlayer.clear();
            MusicNav.back();
            stage++;
            break;
        case 5:
            if (MusicStore.pageStatus !== "ready" || MusicPlayer.hasTrack) return false;
            MusicNav.go("explore");
            stage++;
            break;
        case 6:
            if (MusicStore.pageStatus !== "ready" || !catalog.itemAtIndex(0)) return false;
            console.info("catalog playback OK");
            return true;
        }
        return false;
    }

    Timer {
        running: true
        repeat: true
        interval: 100
        onTriggered: {
            if (!test.window || !MusicStore.preferencesReady) return;
            const status = MusicStore.homeStatus;
            const expectLocal = test.expectSource === "local";
            if (expectLocal) {
                if (!MusicSources.initialized) return;
            } else if (status === "idle" || (status === "loading" && test.mode !== "loading")) {
                return;
            }
            if (!test.contentFits()) {
                console.error("MusicShell does not fill its window");
                Qt.quit();
                return;
            }
            if (test.stage === 0) {
                console.info("base narrow", test.window.width, test.window.minimumWidth, test.window.minimumHeight);
                console.info("base source", MusicSources.current, MusicSources.online, MusicSources.local,
                            MusicStore.sourceStartup, MusicStore.lastSource, status);
                console.info("base state", status, MusicStore.homeError || "none", MusicStore.homeStyle,
                            MusicStore.railCollapsed, MusicStore.muted, MusicStore.volume, MusicStore.historySync);
                console.info("base fonts", MusicStore.fontsReady);
                if (test.mode === "live")
                    console.info("base live", !!MusicStore.account, !!MusicStore.homeData?.sections?.length);
                if (test.mode === "empty" && !expectLocal) {
                    MusicStore.homeStyle = "dock";
                    MusicStore.volume = 0.35;
                    MusicStore.muted = true;
                    MusicStore.railCollapsed = true;
                    MusicStore.historySync = true;
                }
                test.window.width = 1280;
                test.stage++;
                return;
            }
            if (test.mode === "empty" && test.stage++ < 7) return;
            if (test.mode === "live" && !test.exerciseCatalog()) return;
            console.info("base wide", test.window.width);
            test.window.close();
        }
    }
}
