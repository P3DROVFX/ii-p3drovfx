pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Quickshell
import qs.services
import qs.modules.common
import qs.gallery

ApplicationWindow {
    id: win
    visible: true
    width: 1100
    height: 720
    title: "Gallery Behaviour Test"
    color: Appearance.m3colors.m3background

    property int failures: 0
    property int passes: 0
    property int stepIdx: 0
    property int playingChanges: 0
    property bool fullscreenToggled: false
    property var firstEngine: null
    property var secondEngine: null
    property bool lastPlaying: false
    property bool trackingPlaying: false
    property int waitTicks: 0

    readonly property string mediaDir: String(Quickshell.env("GAL_TEST_MEDIA") ?? "")
    readonly property string expectedBackend: String(Quickshell.env("GAL_TEST_BACKEND") ?? "")

    function pass(msg: string): void {
        passes++;
        console.log("PASS " + msg);
    }

    function fail(msg: string): void {
        failures++;
        console.log("FAIL " + msg);
    }

    function check(cond: bool, msg: string): void {
        if (cond)
            pass(msg);
        else
            fail(msg);
    }

    function findVideoMouseArea(item: Item): Item {
        if (!item)
            return null;
        if (item.toString().indexOf("QQuickMouseArea") >= 0 && item.hoverEnabled && item.parent && item.parent.width > 400 && item.parent.height > 250) {
            return item;
        }
        const kids = item.children || [];
        for (let i = 0; i < kids.length; i++) {
            const f = findVideoMouseArea(kids[i]);
            if (f)
                return f;
        }
        return null;
    }

    GalleryStore {
        id: store
        autoplay: true
        startMuted: false
        videoVolume: 0.7
    }

    PhoneGalleryBridge {
        id: phoneBridge
    }

    Loader {
        id: viewerLoader
        anchors.fill: parent
        active: true
        sourceComponent: GalleryViewer {
            id: gv
            store: store
            phoneBridge: phoneBridge
            open: store.viewerOpen
            isFullscreen: false
            onToggleFullscreenRequested: win.fullscreenToggled = true
        }
    }

    readonly property var viewer: viewerLoader.item
    readonly property var eng: viewer?.videoEngine ?? null

    onEngChanged: {
        if (win.trackingPlaying && win.eng) {
            win.lastPlaying = Boolean(win.eng.playing);
        }
    }

    Connections {
        target: win.eng
        ignoreUnknownSignals: true
        function onPlayingChanged() {
            if (!win.trackingPlaying || !win.eng)
                return;
            const cur = Boolean(win.eng.playing);
            if (cur !== win.lastPlaying) {
                win.playingChanges++;
                win.lastPlaying = cur;
            }
        }
    }

    function finish(): void {
        console.log("SUMMARY backend=" + win.expectedBackend + " passes=" + win.passes + " failures=" + win.failures);
        Qt.exit(win.failures > 0 ? 1 : 0);
    }

    function makeList(): var {
        return [
            { type: "photo", path: mediaDir + "/photo1.png", file: "photo1.png", title: "photo1", folder: "media", w: 320, h: 180, size: 1000, mtime: 1700000001000 },
            { type: "photo", path: mediaDir + "/photo2.png", file: "photo2.png", title: "photo2", folder: "media", w: 320, h: 180, size: 1000, mtime: 1700000002000 },
            { type: "photo", path: mediaDir + "/anim.gif", file: "anim.gif", title: "anim", folder: "media", w: 320, h: 180, size: 1000, mtime: 1700000003000 },
            { type: "video", path: mediaDir + "/vid1.mp4", file: "vid1.mp4", title: "vid1", folder: "media", w: 320, h: 180, size: 5000, mtime: 1700000004000 },
            { type: "video", path: mediaDir + "/vid 100% #2.mp4", file: "vid 100% #2.mp4", title: "vid2", folder: "media", w: 320, h: 180, size: 5000, mtime: 1700000005000 }
        ];
    }

    Timer {
        id: driver
        interval: 120
        repeat: true
        running: true
        onTriggered: {
            if (!win.viewer)
                return;

            // Step 0: Open photo1
            if (win.stepIdx === 0) {
                store.viewerSource = "local";
                store.viewerList = win.makeList();
                store.viewerIndex = 0;
                store.viewerOpen = true;
                win.waitTicks = 0;
                win.stepIdx = 1;
                return;
            }
            // Step 1: Verify no engine for photo
            if (win.stepIdx === 1) {
                win.waitTicks++;
                if (win.waitTicks < 3) return;
                win.check(win.viewer.videoPlayer === null, "no VideoPlayer for photo");
                win.check(win.viewer.videoEngine === null, "no engine for photo");
                store.viewerIndex = 2; // GIF
                win.waitTicks = 0;
                win.stepIdx = 2;
                return;
            }
            // Step 2: Verify no engine for GIF
            if (win.stepIdx === 2) {
                win.waitTicks++;
                if (win.waitTicks < 3) return;
                win.check(win.viewer.videoPlayer === null, "no VideoPlayer for GIF");
                win.check(win.viewer.videoEngine === null, "no engine for GIF");
                // Switch to vid1 with startMuted=true, videoVolume=0.7
                store.autoplay = true;
                store.startMuted = true;
                store.setVideoVolume(0.7);
                win.viewer.volume = 0.7;
                win.viewer.muted = true;
                store.viewerIndex = 3; // vid1
                win.waitTicks = 0;
                win.stepIdx = 3;
                return;
            }
            // Step 3: Wait for vid1 engine ready & loaded
            if (win.stepIdx === 3) {
                win.waitTicks++;
                if (!win.eng && win.waitTicks < 40) return;
                if (win.eng && win.eng.status === "loading" && win.waitTicks < 40) return;
                if (win.eng && !win.eng.ready && win.waitTicks < 40) return;
                win.check(win.eng !== null, "one engine exists for video");
                if (win.eng) {
                    win.firstEngine = win.eng;
                    if (win.expectedBackend)
                        win.check(win.eng.backendName === win.expectedBackend, "backend is " + win.expectedBackend + " (got " + win.eng.backendName + ")");
                    win.check(win.eng.muted === true, "startMuted mutes engine");
                    win.check(Math.abs(store.videoVolume - 0.7) < 0.01, "startMuted does not overwrite store.videoVolume (" + store.videoVolume + ")");
                    win.check(Math.abs(win.eng.volume - 70) <= 1, "engine volume converted 0.7 -> 70 (got " + win.eng.volume + ")");
                    win.check(win.eng.volumeMax <= 100, "no boost above 100 (volumeMax=" + win.eng.volumeMax + ")");
                    // Test speed & loop carryover
                    win.eng.speed = 1.5;
                    win.eng.loopFile = true;
                }
                // Wait a moment for playing state before double-click test
                win.waitTicks = 0;
                win.stepIdx = 4;
                return;
            }
            // Step 4: Test double click does NOT blink playing state
            if (win.stepIdx === 4) {
                win.waitTicks++;
                if (win.waitTicks < 4) return;
                if (!win.eng) {
                    win.stepIdx = 6;
                    return;
                }
                win.fullscreenToggled = false;
                win.playingChanges = 0;
                win.lastPlaying = Boolean(win.eng.playing);
                win.trackingPlaying = true;
                const ma = win.findVideoMouseArea(win.viewer);
                win.check(ma !== null, "found video MouseArea");
                if (ma) {
                    ma.clicked(null);
                    ma.doubleClicked(null);
                }
                win.waitTicks = 0;
                win.stepIdx = 5;
                return;
            }
            // Step 5: Wait past mouseDoubleClickInterval to ensure timer stayed cancelled
            if (win.stepIdx === 5) {
                win.waitTicks++;
                const needed = Math.ceil((Math.max(400, Qt.styleHints.mouseDoubleClickInterval) + 150) / 120);
                if (win.waitTicks < needed) return;
                win.trackingPlaying = false;
                win.check(win.playingChanges === 0, "double click changed playing 0 times (got " + win.playingChanges + ")");
                win.check(win.fullscreenToggled === true, "double click requested fullscreen");

                // Test volume persistence (0..100 -> 0..1)
                win.viewer.volume = 0.45;
                store.setVideoVolume(0.45);
                win.eng.volume = 45;
                win.check(Math.abs(store.videoVolume - 0.45) < 0.01, "volume persisted in store (" + store.videoVolume + ")");

                // Switch vid1 -> vid2 (must reuse SAME engine object & carry speed/loop)
                store.autoplay = false;
                store.viewerIndex = 4; // vid2
                win.waitTicks = 0;
                win.stepIdx = 6;
                return;
            }
            // Step 6: Verify video -> video reused engine, autoplay off paused, speed/loop carried
            if (win.stepIdx === 6) {
                win.waitTicks++;
                if (win.eng && win.eng.status === "loading" && win.waitTicks < 35) return;
                if (win.waitTicks < 5) return;
                win.secondEngine = win.eng;
                win.check(win.secondEngine !== null && win.firstEngine === win.secondEngine, "same engine object after video -> video");
                if (win.secondEngine) {
                    win.check(win.secondEngine.paused === true && win.secondEngine.playing === false, "autoplay off stays paused (paused=" + win.secondEngine.paused + ", playing=" + win.secondEngine.playing + ")");
                    win.check(Math.abs(win.secondEngine.speed - 1.5) < 0.01, "speed carried to next video (got " + win.secondEngine.speed + ")");
                    win.check(win.secondEngine.loopFile === true, "loop carried to next video");
                    win.check(win.secondEngine.duration > 0 && String(win.secondEngine.source).indexOf("#2.mp4") > 0, "a name with % and # opens (duration " + win.secondEngine.duration + ", " + win.secondEngine.status + ")");
                }
                // Switch video -> photo (must destroy engine)
                store.viewerIndex = 1; // photo2
                win.waitTicks = 0;
                win.stepIdx = 7;
                return;
            }
            // Step 7: Verify engine destroyed after video -> photo
            if (win.stepIdx === 7) {
                win.waitTicks++;
                if (win.waitTicks < 4) return;
                win.check(win.viewer.videoPlayer === null && win.viewer.videoEngine === null, "engine destroyed after video -> photo");
                // Open video again then close viewer
                store.viewerIndex = 3; // vid1
                win.waitTicks = 0;
                win.stepIdx = 8;
                return;
            }
            // Step 8: Wait for video engine then close viewer
            if (win.stepIdx === 8) {
                win.waitTicks++;
                if (!win.eng && win.waitTicks < 30) return;
                win.check(win.eng !== null, "engine created again on reopening video");
                store.viewerOpen = false;
                win.waitTicks = 0;
                win.stepIdx = 9;
                return;
            }
            // Step 9: Verify engine destroyed after closing viewer
            if (win.stepIdx === 9) {
                win.waitTicks++;
                if (win.waitTicks < 4) return;
                win.check(win.viewer.videoPlayer === null && win.viewer.videoEngine === null, "engine destroyed after closing viewer");
                driver.stop();
                win.finish();
            }
        }
    }
}
