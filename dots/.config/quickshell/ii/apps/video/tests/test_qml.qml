import QtQuick
import Quickshell
import qs.video

Item {
    id: root
    property int fails: 0
    property int passes: 0
    property list<url> sampleUrls: ["file:///tmp/u1.mp4", "file:///tmp/u2.mp4"]
    property string videosDir: Quickshell.env("TEST_VIDEOS_DIR")
    property int libPhase: 0

    function check(name, cond) {
        if (cond) {
            passes++;
            console.log("PASS " + name);
        } else {
            fails++;
            console.log("FAIL " + name);
        }
    }

    VideoMpris {
        id: mprisProbe
        engine: fakeEngine
    }

    QtObject {
        id: fakeEngine
        property bool playing: false
        property bool paused: false
        property bool seekable: true
        property double position: 12.5
        property double duration: 100
        property double volume: 80
        property double speed: 1.25
        signal seeked()
        function play() {}
        function pause() {}
        function togglePause() {}
        function seek(s) {}
        function seekRelative(ds) {}
    }

    Connections {
        target: VideoLibrary
        function onLoadingChanged() {
            if (VideoLibrary.loading)
                return;
            if (root.libPhase === 1) {
                root.check("library first scan shows 3 rows", VideoLibrary.results.length === 3);
                // Filter unwatched excludes watched and watching
                VideoStore.setWatched(root.videosDir + "/ep1.mp4", true);
                VideoStore.saveProgress(root.videosDir + "/ep2.mp4", 150, 1000, "Ep 2");
                VideoLibrary.filter = "watching";
                root.check("filter watching shows ep2 only", VideoLibrary.results.length === 1 && VideoLibrary.results[0].path === root.videosDir + "/ep2.mp4");
                VideoLibrary.filter = "unwatched";
                root.check("filter unwatched excludes done and watching", VideoLibrary.results.length === 1 && VideoLibrary.results[0].path === root.videosDir + "/ep3.mp4");
                VideoLibrary.filter = "all";

                VideoLibrary.release();
                root.check("release clears items and results", VideoLibrary.items.length === 0 && VideoLibrary.results.length === 0);
                root.libPhase = 2;
                VideoLibrary.scan(false);
            } else if (root.libPhase === 2) {
                root.check("re-scan after release shows 3 rows again", VideoLibrary.results.length === 3);
                root.libPhase = 3;
                root.finishAll();
            }
        }
    }

    function finishAll() {
        // Prove saveProgress + flush + Qt.quit in one tick persists to disk
        VideoStore.saveProgress("/tmp/sync-before-quit.mp4", 180, 1200, "Sync Quit");
        VideoStore.flush();
        console.log("SUMMARY pass=" + root.passes + " fail=" + root.fails);
        Qt.quit();
    }

    Component.onCompleted: {
        check("defaults loaded", VideoStore.opt("volume") === 100 && VideoStore.opt("resume") === "always");
        check("url stripping", VideoStore.publicUrl("https://u:p@h.io/v.mp4?token=1") === "https://h.io/v.mp4");
        check("isUrl local false", !VideoStore.isUrl("/tmp/a.mp4"));
        check("isUrl remote true", VideoStore.isUrl("https://h.io/v.mp4"));

        // Settings persistence
        VideoStore.set("volume", 65);
        VideoStore.set("resume", "ask");
        check("set updates opt", VideoStore.opt("volume") === 65 && VideoStore.opt("resume") === "ask");

        // Open and openSerial
        const s0 = VideoStore.openSerial;
        VideoStore.open(["/tmp/ep1.mp4", "/tmp/ep2.mp4"], { play: true });
        check("open switches to player", VideoStore.view === "player" && VideoStore.current !== null && VideoStore.current.path === "/tmp/ep1.mp4");
        check("openSerial incremented", VideoStore.openSerial === s0 + 1);
        VideoStore.open(["/tmp/ep1.mp4"], { play: true });
        check("openSerial increments on same path", VideoStore.openSerial === s0 + 2);

        // QML list<url> sequence support
        VideoStore.open(root.sampleUrls, { play: true });
        check("open accepts QML list<url>", VideoQueue.items.length === 2 && VideoQueue.items[0].path === "/tmp/u1.mp4");

        // Entries with title/dur
        VideoStore.open([{ path: "/tmp/e1.mp4", title: "My Title", dur: 456 }], { play: true });
        check("open preserves entry title/dur", VideoStore.current.title === "My Title" && VideoQueue.items[0].dur === 456);

        VideoStore.open(["/tmp/ep1.mp4", "/tmp/ep2.mp4"], { play: true });
        check("queue populated", VideoQueue.items.length === 2 && VideoQueue.index === 0);
        VideoStore.open(["/tmp/ep3.mp4"], { enqueue: true });
        check("enqueue appends", VideoQueue.items.length === 3 && VideoQueue.index === 0);
        check("queue next", VideoQueue.next() === 1 && VideoQueue.currentItem.path === "/tmp/ep2.mp4");
        check("queue prev", VideoQueue.previous() === 0 && VideoQueue.currentItem.path === "/tmp/ep1.mp4");

        // readPlaylist / loadPlaylist
        let readEntries = [];
        VideoQueue.readPlaylist("favs", function (entries) { readEntries = entries; });
        check("readPlaylist returns entries with title/dur", readEntries.length === 1 && readEntries[0].title === "Custom Pilot" && readEntries[0].dur === 321);
        VideoQueue.loadPlaylist("favs");
        check("loadPlaylist plays with title/dur", VideoStore.current.title === "Custom Pilot" && VideoQueue.items[0].dur === 321);

        // takeOpenRequest synchronous + safety checks
        const goodFile = Quickshell.env("TEST_GOOD_OPEN");
        VideoStore.takeOpenRequest(goodFile, false);
        check("takeOpenRequest opens synchronously", VideoQueue.items.length === 2 && VideoQueue.items[0].path === root.videosDir + "/ep1.mp4");
        const serialBeforeBad = VideoStore.openSerial;
        VideoStore.takeOpenRequest(Quickshell.env("TEST_BAD_PREFIX"), false);
        VideoStore.takeOpenRequest(Quickshell.env("TEST_BAD_DIR"), false);
        check("takeOpenRequest rejects unsafe paths", VideoStore.openSerial === serialBeforeBad);

        // History, watched, progress, favorites
        VideoStore.saveProgress("/tmp/ep1.mp4", 240, 1200, "Episode 1");
        check("resume saved", VideoStore.resumePosition("/tmp/ep1.mp4") === 240);
        check("progress ratio", Math.abs(VideoStore.progress("/tmp/ep1.mp4") - 0.2) < 0.001);
        check("continueWatching", VideoStore.continueWatching(5).length === 1);
        check("toggleFavorite on", VideoStore.toggleFavorite("/tmp/ep1.mp4") === true);
        check("isFavorite true", VideoStore.isFavorite("/tmp/ep1.mp4") === true);

        // Remote URLs: only store when nothing had to be stripped
        VideoStore.saveProgress("https://example.com/stripped.mp4?lang=en", 200, 1000, "Stripped");
        VideoStore.saveProgress("https://example.com/clean.mp4", 200, 1000, "Clean");
        check("stripped URL skipped", VideoStore.resumePosition("https://example.com/stripped.mp4?lang=en") === 0);
        check("clean URL stored", VideoStore.resumePosition("https://example.com/clean.mp4") === 200);

        // Private mode ignores writes but keeps MPRIS enabled with neutral title
        VideoStore.set("privateMode", true);
        VideoStore.saveProgress("/tmp/secret.mp4", 300, 1200, "Secret");
        check("privateMode skips history", VideoStore.resumePosition("/tmp/secret.mp4") === 0);
        check("mpris enabled in privateMode", mprisProbe.mprisEnabled === true);
        check("mpris neutral in privateMode", mprisProbe.currentArtUrl === "");
        VideoStore.set("privateMode", false);

        // MPRIS signal emitSeeked smoke
        fakeEngine.seeked();
        check("mpris statusText Stopped when paused=false", mprisProbe.statusText === "Stopped");
        fakeEngine.playing = true;
        check("mpris statusText Playing", mprisProbe.statusText === "Playing");
        check("mpris has raise/quit signals", typeof mprisProbe.raise === "function" && typeof mprisProbe.quit === "function");

        // Toast
        VideoStore.toast("Hello", "info", "Undo", function () {});
        check("toast set", VideoStore.currentToast !== null && VideoStore.currentToast.text === "Hello");
        VideoStore.dismissToast();
        check("toast dismissed", VideoStore.currentToast === null);

        // Close player flushes
        VideoStore.closePlayer();
        check("closePlayer resets view", VideoStore.view === "home" && VideoStore.current === null);

        // Start VideoLibrary enter -> scan -> release -> re-scan test
        root.libPhase = 1;
        VideoLibrary.enter();
        fallbackTimer.start();
    }

    Timer {
        id: fallbackTimer
        interval: 8000
        repeat: false
        onTriggered: {
            root.check("library test completed before timeout", false);
            console.log("SUMMARY pass=" + root.passes + " fail=" + root.fails);
            Qt.quit();
        }
    }
}
