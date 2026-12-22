//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
// The marquee and curtain queue never runs out: recommendations load by themselves, show after
// the queue, play with "next" and load again when all were used. Run: python3 tests/test_np_queue.py
import QtQuick
import QtQuick.Controls
import Quickshell
import qs.music

ApplicationWindow {
    id: win
    visible: true
    width: 440
    height: 900
    property int step: 0
    property int failures: 0
    function check(name: string, got, want): void {
        const ok = JSON.stringify(got) === JSON.stringify(want);
        if (!ok) win.failures++;
        console.info((ok ? "PASS " : "FAIL ") + name + (ok ? "" : " got " + JSON.stringify(got)));
    }
    function songs(ids): var { return ids.map(id => ({ videoId: id, title: "Song " + id, artists: ["Artist"], duration: 200 })); }
    function related(): int { return MusicStore.backend._fakeCalls.filter(c => c.op === "related").length; }
    function queued(): var {
        const out = [];
        for (let i = 0; i < MusicPlayer.queue.count; i++) out.push(MusicPlayer.queue.get(i).videoId);
        return out;
    }
    function start(ids): void {
        MusicPlayer.resetQueuePager();
        MusicPlayer.queue.clear();
        for (const t of win.songs(ids)) MusicPlayer.queue.append(MusicPlayer.normalizeTrack(t, "Mix"));
        MusicPlayer.applyCurrentFromQueue(0);
        MusicPlayer.bumpQueueVersion();
    }
    function next(): void {
        MusicStore.backend._fakeQueueJumpBaseIds = win.queued();
        MusicPlayer.next();
    }
    function rows(item): var {
        let out = [];
        for (const c of item?.children || []) {
            if (c.chosen !== undefined && c.song && c.visible) out.push({ y: c.mapToItem(view, 0, 0).y, row: c, id: (c.playing ? "*" : c.played ? "-" : c.index < 0 ? "+" : "") + c.song.videoId });
            else out = out.concat(win.rows(c));
        }
        return out;
    }
    function shown(): var { return win.rows(view.item).sort((a, b) => a.y - b.y).map(r => r.id); }
    readonly property var ids: more.items.map(i => i.videoId)

    NowPlayingSuggestions { id: more; active: true }
    Loader {
        id: view
        anchors.fill: parent
        active: false
        sourceComponent: NowPlayingUpNext { suggestions: more }
    }

    property var before: []
    readonly property var steps: [
        () => {
            MusicIntegrations.ready = true;
            MusicIntegrations.prefs = { private: false };
            MusicStore.backend._fakeTracks = win.songs(["r1", "r2", "r3", "r4", "r5", "r6", "r7"]);
            win.start(["a1"]);
        },
        () => {
            win.check("last song loads recommendations with the queue closed", win.ids.length, 7);
            win.check("next has where to go", MusicPlayer.canNext, true);
            view.active = true;
        },
        () => {
            win.check("recommendations show after the queue", win.shown(), ["*a1", "+r1", "+r2", "+r3", "+r4", "+r5", "+r6", "+r7"]);
            win.before = win.rows(view.item).sort((a, b) => a.y - b.y).map(r => r.row);
            win.next();
        },
        () => {
            win.check("next plays the first recommendation", MusicPlayer.current.videoId, "r1");
            win.check("nothing else moves", win.shown(), ["-a1", "*r1", "+r2", "+r3", "+r4", "+r5", "+r6", "+r7"]);
            MusicStore.backend._fakeQueueJumpBaseIds = win.queued();
            more.play(1);
        },
        () => {
            win.check("a click plays that song and keeps the skipped ones", win.shown(), ["-a1", "-r1", "-r2", "*r3", "+r4", "+r5", "+r6", "+r7"]);
            const now = win.rows(view.item).sort((a, b) => a.y - b.y).map(r => r.row);
            win.check("the rows that stay are the same ones", [4, 5, 6, 7].every(i => now[i] === win.before[i]), true);
            win.check("no new request while enough are left", win.related(), 1);
            MusicStore.backend._fakeTracks = win.songs(["r5", "n1", "n2", "n3", "n4"]);
            win.next();
        },
        () => {
            win.check("few left: more follow, in the same order", win.ids, ["r5", "r6", "r7", "n1", "n2", "n3", "n4"]);
            win.check("from one more request", win.related(), 2);
            MusicStore.backend._fakeQueueJumpBaseIds = win.queued();
            more.play(6);
        },
        () => {
            win.check("used up with nothing new: asks once", [win.ids, win.related()], [[], 3]);
            win.check("and says so", more.note.length > 0, true);
            MusicStore.backend._fakeTracks = win.songs(["b2", "s1", "s2", "s3", "s4"]);
            win.start(["b1", "b2", "b3"]);
        },
        () => {
            win.check("new queue: its own, without repeats", win.shown(), ["*b1", "b2", "b3", "+s1", "+s2", "+s3", "+s4"]);
            win.start(Array.from({ length: 60 }, (_, i) => "c" + i));
        },
        () => {
            win.check("long queue: nothing until its end", [win.ids, more.nearEnd], [[], false]);
            const top = (view.item.contentY - view.item.originY) / view.item.pitch;
            win.check("opens on the next song", Math.round(top * 100) / 100, 1);
            MusicPlayer.applyCurrentFromQueue(40);
        },
        () => {
            win.check("follows a far song", Math.round((view.item.contentY - view.item.originY) / view.item.pitch * 100) / 100, 41);
        },
        () => {
            win.check("end of a long queue loads them", win.ids.length, 5);
            MusicStore.backend._fakeFilters = [{ id: "familiar", kind: "familiar", title: "Conhecidas" }, { id: "RDATgFXv", kind: "style", title: "Rock" }];
            MusicStore.backend._fakeTracks = win.songs(["f1", "f2", "f3", "f4", "f5"]);
            win.start(["d1"]);
        },
        () => {
            win.check("filters come with the songs", more.filters.map(f => f.id), ["", "familiar", "RDATgFXv"]);
            win.check("a style keeps its own name", more.filters[2].label, "Rock");
            MusicStore.backend._fakeTracks = win.songs(["k1", "k2", "k3", "k4", "k5"]);
            MusicPlayer.setQueueRecFilter("familiar");
        },
        () => {
            const asked = MusicStore.backend._fakeCalls.filter(c => c.op === "related").pop();
            win.check("a filter asks for its songs", [asked.videoId, asked.filter, asked.more, win.ids], ["d1", "familiar", false, ["k1", "k2", "k3", "k4", "k5"]]);
            win.check("and playback follows them", MusicStore.backend._fakeCalls.filter(c => c.op === "queueRecommendations").pop().tracks.map(t => t.videoId), win.ids);
            MusicStore.backend._fakeTracks = win.songs(["k6", "k7", "k8", "k9"]);
            MusicStore.backend._fakeQueueJumpBaseIds = win.queued();
            more.play(2);
        },
        () => {
            const asked = MusicStore.backend._fakeCalls.filter(c => c.op === "related").pop();
            win.check("more of the same filter, from the same song", [asked.videoId, asked.filter, asked.more, win.ids], ["d1", "familiar", true, ["k4", "k5", "k6", "k7", "k8", "k9"]]);
            MusicStore.backend._fakeMode = "empty";
            MusicPlayer.setQueueRecFilter("RDATgFXv");
        },
        () => {
            win.check("an empty filter changes nothing", [MusicPlayer.queueRecFilter, win.ids.length], ["familiar", 6]);
            MusicStore.backend._fakeMode = "tracks";
            win.start(["e1"]);
            win.check("a new queue starts without a filter", MusicPlayer.queueRecFilter, "");
            MusicStore.backend._fakeTracks = [["local:1", 3], ["local:2", 0], ["local:3", 1], ["local:4", 0]].map(p => Object.assign(win.songs([p[0]])[0], { playCount: p[1] }));
            win.start(["local:9"]);
        },
        () => {
            win.check("own files: known or new", more.filters.map(f => f.id), ["", "familiar", "discover"]);
            const before = win.related();
            MusicPlayer.setQueueRecFilter("discover");
            win.check("filtered here", [win.ids, win.related()], [["local:2", "local:4"], before]);
            MusicIntegrations.prefs = { private: true };
        },
        () => {
            win.check("private mode: none", [win.ids, more.note.length > 0], [[], true]);
            console.info(win.failures === 0 ? "RESULT PASS" : "RESULT FAIL " + win.failures);
            Qt.exit(win.failures === 0 ? 0 : 1);
        }
    ]
    Timer {
        running: true
        repeat: true
        interval: 700
        onTriggered: if (MusicStore.preferencesReady && win.step < win.steps.length) win.steps[win.step++]()
    }
}
