//@ pragma UseQApplication
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
// Relief Now Playing going from one song to the next: a skip, a mix, a mix that is called off and
// a page opened in the middle of one. Follows every cover and title frame by frame: nothing may
// jump, not even when the two songs change places. TURN_OUT: folder for pictures of the way.
import QtQuick
import Quickshell
import qs.modules.common
import qs.services
import qs.music

ShellRoot {
    id: test
    property var window
    property int phase: -1
    property int failures: 0
    property var last: ({})
    property real lastAt: 0
    property real worst: 0
    property string worstOf: ""
    property int frames: 0
    property real since: 0
    property bool sampling: false
    readonly property string out: Quickshell.env("TURN_OUT") || ""
    readonly property string covers: Quickshell.env("RELIEF_COVERS") || ""
    readonly property real slow: Number(Quickshell.env("TURN_SLOW") || 1)
    readonly property int mixMs: 5000 * test.slow
    readonly property var songs: [["Luz de Neon", "Clara Ventura", "neon"], ["Ferrugem", "Os Tardes", "c0"],
        ["Os Últimos Românticos", "Tide Avenue", "c1"], ["Violeta", "Lumen", "c2"], ["Farol", "Odara", "c3"]]

    function check(name: string, ok: bool, got): void {
        if (!ok) test.failures++;
        console.info((ok ? "PASS " : "FAIL ") + name + (ok ? "" : " got " + JSON.stringify(got)));
    }
    function each(item, match, run): void {
        if (!item) return;
        if (match(item)) run(item);
        for (const c of item.children || []) test.each(c, match, run);
    }
    function find(match): var {
        let hit = null;
        test.each(test.window.contentItem, i => !hit && match(i), i => hit = i);
        return hit;
    }
    property var page: null
    property var turn: null
    property var names: []
    function look(): void {
        test.page = test.find(i => i.aside !== undefined && i.outRise !== undefined);
        test.turn = test.find(i => i.turning !== undefined && i.spread !== undefined);
        const names = [];
        test.each(test.page, i => i.homeY !== undefined && i.song !== undefined, i => names.push(i));
        test.names = names;
    }
    // Where each song is, by its title.
    function place(): var {
        const p = test.page, t = test.turn, all = {};
        const title = s => String(s.track?.title || "");
        all["cover " + title(t.from)] = [p.outX, p.outY, p.outR, p.outRise * 300];
        if (t.turning) all["cover " + title(t.to)] = [p.inX, p.inY, p.inR, p.inRise * 300];
        for (const n of test.names) if (n.opacity > 0.01) all["title " + title(n.song)] = [n.x, n.y, n.scale * 600, n.opacity * 300];
        return all;
    }
    function sample(): void {
        const now = Date.now(), at = test.place();
        test.frames++;
        // A mix moves every other sample, with the map: its speed is over the time between moves.
        if (JSON.stringify(at) === JSON.stringify(test.last)) return;
        const dt = Math.max(16, Math.min(50, now - test.lastAt));
        for (const k in at) if (test.last[k]) at[k].forEach((v, i) => {
            const speed = Math.abs(v - test.last[k][i]) / dt;       // px a millisecond
            if (speed > test.worst) { test.worst = speed; test.worstOf = k + " #" + i + " p " + test.turn.p.toFixed(2); }
        });
        test.last = at;
        test.lastAt = now;
    }
    function watch(): void {
        test.look();
        test.last = test.place();
        test.lastAt = Date.now();
        test.worst = 0;
        test.frames = 0;
        test.sampling = true;
        test.since = Date.now();
    }
    function told(name: string, most: real): void {
        test.sampling = false;
        console.info(name + ": " + test.frames + " samples, fastest " + test.worst.toFixed(2) + " px/ms (" + test.worstOf + ")");
        // Taking a picture holds a frame back: only without them is the speed true.
        test.check(name + " has no jump", (test.worst < most || test.out !== "") && test.frames > 20, [test.worst, test.worstOf, test.frames]);
    }
    function home(name: string, title: string): void {
        const t = test.turn, p = test.page;
        test.check(name + " ends on the new song", !t.turning && t.from.track.title === title && t.spread === 0, [t.turning, t.from.track?.title]);
        test.check(name + " ends in place", Math.abs(p.outX - p.mainX) < 0.01 && Math.abs(p.outR - p.mainR) < 0.01 && p.outRise === 1 && p.inRise === 0, [p.outX, p.mainX, p.outRise]);
        test.check(name + " shows one title", test.names.filter(n => n.opacity > 0).length === (MusicStore.nowPlayingTab === "" ? 1 : 0));
        test.check(name + " takes the colours of the cover", t.from.tinted && Qt.colorEqual(MusicStyle.reliefBase, t.from.base), [t.from.tinted, String(t.from.base)]);
    }
    function id(i: int): string { return "local:" + i; }
    function engine(on: bool, from: int, to: int): void {
        const live = MusicMix.playback;
        live.active = true;
        live.activeTransitionPreset = on ? "echo_drop" : "";
        live.transitionProgress = 0;
        live.inTransition = on;
        live.activeFromId = on ? test.id(from) : "";
        live.activeToId = on ? test.id(to) : "";
    }
    function snap(name: string): void {
        if (!test.out) return;
        test.window.contentItem.children[0].grabToImage(r => r.saveToFile(test.out + "/" + name + ".png"));
    }
    property int shots: 0
    property var hues: []
    readonly property var phases: [
        { start: () => { test.look(); test.hues = [String(test.turn.from.base)]; test.watch(); MusicPlayer.applyCurrentFromQueue(1); },
          done: () => Date.now() - test.since > 1700, end: () => {
            test.told("skip", 4);
            test.home("skip", "Ferrugem");
            test.check("each cover has its colour", String(test.turn.from.base) !== test.hues[0], String(test.turn.from.base));
        } },
        { start: () => { test.watch(); test.engine(true, 1, 2); },
          tick: ms => {
            const at = Math.min(1, ms / test.mixMs);
            // The engine reports a few times a second.
            if (Math.floor(ms / 120) !== test.reported) { test.reported = Math.floor(ms / 120); MusicMix.playback.transitionProgress = at; }
            if (at >= test.shots / 12 && test.shots <= 12) test.snap("mix-" + String(test.shots++).padStart(2, "0"));
            if (at > 0.45 && at < 0.55 && !test.half && MusicStore.nowPlayingTab === "") {
                test.half = true;
                test.check("a mix sets both songs side by side", test.page.outX < test.window.width * 0.35 && test.page.inX > test.window.width * 0.65
                    && test.names.every(n => n.opacity > 0.99), [test.page.outX, test.page.inX]);
            }
            // Past the middle the page is about the song coming in: so are its words.
            const words = at > 0.15 ? test.find(i => i.coming !== undefined && i.syncedPositionSec !== undefined) : null;
            if (words && at < 0.45 && !test.wordsBefore) test.wordsBefore = words.videoId;
            if (words && at > 0.6 && !test.wordsAfter) test.wordsAfter = words.videoId;
            if (at >= 1 && !test.over) { test.over = true; MusicMix.playback.inTransition = false; test.late = Date.now(); }
            // The song changes a little after the transition is over.
            if (test.over && !test.changed && Date.now() - test.late > 200) { test.changed = true; MusicPlayer.applyCurrentFromQueue(2); test.engine(false, 0, 0); }
          },
          done: () => test.changed && Date.now() - test.late > 1200, end: () => {
            test.told("mix", 2.5);
            test.home("mix", "Os Últimos Românticos");
            if (MusicStore.nowPlayingTab === "lyrics")
                test.check("the lyrics change with the page", test.wordsBefore === test.id(1) && test.wordsAfter === test.id(2), [test.wordsBefore, test.wordsAfter]);
            test.snap("mix-end");
        } },
        { start: () => { test.watch(); test.engine(true, 2, 3); MusicMix.playback.transitionProgress = 0.3; },
          tick: ms => { if (ms > 1200 && MusicMix.playback.inTransition) test.engine(false, 0, 0); },
          done: () => Date.now() - test.since > 3600, end: () => {
            test.told("mix called off", 2.5);
            test.home("mix called off", "Os Últimos Românticos");
        } },
        { start: () => {
            MusicStore.nowPlayingOpen = false;
            test.engine(true, 2, 3);
            MusicMix.playback.transitionProgress = 0.5;
            later.start();
          }, done: () => Date.now() - test.since > 1200, end: () => {
            test.look();
            test.check("opened in the middle of a mix", test.turn.turning && test.turn.paired && Math.abs(test.turn.p - 0.5) < 0.05, [test.turn.turning, test.turn.p]);
            test.engine(false, 0, 0);
            MusicPlayer.applyCurrentFromQueue(3);
        } },
        { start: () => { test.watch(); rapid.left = 4; rapid.start(); }, done: () => Date.now() - test.since > 4500, end: () => {
            test.look();
            test.home("skipping fast", test.songs[MusicPlayer.currentIndex][0]);
        } }
    ]
    property int reported: -1
    property bool half: false
    property string wordsBefore: ""
    property string wordsAfter: ""
    property bool over: false
    property bool changed: false
    property real late: 0
    Timer { id: later; interval: 500; onTriggered: MusicStore.nowPlayingOpen = true }
    Timer {
        id: rapid
        property int left: 0
        interval: 180
        repeat: true
        onTriggered: { if (left-- <= 0) { stop(); return; } MusicPlayer.applyCurrentFromQueue((MusicPlayer.currentIndex + 1) % test.songs.length); }
    }
    Timer {
        interval: 16
        repeat: true
        running: test.phase >= 0
        onTriggered: {
            const step = test.phases[test.phase];
            if (!step) {
                console.info(test.failures === 0 ? "RESULT PASS" : "RESULT FAIL " + test.failures);
                Qt.exit(test.failures === 0 ? 0 : 1);
                return;
            }
            if (test.sampling) test.sample();
            if (step.tick) step.tick(Date.now() - test.since);
            if (!step.done()) return;
            step.end();
            test.phase++;
            next.start();
        }
    }
    Timer { id: next; interval: 1; onTriggered: { test.since = Date.now(); test.phases[test.phase]?.start(); } }

    Component.onCompleted: {
        const entry = Qt.createComponent("music.qml");
        if (entry.status !== Component.Ready) {
            console.error(entry.errorString());
            Qt.callLater(() => Qt.exit(1));
            return;
        }
        window = entry.createObject(test).window;
        window.width = Number(Quickshell.env("TURN_W") || 1280);
        window.height = Number(Quickshell.env("TURN_H") || 800);
    }
    Timer {
        running: test.phase < 0 && !ready.running && !panel.running
        repeat: true
        interval: 100
        onTriggered: {
            if (!test.window || !MusicStore.preferencesReady) return;
            Appearance.m3colors.darkmode = !Quickshell.env("TURN_LIGHT");
            test.songs.forEach((s, i) => MusicPlayer.queue.append(MusicPlayer.normalizeTrack({ videoId: "local:" + i, title: s[0], artists: [s[1]], duration: 180,
                thumbnail: "file://" + test.covers + "/" + s[2] + ".png", coverUrl: "file://" + test.covers + "/" + s[2] + ".png" }, "Seu Mix")));
            MusicPlayer.applyCurrentFromQueue(0);
            MusicPlayer.bumpQueueVersion();
            MusicPlayer.state = "playing";
            MusicPlayer.durationMs = 180000;
            MusicPlayer.positionMs = 123000;
            MusicStore.npStyle = "relief";
            MusicStore.nowPlayingTab = Quickshell.env("TURN_TAB") || "";
            MusicStore.nowPlayingOpen = true;
            ready.start();
        }
    }
    Timer { id: ready; interval: 2600; onTriggered: { MusicStore.nowPlayingTab = Quickshell.env("TURN_TAB") || ""; panel.start(); } }
    Timer { id: panel; interval: 900; onTriggered: { test.since = Date.now(); test.phase = 0; test.phases[0].start(); } }
}
