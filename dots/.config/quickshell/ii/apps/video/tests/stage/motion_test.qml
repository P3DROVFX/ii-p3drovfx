//@ pragma UseQApplication
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
import QtQuick
import QtQuick.Controls
import Quickshell
import qs.modules.common
import qs.modules.common.video
import qs.video
import qs.video.stage
import qs.video.sheets

ShellRoot {
    id: root
    readonly property string mediaFile: Quickshell.env("VIDEO_TEST_FILE")
    property bool done: false
    property int step: 0
    property int frameCount: 0
    property int ticks: 0
    property bool sawReducedInstant: false
    property int idleFpsMeasured: -1

    function fail(msg) {
        if (root.done)
            return;
        root.done = true;
        console.warn("FAIL motion: " + msg);
        Qt.exit(1);
    }

    function pass(msg) {
        if (root.done)
            return;
        root.done = true;
        console.warn("PASS motion: " + msg);
        Qt.exit(0);
    }

    function assert(cond, msg) {
        if (!cond) {
            root.fail(msg);
            return false;
        }
        return true;
    }

    function findChild(item, pred) {
        if (!item)
            return null;
        if (pred(item))
            return item;
        const kids = item.children || [];
        for (let i = 0; i < kids.length; i++) {
            const f = root.findChild(kids[i], pred);
            if (f)
                return f;
        }
        return null;
    }

    ApplicationWindow {
        id: win
        width: 1024
        height: 640
        visible: true
        title: "ii Video motion test"
        onFrameSwapped: root.frameCount++

        StagePage {
            id: stage
            anchors.fill: parent
            window: win
        }
    }

    Component.onCompleted: {
        VideoStore.set("hwdec", "no");
        VideoStore.set("hideControls", false);
        VideoStore.open([root.mediaFile], { play: true });
        timer.start();
    }

    Timer {
        id: timer
        interval: 100
        repeat: true
        onTriggered: {
            const sess = root.findChild(stage, it => typeof it.seekBy === "function" && "engine" in it);
            const eng = sess ? sess.engine : null;
            const host = root.findChild(stage, it => "_displaySheet" in it && "sheetName" in it);
            const menu = root.findChild(stage, it => "_openProgress" in it && "anchorX" in it);

            // Step 0: wait for playback ready
            if (root.step === 0) {
                if (eng && eng.status === "ready" && eng.playing) {
                    if (VideoStyle.reducedMotion) {
                        VideoStore.sheet = "picture";
                        root.step = 3;
                    } else {
                        VideoStore.sheet = "queue";
                        root.step = 1;
                    }
                    root.ticks = 0;
                }
                return;
            }

            // Step 1: rapid repeated tab changes must settle on the last requested tab
            if (root.step === 1) {
                root.ticks++;
                if (root.ticks === 2) {
                    VideoStore.sheet = "subtitles";
                } else if (root.ticks === 3) {
                    VideoStore.sheet = "audio";
                } else if (root.ticks === 4) {
                    VideoStore.sheet = "picture";
                } else if (root.ticks === 5) {
                    VideoStore.sheet = "playback";
                } else if (root.ticks === 6) {
                    VideoStore.sheet = "audio";
                } else if (root.ticks >= 16) {
                    if (!assert(host !== null, "SheetHost not found"))
                        return;
                    if (!assert(host._displaySheet === "audio", "SheetHost settled on '" + host._displaySheet + "', expected 'audio'"))
                        return;
                    if (!assert(host._bodyOpacity > 0.99, "SheetHost _bodyOpacity not settled: " + host._bodyOpacity))
                        return;
                    if (!assert(Math.abs(host._bodyShiftX) < 0.5, "SheetHost _bodyShiftX not settled: " + host._bodyShiftX))
                        return;
                    root.step = 2;
                    root.ticks = 0;
                    VideoStore.sheet = "";
                }
                return;
            }

            // Step 2: rapid menu open/close ends closed with focus on stage
        if (root.step === 2) {
            root.ticks++;
            if (root.ticks === 1) {
                stage._menuOpen = true;
            } else if (root.ticks === 2) {
                stage._menuOpen = false;
            } else if (root.ticks === 3) {
                stage._menuOpen = true;
            } else if (root.ticks === 4) {
                stage._menuOpen = false;
            } else if (root.ticks >= 12) {
                if (!assert(!stage._menuOpen, "menu should be closed"))
                    return;
                if (!assert(menu !== null && menu._openProgress < 0.01, "menu _openProgress not settled to 0"))
                    return;
                const fi = win.activeFocusItem;
                if (!assert(fi === stage || stage.focus, "stage lost focus after rapid menu toggles (fi=" + fi + ")"))
                    return;
                // Pause video and wait to settle before measuring idle frames
                if (eng)
                    eng.paused = true;
                root.step = 4;
                root.ticks = 0;
            }
            return;
        }

        // Step 3: with reducedMotion on (when enabled via config), state settles immediately
        if (root.step === 3) {
            root.ticks++;
            if (root.ticks === 1) {
                VideoStore.sheet = "info";
                if (!assert(stage.sheetProgress === 1.0, "sheetProgress did not jump to 1.0 with reducedMotion (got " + stage.sheetProgress + ")"))
                    return;
                if (!assert(host._displaySheet === "info" && host._bodyOpacity === 1.0, "SheetHost tab did not jump instantly with reducedMotion"))
                    return;
                root.sawReducedInstant = true;
                VideoStore.sheet = "";
                stop();
                root.pass("reducedMotion=true instant=ok");
            }
            return;
        }

            // Step 4: settle paused video with chrome visible, then count frames for 1s
            if (root.step === 4) {
                root.ticks++;
                if (root.ticks === 10) {
                    root.frameCount = 0;
                } else if (root.ticks === 20) {
                    root.idleFpsMeasured = root.frameCount;
                    console.warn("IDLE pausedFramesPerSec=" + root.idleFpsMeasured);
                    if (!assert(root.idleFpsMeasured <= 2, "paused video with chrome visible repainted too often: " + root.idleFpsMeasured + " fps"))
                        return;
                    if (eng)
                        eng.paused = false;
                    root.step = 5;
                    root.ticks = 0;
                }
                return;
            }

            // Step 5: playing fps check
            if (root.step === 5) {
                root.ticks++;
                if (root.ticks === 5) {
                    root.frameCount = 0;
                } else if (root.ticks === 15) {
                    const playFrames = root.frameCount;
                    console.warn("PLAY playingFramesPerSec=" + playFrames);
                    stop();
                    root.pass("tabs=ok menu=ok reducedMotion=" + root.sawReducedInstant + " idleFps=" + root.idleFpsMeasured + " playFps=" + playFrames);
                }
            }
        }
    }

    Timer {
        interval: 30000
        running: true
        onTriggered: root.fail("timeout at step=" + root.step + " ticks=" + root.ticks)
    }
}
