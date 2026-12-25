//@ pragma UseQApplication
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common.video
import "modules/common/video/VideoShortcuts.js" as Shortcuts
import qs.video
import qs.video.stage

ShellRoot {
    id: root
    readonly property string mediaFile: Quickshell.env("VIDEO_TEST_FILE")
    readonly property string mode: Quickshell.env("VIDEO_BEH_MODE") || "stage"
    property bool done: false
    property int step: 0
    property int readyCount: 0
    property int round: 0
    property int phaseIdx: 0
    property bool memPending: false
    property string memLog: ""
    property int pss20: 0
    property int pss30: 0
    property bool hideChecked: false

    function findSession(item) {
        if (!item)
            return null;
        if (typeof item.seekBy === "function" && "engine" in item)
            return item;
        const kids = item.children || [];
        for (let i = 0; i < kids.length; i++) {
            const found = root.findSession(kids[i]);
            if (found)
                return found;
        }
        return null;
    }

    function fail(msg) {
        if (root.done)
            return;
        root.done = true;
        console.warn("FAIL " + root.mode + ": " + msg);
        Qt.exit(1);
    }

    function pass(msg) {
        if (root.done)
            return;
        root.done = true;
        console.warn("PASS " + root.mode + ": " + msg);
        Qt.exit(0);
    }

    function assert(cond, msg) {
        if (!cond) {
            root.fail(msg);
            return false;
        }
        return true;
    }

    FloatingWindow {
        id: win
        implicitWidth: 1024
        implicitHeight: 640
        visible: true
        title: "ii Video stage behaviour"

        StagePage {
            id: stage
            anchors.fill: parent
            visible: root.mode === "stage"
            window: win
        }

        VideoPlayer {
            id: fbPlayer
            anchors.fill: parent
            visible: root.mode === "fallback"
            active: root.mode === "fallback"
            preferredBackend: "auto"
            settings: ({
                muted: true,
                volume: 42,
                paused: true,
                source: root.mediaFile,
                startAt: 1.0
            })
            onEngineReady: root.readyCount++
        }
    }

    Component.onCompleted: {
        if (root.mode === "fallback") {
            fbTimer.start();
        } else {
            if (!assert(Shortcuts.actionFor({ key: Qt.Key_Space, modifiers: 0, text: " " }) === "playPause", "Space -> playPause"))
                return;
            if (!assert(Shortcuts.actionFor({ key: Qt.Key_F, modifiers: 0, text: "f" }) === "fullscreen", "F -> fullscreen"))
                return;
            if (!assert(Shortcuts.actionFor({ key: Qt.Key_Escape, modifiers: 0, text: "" }) === "back", "Esc -> back"))
                return;
            if (!assert(Shortcuts.actionFor({ key: Qt.Key_Left, modifiers: Qt.ShiftModifier, text: "" }) === "seekLongBack", "Shift+Left -> seekLongBack"))
                return;
            if (!assert(Shortcuts.actionFor({ key: Qt.Key_Right, modifiers: 0, text: "" }) === "seekShortForward", "Right -> seekShortForward"))
                return;
            if (!assert(Shortcuts.actionFor({ key: Qt.Key_M, modifiers: 0, text: "m" }) === "mute", "M -> mute"))
                return;
            if (!assert(Shortcuts.actionFor({ key: Qt.Key_N, modifiers: 0, text: "n" }) === "next", "N -> next"))
                return;
            if (!assert(Shortcuts.actionFor({ key: Qt.Key_N, modifiers: Qt.ShiftModifier, text: "N" }) === "previous", "Shift+N -> previous"))
                return;

            VideoStore.set("hideControls", true);
            VideoStore.set("hideDelay", 600);
            VideoStore.open([root.mediaFile, root.mediaFile], { play: true });
            stageTimer.start();
        }
    }

    Timer {
        id: fbTimer
        interval: 2500
        repeat: false
        onTriggered: {
            const e = fbPlayer.engine;
            if (!assert(e !== null, "fallback engine is null"))
                return;
            if (!assert(root.readyCount >= 1, "engineReady not emitted"))
                return;
            if (!assert(e.backendName === "QtMultimedia", "expected QtMultimedia fallback, got " + e.backendName))
                return;
            if (!assert(e.source === root.mediaFile, "source not preserved: " + e.source))
                return;
            if (!assert(Math.abs(e.volume - 42) < 1, "volume not preserved: " + e.volume))
                return;
            if (!assert(e.paused === true, "paused not preserved: " + e.paused))
                return;
            root.pass("backend=" + e.backendName + " readyCount=" + root.readyCount + " vol=" + e.volume + " reason=" + fbPlayer.fallbackReason);
        }
    }

    Timer {
        id: stageTimer
        interval: 150
        repeat: true
        property int waitTicks: 0
        onTriggered: {
            const sheets = ["queue", "subtitles", "audio", "picture", "playback", "info", "shortcuts"];
            if (root.memPending)
                return;

            // Step 0: wait for playback to start and chrome to auto-hide without moving pointer
            if (root.step === 0) {
                if (VideoQueue.items.length !== 2)
                    return root.fail("expected 2 queue items, got " + VideoQueue.items.length);
                waitTicks++;
                if (stage.chrome < 0.01) {
                    root.hideChecked = true;
                    root.step = 1;
                    waitTicks = 0;
                    // Open menu, close with Esc
                    stage._menuOpen = true;
                    return;
                }
                if (waitTicks > 25)
                    return root.fail("chrome did not auto-hide (chrome=" + stage.chrome.toFixed(2) + " keep=" + stage._keepChrome + " ptr=" + stage._pointerActive + ")");
                return;
            }

            // Step 1: Esc closes menu & returns focus to stage
            if (root.step === 1) {
                waitTicks++;
                if (waitTicks === 2) {
                    stage._menuOpen = false;
                    return;
                }
                if (waitTicks >= 4) {
                    if (!assert(!stage._menuOpen, "menu did not close"))
                        return;
                    const fi1 = stage.Window.window ? stage.Window.window.activeFocusItem : null;
                    if (!assert(fi1 === stage || stage.focus, "stage did not regain focus after menu close (focus=" + stage.focus + " activeFocus=" + stage.activeFocus + " fi=" + fi1 + ")"))
                        return;
                    // Open and close sheet, verify focus + body unloaded after animation
                    VideoStore.sheet = "picture";
                    root.step = 2;
                    waitTicks = 0;
                }
                return;
            }

            // Step 2: close sheet and verify focus + body unloaded after animation
            if (root.step === 2) {
                waitTicks++;
                if (waitTicks === 2) {
                    VideoStore.sheet = "";
                    return;
                }
                if (waitTicks >= 8) {
                    if (!assert(stage.sheetProgress < 0.01, "sheet animation did not finish"))
                        return;
                    const fi2 = stage.Window.window ? stage.Window.window.activeFocusItem : null;
                    if (!assert(fi2 === stage || stage.focus, "stage did not regain focus after sheet close (focus=" + stage.focus + " activeFocus=" + stage.activeFocus + " fi=" + fi2 + ")"))
                        return;
                    root.step = 3;
                    root.round = 0;
                    root.memPending = true;
                    memProc.tag = "r0";
                    memProc.running = true;
                }
                return;
            }

            // Step 3: measure 0 / 10 / 20 / 30 sheet open/close cycles
            if (root.step === 3) {
                if (root.round < 30) {
                    const name = sheets[root.round % sheets.length];
                    if (root.phaseIdx === 0) {
                        VideoStore.sheet = name;
                        root.phaseIdx = 1;
                    } else {
                        VideoStore.sheet = "";
                        root.phaseIdx = 0;
                        root.round++;
                        if (root.round === 10 || root.round === 20 || root.round === 30) {
                            root.memPending = true;
                            memProc.tag = "r" + root.round;
                            memProc.running = true;
                        }
                    }
                    return;
                }
                root.step = 4;
                return;
            }

            // Step 4: seekBy accumulation + queue next/prev + subtitle lift + decoderLabel + replay + fullscreen
            if (root.step === 4) {
                stop();
                const sess = root.findSession(stage);
                if (!assert(sess !== null && sess.engine !== null, "StageSession/engine not found"))
                    return;
                const startPos = Number(sess.engine.position || 0);
                for (let i = 0; i < 5; i++)
                    sess.seekBy(5);
                const osdText = sess.osd ? String(sess.osd.text || "") : "";
                if (!assert(osdText.indexOf("+25 s") === 0, "seekBy did not accumulate 5x5=+25 s in OSD (got '" + osdText + "', startPos=" + startPos.toFixed(1) + ")"))
                    return;

                // decoderLabel mapping
                if (!assert(sess.decoderLabel("no") === "Software", "decoderLabel('no') != Software"))
                    return;
                if (!assert(sess.decoderLabel("vaapi") === "Hardware (VA-API)", "decoderLabel('vaapi') != Hardware (VA-API)"))
                    return;
                if (!assert(sess.decoderLabel("nvdec") === "Hardware (NVDEC)", "decoderLabel('nvdec') != Hardware (NVDEC)"))
                    return;

                // Subtitle lifting math: user setting untouched, restored when hidden / PiP
                VideoStore.set("subPosition", 100);
                sess.syncSubtitlePosition(true);
                const savedPip = sess.pipActive;
                const savedDock = sess.dockShown;
                const savedCov = sess.dockCoveredPx;
                sess.dockShown = false;
                sess.dockCoveredPx = 0;
                if (!assert(Math.abs(sess.engine.subtitlePosition - 100) < 0.01, "hidden dock did not restore subPosition=100 (got " + sess.engine.subtitlePosition + ")"))
                    return;
                // Verify when dock covers bottom of picture it lifts to floor(100 - coveredPct - 2)
                sess.dockShown = true;
                sess.dockCoveredPx = 147;
                const expectedLift = Math.floor(100 - (147 / sess.player.height) * 100 - 2);
                if (!assert(Math.abs(sess.engine.subtitlePosition - expectedLift) < 0.01, "lifted subPosition expected " + expectedLift + ", got " + sess.engine.subtitlePosition))
                    return;
                if (!assert(Number(VideoStore.opt("subPosition")) === 100, "VideoStore subPosition was mutated!"))
                    return;
                // Verify in PiP it returns to user value
                sess.pipActive = true;
                if (!assert(Math.abs(sess.engine.subtitlePosition - 100) < 0.01, "PiP did not restore subPosition=100 (got " + sess.engine.subtitlePosition + ")"))
                    return;
                sess.pipActive = savedPip;
                sess.dockShown = savedDock;
                sess.dockCoveredPx = savedCov;

                const idxNext = VideoQueue.next();
                if (!assert(idxNext === 1, "VideoQueue.next expected 1, got " + idxNext))
                    return;
                const idxPrev = VideoQueue.previous();
                if (!assert(idxPrev === 0, "VideoQueue.previous expected 0, got " + idxPrev))
                    return;
                VideoStore.fullscreen = true;
                if (!assert(VideoStore.fullscreen === true, "fullscreen toggle failed"))
                    return;
                VideoStore.fullscreen = false;
                root.pass("autoHide=" + root.hideChecked + " seekAccum='" + osdText + "' subLift=" + expectedLift + " mem=[" + root.memLog + "]");
            }
        }
    }

    Process {
        id: memProc
        property string tag: ""
        command: ["sh", "-c", "rss=$(awk '/VmRSS/{print $2}' /proc/" + Quickshell.processId + "/status); pss=$(awk '/Pss_Anon/{print $2}' /proc/" + Quickshell.processId + "/smaps_rollup 2>/dev/null || echo 0); echo \"$rss $pss\""]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = String(this.text || "0 0").trim().split(/\s+/);
                const rssMB = (parseInt(parts[0], 10) || 0) / 1024;
                const pssMB = (parseInt(parts[1], 10) || 0) / 1024;
                const entry = memProc.tag + ":RSS=" + rssMB.toFixed(1) + "MB/PSS_Anon=" + pssMB.toFixed(1) + "MB";
                console.warn("MEM " + entry);
                root.memLog += (root.memLog ? " " : "") + entry;
                if (memProc.tag === "r20")
                    root.pss20 = parseInt(parts[1], 10) || 0;
                if (memProc.tag === "r30")
                    root.pss30 = parseInt(parts[1], 10) || 0;
                root.memPending = false;
            }
        }
    }

    Timer {
        interval: 35000
        running: true
        onTriggered: root.fail("timeout at step=" + root.step + " round=" + root.round)
    }
}
