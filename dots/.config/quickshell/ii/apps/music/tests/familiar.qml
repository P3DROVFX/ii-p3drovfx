//@ pragma UseQApplication
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
// The familiar shelves: made only of known songs, none twice, on the page and along the feed; and
// the pull at the top of the home, which changes them. Env: MUSIC_STYLE.
import QtQuick
import QtTest
import Quickshell
import qs.music

ShellRoot {
    id: test
    property var window
    property var tester: null
    property int step: 0
    property int wait: 0
    property int failures: 0
    property string before: ""
    property int revision: 0
    readonly property string style: Quickshell.env("MUSIC_STYLE") || "rail"
    function check(name, ok): void {
        if (!ok) failures++;
        console.info((ok ? "PASS " : "FAIL ") + name);
    }
    function find(item, name): var {
        if (!item) return null;
        if (item.objectName === name) return item;
        for (const c of item.children) {
            const hit = find(c, name);
            if (hit) return hit;
        }
        return null;
    }
    function page(): var { return find(window.contentItem, "musicHome" + style.charAt(0).toUpperCase() + style.slice(1)); }
    function drag(list, distance): void {
        const p = list.mapToItem(tester.parent, 6, list.height * 0.35);
        tester.mousePress(tester.parent, p.x, p.y);
        for (let i = 1; i <= 10; i++) tester.mouseMove(tester.parent, p.x, p.y + distance * i / 10, 20);
    }
    function drop(list, distance): void {
        const p = list.mapToItem(tester.parent, 6, list.height * 0.35);
        tester.mouseRelease(tester.parent, p.x, p.y + distance);
    }
    Component.onCompleted: {
        window = Qt.createComponent("music.qml").createObject(test).window;
        window.width = 1280;
        window.height = 800;
        keys.createObject(window.contentItem);
    }
    Component {
        id: keys
        TestCase {
            when: false
            Component.onCompleted: test.tester = this
        }
    }
    Timer {
        running: true
        repeat: true
        interval: 300
        onTriggered: {
            const s = MusicStore;
            if (!s.preferencesReady) return;
            if (s.homeStyle !== test.style) return void (s.homeStyle = test.style);
            if (!["ready", "partial"].includes(s.homeStatus) || s.tastePending || s.homeRefreshing || s.homeFeed.loading) return;
            if (++test.wait < 3) return;
            test.wait = 0;
            const list = test.page();
            const shelves = s.familiar.opening;
            const ids = shelves.reduce((l, x) => l.concat(x.items.map(i => i.videoId || i.browseId)), []);
            switch (test.step++) {
            case 0: {
                test.check("opening shelves: " + shelves.map(x => x.id).join(" "), shelves.length >= 4);
                test.check("no song twice", new Set(ids).size === ids.length);
                test.check("known songs only", ids.every(i => /^(x*[opq]|ALB)/.test(i)));
                const drawn = list.base.filter(b => b.section?.yours).length;
                test.check("all of them on the page", drawn === shelves.length);
                test.check("forgotten favorites first, whole: " + shelves[0].items.length, shelves[0].id === "while" && shelves[0].items.length >= 15);
                test.check("near the top", list.base.findIndex(b => b.section?.yours) <= 4);
                const mine = s.homeFeed.blocks.filter(b => b.section.yours);
                test.check("and along the feed: " + mine.length, mine.length > 0
                    && mine.every(b => b.section.items.every(i => !ids.includes(i.videoId || i.browseId))));
                test.before = ids.join();
                test.revision = s.homeFeed.revision;
                test.drag(list, 60);
                test.check("a short pull is not enough", list.pull > 0 && !list.armed);
                test.drop(list, 60);
                break;
            }
            case 1:
                test.check("and nothing loads", s.homeFeed.revision === test.revision);
                test.drag(list, 300);
                test.check("a long one is", list.armed);
                test.drop(list, 300);
                test.check("let go: it refreshes with the page in place", s.homeRefreshing && s.homeStatus === "ready" && s.homeFeed.fresh);
                break;
            case 2:
                test.check("once", s.homeFeed.revision === test.revision + 1);
                test.check("other shelves", shelves.length >= 4 && ids.join() !== test.before);
                test.check("back at the top", Math.abs(list.contentY - list.originY) < 2);
                list.positionViewAtEnd();
                break;
            case 3:
                test.check("the feed goes on: " + s.homeFeed.blocks.length, s.homeFeed.blocks.length > 0);
                test.check("the service's few open ours", s.familiar.takeForgotten({ title: "Forgotten favorites", items: [{ type: "song", videoId: "xxxxxxxz001", title: "z", artists: ["Z"] }] }));
                s.familiar.deal(null);
                test.check("from the next deal on", s.familiar.opening[0].items[0].videoId === "xxxxxxxz001" && s.familiar.opening[0].items.length >= 15);
                MusicNav.go("listenagain", { title: "Listen again" });
                break;
            case 4: {
                const flat = test.find(test.window.contentItem, "musicListenAgain");
                test.check("the listen again page: " + (flat?.count ?? 0) + " rows", !!flat && flat.count > 5);
                s.forgetHome();
                test.check("nothing of the account stays", !s.familiar.dealt && s.familiar.next(new Set()) === null);
                console.info(test.failures ? "RESULT FAIL" : "RESULT PASS");
                Qt.exit(test.failures ? 1 : 0);
            }
            }
        }
    }
}
