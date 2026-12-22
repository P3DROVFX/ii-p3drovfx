//@ pragma UseQApplication
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
// Endless home: scrolls MUSIC_SCREENS screens and checks that the feed grows, never repeats a
// block key and comes back to the same block after opening another page.
// Env: MUSIC_STYLE, MUSIC_W, MUSIC_H, MUSIC_SCREENS, MUSIC_SHOT (one png per screen: -N.png).
import QtQuick
import Quickshell
import qs.music

ShellRoot {
    id: test
    property var window
    property int step: 0
    property int idle: 0
    property bool busy: false
    property var before: null
    readonly property int screens: Number(Quickshell.env("MUSIC_SCREENS") || 6)
    readonly property string style: Quickshell.env("MUSIC_STYLE") || "rail"

    function find(item, name): var {
        if (!item) return null;
        if (item.objectName === name) return item;
        for (const c of item.children) {
            const hit = find(c, name);
            if (hit) return hit;
        }
        return null;
    }
    function page(): var {
        return find(window.contentItem, "musicHome" + style.charAt(0).toUpperCase() + style.slice(1));
    }
    function fail(text): void {
        console.error("HOME_FEED_FAIL", text);
        Qt.exit(1);
    }
    function finish(): void {
        const feed = MusicStore.homeFeed;
        const keys = feed.blocks.map(b => b.key);
        if (!keys.length) return fail("feed never grew");
        if (new Set(keys).size !== keys.length) return fail("repeated block key");
        const seen = new Set();
        for (const b of feed.blocks) {
            if (b.kind === "chart" || b.ranked) continue;   // charts keep their full order
            for (const i of b.section.items) {
                const id = feed.idOf(i);
                if (seen.has(id)) return fail("repeated item in " + b.key);
                seen.add(id);
            }
        }
        const kinds = {};
        feed.blocks.forEach(b => kinds[b.kind] = (kinds[b.kind] || 0) + 1);
        console.info("HOME_FEED_OK", style, "blocks", keys.length, "items", seen.size, JSON.stringify(kinds));
        Qt.quit();
    }

    Component.onCompleted: {
        window = Qt.createComponent("music.qml").createObject(test).window;
        window.width = Number(Quickshell.env("MUSIC_W") || 1280);
        window.height = Number(Quickshell.env("MUSIC_H") || 800);
    }
    Timer {
        running: true
        repeat: true
        interval: 200
        onTriggered: {
            if (test.busy || !test.window || !MusicStore.preferencesReady) return;
            if (MusicStore.homeStyle !== test.style) {
                MusicStore.homeStyle = test.style;
                return;
            }
            if (["idle", "loading"].includes(MusicStore.homeStatus) || MusicStore.tastePending) return;
            const list = test.page();
            if (test.before) {
                if (MusicNav.currentPage !== "home") return MusicNav.back();
                if (!list || ++test.idle < 5) return;
                const now = list.captureFn();
                if (now.index !== test.before.index || Math.abs(now.offset - test.before.offset) > 2)
                    return test.fail("scroll lost: " + JSON.stringify(test.before) + " -> " + JSON.stringify(now));
                return test.finish();
            }
            if (!list) return;
            // Covers need a moment after the last block landed.
            if (MusicStore.homeFeed.loading) { test.idle = 0; return; }
            if (++test.idle < Number(Quickshell.env("MUSIC_IDLE") || 3)) return;
            test.idle = 0;
            const next = () => {
                if (++test.step >= test.screens) {
                    test.before = list.captureFn();
                    MusicNav.go("history");
                } else list.contentY = Math.min(list.contentY + list.height * 0.92, list.originY + list.contentHeight - list.height);
                test.busy = false;
            };
            const path = Quickshell.env("MUSIC_SHOT");
            if (!path) return next();
            test.busy = true;
            test.window.contentItem.children[0].grabToImage(result => {
                result.saveToFile(path.replace(/\.png$/, "-" + test.step + ".png"));
                next();
            });
        }
    }
}
