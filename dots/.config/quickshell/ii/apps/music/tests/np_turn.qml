//@ pragma UseQApplication
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
// The other Now Playing designs (TURN_STYLE) going from one song to the next: a skip, a step back,
// a mix, a mix that is called off and fast skips. Follows every cover and name frame by frame:
// nothing may jump, pop or leave the page empty. TURN_OUT: folder for pictures of the way.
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
    readonly property string style: Quickshell.env("TURN_STYLE") || "cover"
    property var turn: null
    property var items: []
    function look(): void {
        const host = test.find(i => i.badgeOf !== undefined && i.turn !== undefined);
        test.turn = host.turn;
        const items = [];
        test.each(test.window.contentItem, i => i.homeX !== undefined && i.pairScale !== undefined, i => items.push(i));
        test.items = items;
    }
    // Where each song's pieces are on the window: a cover, a name.
    function place(): var {
        const all = {};
        test.items.forEach(i => {
            if (i.opacity < 0.01) return;
            const a = i.mapToItem(null, 0, 0), b = i.mapToItem(null, i.width, 0);
            all[Math.floor(test.items.indexOf(i) / 2) + " " + i.song.track?.title] = [a.x, a.y, b.x, i.opacity * 300];
        });
        all.bar = [test.turn.ratio * 600];
        return all;
    }
    function sample(): void {
        const now = Date.now(), dt = Math.max(16, now - test.lastAt), at = test.place();
        for (const k in at) if (test.last[k]) at[k].forEach((v, i) => {
            const speed = Math.abs(v - test.last[k][i]) / dt;       // px a millisecond
            if (speed > test.worst) { test.worst = speed; test.worstOf = k + " #" + i + " p " + test.turn.p.toFixed(2); }
        });
        // Nothing leaves or arrives in full view, and there is always something to read
        // (what has no room to pass by, `strip` false, may be fainter).
        for (const k in test.last) if (k !== "bar" && !at[k] && test.last[k][3] > 60) test.popped = k + " left";
        for (const k in at) if (k !== "bar" && !test.last[k] && at[k][3] > 60) test.popped = k + " came";
        for (let g = 0; g < test.items.length; g += 2)
            if (test.items[g].parent?.visible) test.faintest = Math.min(test.faintest, (test.items[g].opacity + test.items[g + 1].opacity) * (test.items[g].strip ? 1 : 1.4));
        test.last = at;
        test.lastAt = now;
        test.frames++;
    }
    property string popped: ""
    property real faintest: 1
    function watch(): void {
        test.look();
        test.last = test.place();
        test.lastAt = Date.now();
        test.worst = 0;
        test.frames = 0;
        test.popped = "";
        test.faintest = 1;
        test.sampling = true;
        test.since = Date.now();
    }
    function told(name: string, most: real): void {
        test.sampling = false;
        console.info(name + ": " + test.frames + " samples, fastest " + test.worst.toFixed(2) + " px/ms (" + test.worstOf + "), faintest " + test.faintest.toFixed(2));
        // Taking a picture holds a frame back: only without them is the speed true.
        // What crosses a whole page is fast at its middle: the limit follows how far it goes.
        most = Math.max(most, ...test.items.filter(i => i.parent?.visible).map(i => i.travel / 230));
        test.check(name + " has no jump", (test.worst < most || test.out !== "") && test.frames > 20, [test.worst, test.worstOf, test.frames]);
        test.check(name + " has nothing popping", test.popped === "" || test.out !== "", test.popped);
        test.check(name + " never empties the page", test.faintest > 0.35, test.faintest);
    }
    function home(name: string, title: string): void {
        const t = test.turn;
        test.check(name + " ends on the new song", !t.turning && t.from.track.title === title, [t.turning, t.from.track?.title]);
        test.check(name + " ends in place", test.items.every(i => i.coming ? i.opacity === 0 : Math.abs(i.x - i.homeX) < 0.01 && Math.abs(i.y - i.homeY) < 0.01 && i.scale === 1 && i.opacity === 1),
            test.items.map(i => [i.coming, i.x - i.homeX, i.y - i.homeY, i.scale, i.opacity]));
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
        { start: () => { test.watch(); MusicPlayer.applyCurrentFromQueue(1); MusicPlayer.positionMs = 0; },
          tick: ms => { if (ms / 100 >= test.shots && test.shots < 12) test.snap("skip-" + String(test.shots++).padStart(2, "0")); },
          done: () => Date.now() - test.since > 1700, end: () => { test.told("skip", 4); test.home("skip", "Ferrugem"); test.shots = 0; } },
        { start: () => { test.watch(); MusicPlayer.applyCurrentFromQueue(0); },
          done: () => Date.now() - test.since > 1700, end: () => {
            test.told("step back", 4);
            test.home("step back", "Luz de Neon");
            MusicPlayer.applyCurrentFromQueue(1);
        } },
        { start: () => {}, done: () => Date.now() - test.since > 1500, end: () => { MusicPlayer.positionMs = 160000; } },
        { start: () => { test.watch(); test.engine(true, 1, 2); MusicMix.playback.nextMixDurationMs = 9000; },
          tick: ms => {
            const at = Math.min(1, ms / test.mixMs);
            if (Math.floor(ms / 120) !== test.reported) { test.reported = Math.floor(ms / 120); MusicMix.playback.transitionProgress = at; }
            if (at >= test.shots / 12 && test.shots <= 12) test.snap("mix-" + String(test.shots++).padStart(2, "0"));
            if (at >= 1 && !test.over) { test.over = true; MusicMix.playback.inTransition = false; test.late = Date.now(); }
            if (test.over && !test.changed && Date.now() - test.late > 200) { test.changed = true; MusicPlayer.applyCurrentFromQueue(2); MusicPlayer.positionMs = 9000; test.engine(false, 0, 0); }
          },
          done: () => test.changed && Date.now() - test.late > 1200, end: () => { test.told("mix", 2.5); test.home("mix", "Os Últimos Românticos"); test.snap("mix-end"); } },
        { start: () => { test.watch(); test.engine(true, 2, 3); MusicMix.playback.transitionProgress = 0.3; },
          tick: ms => { if (ms > 1200 && MusicMix.playback.inTransition) test.engine(false, 0, 0); },
          done: () => Date.now() - test.since > 3600, end: () => { test.told("mix called off", 2.5); test.home("mix called off", "Os Últimos Românticos"); } },
        { start: () => { test.watch(); rapid.left = 4; rapid.start(); }, done: () => Date.now() - test.since > 4500, end: () => {
            test.look();
            test.home("skipping fast", test.songs[MusicPlayer.currentIndex][0]);
        } }
    ]
    property int reported: -1
    property bool over: false
    property bool changed: false
    property real late: 0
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
            test.sampling = false;
            test.since = Date.now();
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
            MusicStore.npStyle = test.style;
            MusicStore.nowPlayingTab = Quickshell.env("TURN_TAB") || "";
            MusicStore.nowPlayingOpen = true;
            ready.start();
        }
    }
    Timer { id: ready; interval: 2600; onTriggered: { MusicStore.nowPlayingTab = Quickshell.env("TURN_TAB") || ""; panel.start(); } }
    Timer { id: panel; interval: 900; onTriggered: { test.since = Date.now(); test.phase = 0; test.phases[0].start(); } }
}
