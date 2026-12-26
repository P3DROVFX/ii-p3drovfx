//@ pragma UseQApplication
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
import QtQuick
import QtQuick.Controls
import Quickshell
import qs.modules.common
import qs.modules.common.video
import qs.video
import qs.video.stage

ShellRoot {
    id: test
    readonly property var shots: JSON.parse(Quickshell.env("VIDEO_STAGE_SHOTS"))
    readonly property string mediaFile: Quickshell.env("VIDEO_TEST_FILE")
    property int at: 0
    property int resizeWaits: 0

    // Recreated per shot size when needed so Wayland/KWin actually honors the requested dimensions
    property int winW: 1280
    property int winH: 760
    property var activeWin: null
    property var activeStage: null
    property int readyWaits: 0
    property bool startSeekSent: false
    property real extraSettleMs: 0
    property bool settling: false

    Component {
        id: winComp
        FloatingWindow {
            id: w
            implicitWidth: test.winW
            implicitHeight: test.winH
            minimumSize: Qt.size(test.winW, test.winH)
            maximumSize: Qt.size(test.winW, test.winH)
            visible: true
            color: VideoStyle.colLetterbox
            title: "ii Video"

            StagePage {
                id: st
                anchors.fill: parent
                window: w
            }
            Component.onCompleted: {
                test.activeWin = w;
                test.activeStage = st;
            }
        }
    }

    Loader {
        id: winLoader
        active: false
        sourceComponent: winComp
    }

    function findSession(item) {
        if (!item)
            return null;
        if (typeof item.seekBy === "function" && "engine" in item)
            return item;
        const kids = item.children || [];
        for (let i = 0; i < kids.length; i++) {
            const found = test.findSession(kids[i]);
            if (found)
                return found;
        }
        return null;
    }

    function findTrackSection(item) {
        if (!item)
            return null;
        if ("sectionTitle" in item && "displayTracks" in item && "expanded" in item)
            return item;
        const kids = item.children || [];
        for (let i = 0; i < kids.length; i++) {
            const found = test.findTrackSection(kids[i]);
            if (found)
                return found;
        }
        return null;
    }

    function findSheetFlickable(item) {
        if (!item)
            return null;
        if ("contentHeight" in item && "contentY" in item && "session" in item)
            return item;
        const kids = item.children || [];
        for (let i = 0; i < kids.length; i++) {
            const found = test.findSheetFlickable(kids[i]);
            if (found)
                return found;
        }
        return null;
    }

    function findVideoVolume(item) {
        if (!item)
            return null;
        if ("forceExpanded" in item && "volumeMax" in item && "unfold" in item)
            return item;
        const kids = item.children || [];
        for (let i = 0; i < kids.length; i++) {
            const found = test.findVideoVolume(kids[i]);
            if (found)
                return found;
        }
        return null;
    }

    function applyShotTweaks(st, s): void {
        if (s.fakeTracks) {
            const ts = test.findTrackSection(st);
            if (ts) {
                ts.tracks = s.fakeTracks;
                if (s.fakeActiveTrack !== undefined)
                    ts.activeTrack = Number(s.fakeActiveTrack);
                if (s.fakeOffSelected !== undefined)
                    ts.offSelected = Boolean(s.fakeOffSelected);
                if (s.expandTracks !== undefined)
                    ts.expanded = Boolean(s.expandTracks);
            }
        }
        if (s.fakePicture) {
            const sess = test.findSession(st);
            const eng = sess ? sess.engine : null;
            if (eng) {
                for (const k in s.fakePicture)
                    eng[k] = s.fakePicture[k];
            }
        }
        if (s.volumeUnfold) {
            const sess = test.findSession(st);
            const eng = sess ? sess.engine : null;
            if (eng) {
                if (s.volumeUnfold.boost !== undefined) {
                    VideoStore.set("boost", Boolean(s.volumeUnfold.boost));
                    eng.volumeMax = s.volumeUnfold.boost ? 150 : 100;
                }
                if (s.volumeUnfold.volume !== undefined)
                    eng.volume = Number(s.volumeUnfold.volume);
                if (s.volumeUnfold.muted !== undefined)
                    eng.muted = Boolean(s.volumeUnfold.muted);
            }
            const vv = test.findVideoVolume(st);
            if (vv) {
                vv.forceExpanded = true;
                vv.unfold = 1.0;
            }
        } else {
            const vv = test.findVideoVolume(st);
            if (vv)
                vv.forceExpanded = false;
        }
        if (s.scrollFrac !== undefined) {
            const fl = test.findSheetFlickable(st);
            if (fl) {
                const maxY = Math.max(0, fl.contentHeight - fl.height);
                fl.contentY = Math.round(maxY * Math.max(0, Math.min(1, Number(s.scrollFrac))));
            }
        }
    }

    function applyShot(): void {
        const s = test.shots[test.at];
        if (!s) {
            Qt.quit();
            return;
        }
        const needW = Number(s.width || 1280);
        const needH = Number(s.height || 760);
        test.resizeWaits = 0;
        test.readyWaits = 0;
        test.startSeekSent = false;
        test.settling = false;

        if (!winLoader.active || test.winW !== needW || test.winH !== needH) {
            winLoader.active = false;
            test.activeWin = null;
            test.activeStage = null;
            test.winW = needW;
            test.winH = needH;
            winLoader.active = true;
            configureTimer.start();
            return;
        }
        configureNow();
    }

    function configureNow(): void {
        const s = test.shots[test.at];
        if (!s || !test.activeStage || !test.activeWin) {
            if (test.resizeWaits++ < 30) {
                configureTimer.start();
                return;
            }
            console.warn("SHOT FAIL missing stage/window");
            Qt.exit(2);
            return;
        }

        const st = test.activeStage;
        const needW = Number(s.width || 1280);
        const needH = Number(s.height || 760);

        // Wait until the stage actually has the target geometry
        if (Math.round(st.width) !== needW || Math.round(st.height) !== needH) {
            if (test.resizeWaits++ < 30) {
                configureTimer.start();
                return;
            }
        }

        VideoStore.set("hwdec", "no");
        VideoStore.set("hideControls", false);

        if (s.case === "error") {
            VideoStore.open(["/nonexistent/ii-video-missing.mp4"], { play: true });
        } else if (s.case === "ended") {
            VideoStore.open([test.mediaFile], { play: true });
        } else if (s.mediaFile) {
            if (!VideoStore.current || VideoStore.current.path !== s.mediaFile) {
                VideoStore.open([s.mediaFile], { play: true });
            }
        } else if (test.mediaFile) {
            if (!VideoStore.current || VideoStore.current.path !== test.mediaFile) {
                const extra = s.queueExtra ? s.queueExtra : [test.mediaFile];
                VideoStore.open([test.mediaFile].concat(extra), { play: true });
            }
        }

        // Apply sheet/pip/fullscreen/menu AFTER open(), because open() resets sheet to ""
        VideoStore.pip = Boolean(s.pip);
        VideoStore.fullscreen = Boolean(s.fullscreen);
        VideoStore.sheet = s.sheet || "";

        st.pipForceHover = Boolean(s.pipHover);
        st._menuOpen = Boolean(s.menu);
        st._pointerActive = true;

        if (s.seekHover)
            test.setSeekHover(st, 0.45);
        else
            test.setSeekHover(st, -1);

        readyPoll.start();
    }

    function grabNow(): void {
        const s = test.shots[test.at];
        const st = test.activeStage;
        if (!st) {
            Qt.exit(3);
            return;
        }
        test.applyShotTweaks(st, s);
        if (s.seekHover)
            test.setSeekHover(st, 0.45);
    if (s.motionCase === "tab") {
        VideoStore.sheet = "subtitles";
        motionTrigger.interval = 60;
        motionTrigger.action = "tab";
        motionTrigger.start();
        return;
    }
    if (s.motionCase === "menu") {
        st._menuOpen = false;
        motionTrigger.interval = 60;
        motionTrigger.action = "menu";
        motionTrigger.start();
        return;
    }
    if (s.motionCase === "chrome") {
        VideoStore.set("hideControls", true);
        st._pointerActive = true;
        motionTrigger.interval = 60;
        motionTrigger.action = "chrome";
        motionTrigger.start();
        return;
    }
    if (s.motionCase === "home-to-player") {
        st.grabToImage(r => {
            r.saveToFile(s.out);
            console.warn("SHOT " + s.out + " " + Math.round(st.width) + "x" + Math.round(st.height) + " home-to-player-placeholder");
            test.at++;
            test.applyShot();
        });
        return;
    }

    st.grabToImage(r => {
        r.saveToFile(s.out);
        const sess = test.findSession(st);
        const eng = sess ? sess.engine : null;
        const info = eng ? ("status=" + eng.status + " pos=" + Number(eng.position || 0).toFixed(1) + " playing=" + eng.playing + " subPos=" + eng.subtitlePosition + " userSubPos=" + VideoStore.opt("subPosition")) : "no-eng";
        console.warn("SHOT " + s.out + " " + Math.round(st.width) + "x" + Math.round(st.height) + " " + info);
        test.at++;
        test.applyShot();
    });
    }

    function setSeekHover(item, frac): void {
        if (!item)
            return;
        if (typeof item._hoverX === "number" && typeof item.usableW === "number" && typeof item.duration === "number") {
            if (frac >= 0) {
                item._hoverX = 3 + frac * item.usableW;
                item._dragTime = frac * item.duration;
            }
            if (item.children) {
                for (let i = 0; i < item.children.length; i++) {
                    const c = item.children[i];
                    if (c && c.sourceComponent && "active" in c)
                        c.active = (frac >= 0);
                }
            }
            return;
        }
        const kids = item.children || [];
        for (let i = 0; i < kids.length; i++)
            test.setSeekHover(kids[i], frac);
    }

    Component.onCompleted: {
        begin.start();
    }

    Timer {
        id: begin
        interval: 200
        repeat: false
        onTriggered: test.applyShot()
    }

    Timer {
        id: configureTimer
        interval: 120
        repeat: false
        onTriggered: test.configureNow()
    }

    Timer {
        id: readyPoll
        interval: 100
        repeat: true
        onTriggered: {
            const s = test.shots[test.at];
            const st = test.activeStage;
            if (!s || !st) {
                stop();
                Qt.exit(3);
                return;
            }
            const sess = test.findSession(st);
            const eng = sess ? sess.engine : null;
            test.readyWaits++;

            if (s.noWaitEngine) {
                stop();
                take.interval = s.wait || 900;
                take.start();
                return;
            }

            if (s.case === "error") {
                if (eng && eng.status === "error") {
                    stop();
                    take.interval = s.wait || 350;
                    take.start();
                    return;
                }
                if (test.readyWaits > 80) {
                    stop();
                    console.warn("SHOT FAIL error shot never reached status=error (status=" + (eng ? eng.status : "null") + ")");
                    Qt.exit(4);
                }
                return;
            }

            if (s.case === "ended") {
                if (VideoQueue.items.length !== 1)
                    VideoQueue.setItems([{ path: test.mediaFile, title: "Aurora S01E02" }], 0);
                if (eng && eng.status === "ended") {
                    if (sess)
                        sess.cancelUpNext();
                    stop();
                    take.interval = s.wait || 350;
                    take.start();
                    return;
                }
                if (eng && eng.status === "ready" && !test.startSeekSent) {
                    const dur = Number(eng.duration || 0);
                    if (dur > 1) {
                        test.startSeekSent = true;
                        eng.seek(Math.max(0, dur - 0.15));
                        eng.paused = false;
                        return;
                    }
                }
                if (test.readyWaits > 120) {
                    stop();
                    console.warn("SHOT FAIL ended shot never reached status=ended (status=" + (eng ? eng.status : "null") + " pos=" + (eng ? eng.position : -1) + ")");
                    Qt.exit(4);
                }
                return;
            }

            if (eng && eng.status === "ready") {
                const wantStart = (s.startAt !== undefined) ? Number(s.startAt) : 40;
                const dur = Number(eng.duration || 0);
                const target = (dur > wantStart + 2) ? wantStart : Math.min(2, Math.max(0, dur * 0.25));
                if (!test.startSeekSent && target > 1 && eng.position < target - 2) {
                    test.startSeekSent = true;
                    eng.seek(target);
                    return;
                }
                const minPos = test.startSeekSent ? Math.max(1.0, target - 2) : 1.0;
                if (eng.position > minPos && eng.playing) {
                    stop();
                    if (s.subTrack && Number(eng.subtitleTrack) !== Number(s.subTrack)) {
                        eng.selectSubtitleTrack(Number(s.subTrack));
                        eng.subtitlesVisible = true;
                        if (sess)
                            sess.syncSubtitlePosition(false);
                    }
                    if (s.showOsd && sess && sess.osd)
                        sess.osd.show("volume_up", "85%", 0.85);
                    if (s.showResume && sess) {
                        sess.resumeAskPos = 42;
                        sess.showResumeAsk = true;
                    }
                    if (s.showUpNext && sess) {
                        sess.upNextItem = { title: "Praia do Rosa.mp4" };
                        sess.upNextSeconds = 5;
                        sess.showUpNext = true;
                    }
                    test.applyShotTweaks(st, s);
                    take.interval = s.wait || 450;
                    take.start();
                    return;
                }
                if (!eng.playing && eng.paused)
                    eng.paused = false;
            }

            if (test.readyWaits > 150) {
                stop();
                console.warn("SHOT FAIL " + s.out + " never reached ready & pos>1 (status=" + (eng ? eng.status : "null") + " pos=" + (eng ? eng.position : -1) + " playing=" + (eng ? eng.playing : "null") + ")");
                Qt.exit(4);
            }
        }
    }

    Timer {
        id: take
        repeat: false
        onTriggered: test.grabNow()
    }

    Timer {
        id: motionTrigger
        property string action: ""
        repeat: false
        onTriggered: {
            const st = test.activeStage;
            if (!st)
                return;
            if (action === "tab")
                VideoStore.sheet = "picture";
            else if (action === "menu")
                st._menuOpen = true;
            else if (action === "chrome")
                st._pointerActive = false;
            motionGrab.interval = Number(test.shots[test.at]?.captureDelay || 80);
            motionGrab.start();
        }
    }

    Timer {
        id: motionGrab
        repeat: false
        onTriggered: {
            const s = test.shots[test.at];
            const st = test.activeStage;
            if (!s || !st)
                return;
            st.grabToImage(r => {
                r.saveToFile(s.out);
                console.warn("SHOT " + s.out + " " + Math.round(st.width) + "x" + Math.round(st.height) + " motion=" + s.motionCase + " delay=" + (s.captureDelay || 80) + "ms chrome=" + st.chrome.toFixed(2) + " sheet=" + VideoStore.sheet + " menu=" + st._menuOpen);
                test.at++;
                test.applyShot();
            });
        }
    }
}
