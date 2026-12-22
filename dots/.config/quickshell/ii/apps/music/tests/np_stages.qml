//@ pragma UseQApplication
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
// Marquee and curtain Now Playing: which tab they open on, Escape, seeking on the title and
// the bars, and reordering the queue. Run: MUSIC_FAKE=empty python3 tests/run_test.py np_stages.qml
import QtQuick
import Quickshell
import qs.music

ShellRoot {
    id: test
    property var window
    property int step: 0
    property int failures: 0
    function check(name: string, ok: bool, got): void {
        if (!ok) test.failures++;
        console.info((ok ? "PASS " : "FAIL ") + name + (ok ? "" : " got " + JSON.stringify(got)));
    }
    function find(item, match): var {
        if (!item) return null;
        if (match(item)) return item;
        for (const c of item.children || []) {
            const hit = test.find(c, match);
            if (hit) return hit;
        }
        return null;
    }
    readonly property var steps: [
        () => {
            const ids = ["aaaaaaaaaa1", "aaaaaaaaaa2", "aaaaaaaaaa3", "aaaaaaaaaa4"];
            ids.forEach((id, i) => MusicPlayer.queue.append(MusicPlayer.normalizeTrack({ videoId: id, title: "Song number " + (i + 1), artists: ["Artist"], duration: 200 }, "Mix")));
            MusicPlayer.applyCurrentFromQueue(0);
            MusicPlayer.bumpQueueVersion();
            MusicPlayer.durationMs = 200000;
            MusicPlayer.state = "paused";
            MusicStore.npStyle = "marquee";
            MusicStore.nowPlayingTab = "queue";
            MusicStore.nowPlayingOpen = true;
        },
        () => {
            test.check("marquee opens on the title", MusicStore.nowPlayingTab === "", MusicStore.nowPlayingTab);
            const t = test.find(test.window.contentItem, i => i.atCapTop !== undefined && i.visible);
            test.check("title is laid out", !!t?.layout, null);
            if (!t?.layout) return;
            for (const r of [0.1, 0.5, 0.9]) {
                t.ratio = r;
                const back = t.ratioAt(t.at.x, t.layout.lines[t.at.line].baseline - 10);
                test.check("point and position agree at " + r, Math.abs(back - r) < 0.001, back);
            }
            test.check("no line leaves the page", t.layout.lines.every(l => l.ink <= t.width + 1), t.layout.lines.map(l => l.ink));
            MusicStore.nowPlayingOpen = false;
        },
        () => MusicStore.openQueuePanel(),
        () => {
            test.check("queue request opens the queue", MusicStore.nowPlayingTab === "queue", MusicStore.nowPlayingTab);
            const q = test.find(test.window.contentItem, i => i.rowHeight !== undefined && i.beginDrag !== undefined && i.visible);
            test.check("every song keeps a full row", q?.pitch > 60 && q?.contentHeight >= q?.pitch * 4, [q?.pitch, q?.contentHeight]);
            if (!q) return;
            q.beginDrag(1, q.originY + q.pitch - q.contentY + 10);
            q.pointerY += q.pitch * 2;
            q.updateDrag();
            q.endDrag();
            const order = [0, 1, 2, 3].map(i => MusicPlayer.queue.get(i).videoId.slice(-1)).join("");
            test.check("drag moves the song", order === "1342", order);
            const np = test.find(test.window.contentItem, i => i.shownTab !== undefined && i.coverStyle !== undefined);
            np.showTab("queue");
            test.check("same tab goes back to the title", MusicStore.nowPlayingTab === "", MusicStore.nowPlayingTab);
            MusicStore.npStyle = "curtain";
        },
        () => {
            const bars = test.find(test.window.contentItem, i => i.scrubbed !== undefined && i.visible);
            test.check("curtain has its bars", !!bars && bars.count >= 5, bars?.count);
            if (!bars) return;
            bars.scrubbed(0.5);
            test.check("scrubbing moves the current bar", bars.current === Math.floor(bars.count / 2), bars.current);
            bars.released();
            test.check("release seeks", Math.abs(MusicPlayer.positionMs - 100000) < 1, MusicPlayer.positionMs);
            MusicStore.nowPlayingTab = "lyrics";
        },
        () => MusicStore.nowPlayingTab = "related",
        () => MusicStore.npStyle = "clean",
        () => MusicStore.nowPlayingOpen = false,
        () => { MusicStore.npStyle = "clean"; MusicStore.nowPlayingOpen = true; },
        () => {
            const shell = test.find(test.window.contentItem, i => i.pageOpacity !== undefined);
            test.check("clean hides the page under it", shell?.pageOpacity === 0, shell?.pageOpacity);
            MusicStore.npStyle = "classic";
            test.check("classic hides the page under it", shell?.pageOpacity === 0, shell?.pageOpacity);
            MusicStore.nowPlayingOpen = false;
        },
        () => {
            const shell = test.find(test.window.contentItem, i => i.pageOpacity !== undefined);
            test.check("closing brings the page back", shell?.pageOpacity === 1, shell?.pageOpacity);
        },
        () => {
            console.info(test.failures === 0 ? "RESULT PASS" : "RESULT FAIL " + test.failures);
            Qt.exit(test.failures === 0 ? 0 : 1);
        }
    ]
    Component.onCompleted: {
        const entry = Qt.createComponent("music.qml");
        if (entry.status !== Component.Ready) {
            console.error(entry.errorString());
            Qt.exit(1);
            return;
        }
        window = entry.createObject(test).window;
        window.width = 1280;
        window.height = 800;
    }
    Timer {
        running: true
        repeat: true
        interval: 700
        onTriggered: if (test.window && MusicStore.preferencesReady && test.step < test.steps.length) test.steps[test.step++]()
    }
}
