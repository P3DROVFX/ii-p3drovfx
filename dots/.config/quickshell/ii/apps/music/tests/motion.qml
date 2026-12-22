//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
// Movement of the real app with a synthetic pointer: lists that grow keep their scroll, the
// source pill follows the hand, covers and play buttons ease in and out on hover, and the side
// panel of Now playing slides without moving the cover. MUSIC_SHOT saves frames of each step.
// Run by test_motion.py.
import QtQuick
import QtQuick.Controls
import QtTest
import Quickshell
import qs.music

ShellRoot {
    id: test
    property var window
    property bool begun: false
    readonly property string shots: Quickshell.env("MUSIC_SHOT") || ""
    function check(ok, name): void { console.warn((ok ? "PASS " : "FAIL ") + name); }
    function find(item, accept): var {
        if (!item || !item.visible) return null;
        if (accept(item)) return item;
        for (const c of item.children) {
            const hit = find(c, accept);
            if (hit) return hit;
        }
        return null;
    }
    function scene(accept): var { return find(window.contentItem, accept); }

    Component.onCompleted: {
        const entry = Qt.createComponent("music.qml");
        if (entry.status !== Component.Ready) {
            console.error(entry.errorString());
            Qt.quit();
            return;
        }
        window = entry.createObject(test).window;
        window.width = 1500;
        window.height = 800;
    }
    Timer {
        running: true
        repeat: true
        interval: 200
        onTriggered: {
            if (test.begun || !test.window || !MusicStore.preferencesReady || ["idle", "loading"].includes(MusicStore.homeStatus)) return;
            test.begun = true;
            tester.createObject(test.window.contentItem).run();
        }
    }
    Component {
        id: tester
        Item {
            id: host
            function run(): void {
                try { tc.steps(); } catch (e) { test.check(false, "exception " + e + " " + e.stack); }
                console.warn("DONE");
                Qt.quit();
            }
            TestCase {
                id: tc
                name: "motion"
                when: false
                function shot(name): void {
                    if (!test.shots) return;
                    let saved = false;
                    test.window.contentItem.children[0].grabToImage(r => { r.saveToFile(test.shots.replace(/\.png$/, "-" + name + ".png")); saved = true; });
                    for (let i = 0; i < 40 && !saved; i++) wait(25);
                }
                // Samples `read` every frame-ish while something moves.
                function sample(ms, read): var {
                    const out = [];
                    const t0 = Date.now();
                    while (Date.now() - t0 < ms) { out.push(read()); wait(8); }
                    return out;
                }
                function steps(): void {
                    MusicStore.homeStyle = "rail";
                    MusicStore.npStyle = "classic";
                    MusicStore.playlists = Array.from({ length: 14 }, (_, i) => ({ id: "PL" + i, title: "Playlist " + i, coverUrl: MusicStore.homeData.sections[0].items[i % 8].thumbnail }));
                    wait(1200);

                    // Hover: cover → shape and back, play button in and out.
                    const tile = test.scene(it => it.item?.videoId && it.engaged === false && it.itemIndex === 1 && it.contentItem && it.implicitHeight === MusicStyle.tileHeight)
                        || test.scene(it => it.item?.videoId && it.engaged === false && it.itemIndex === 1);
                    test.check(!!tile, "found_a_song_tile");
                    const cover = test.find(tile, it => it.hoverShape !== undefined && it.lifted !== undefined);
                    const reveal = test.find(tile, it => it.reveal !== undefined) || (() => {
                        const walk = it => it.reveal !== undefined ? it : Array.from(it.children).map(walk).find(Boolean);
                        return walk(tile);
                    })();
                    mouseMove(tile, tile.width / 2, tile.height / 2);
                    const rise = sample(250, () => [cover.morph, reveal.reveal]);
                    test.check(rise.some(v => v[0] > 0.02 && v[0] < 0.98), "cover_eases_into_the_shape");
                    test.check(rise.some(v => v[1] > 0.02 && v[1] < 0.98), "play_eases_in");
                    shot("hover-mid");
                    wait(500);
                    test.check(cover.morph === 1 && cover.morphShown && reveal.reveal === 1, "shape_settled");
                    shot("hover");
                    mouseMove(test.window.contentItem, 600, 5);
                    const fall = sample(250, () => [cover.morph, reveal.reveal, reveal.active]);
                    test.check(fall.some(v => v[1] > 0.02 && v[1] < 0.98 && v[2]), "play_eases_out");
                    wait(500);
                    test.check(cover.morph === 0 && !cover.morphing && !reveal.active, "hover_leaves_nothing_behind");

                    // A list that grows stays where it is.
                    MusicNav.go("liked");
                    wait(900);
                    const page = test.scene(it => it.pager && it.rowData !== undefined);
                    const more = n => ({ data: { cursor: "c" + n, hasMore: true, items: Array.from({ length: 60 }, (_, i) => ({ type: "song", videoId: ("p" + n + "x" + i).padEnd(11, "0"), title: "Song " + n + "." + i, artists: ["A"], duration: 100, thumbnail: "" })) } });
                    page.pager.apply(more(0), true);
                    wait(200);
                    page.contentY = page.originY + page.contentHeight - page.height;
                    wait(200);
                    const was = page.contentY - page.originY;
                    page.pager.apply(more(1), true);
                    wait(400);
                    test.check(page.count === page.rowData.length && page.count > 120, "rows_are_added");
                    test.check(was > 2000 && Math.abs(page.contentY - page.originY - was) < 2, "scroll_stays_when_more_arrives");
                    shot("liked");

                    // The rail: grouped playlists, and the source pill under the hand.
                    MusicNav.openPlaylist("Playlist 1", "PL1");
                    wait(700);
                    shot("rail");
                    const rail = test.scene(it => it.sliding !== undefined && it.slideX !== undefined);
                    const y = rail.height / 2;
                    mousePress(rail, 30, y);
                    let followed = true;
                    for (let x = 34; x <= 100; x += 6) {
                        mouseMove(rail, x, y);
                        if (x > 60 && (!rail.sliding || Math.abs(rail.slideX - (x - 30)) > 14)) followed = false;
                    }
                    shot("slide");
                    test.check(followed, "pill_follows_the_hand");
                    mouseRelease(rail, 100, y);
                    wait(700);
                    test.check(MusicSources.local && !rail.sliding, "let_go_picks_the_nearest_source");
                    mouseClick(rail, 30, y);
                    wait(700);
                    test.check(MusicSources.online, "a_click_still_picks");

                    // Now playing: the panel slides, the cover keeps its height on the page.
                    const songs = MusicStore.homeData.sections[0].items;
                    for (const t of songs.slice(0, 6)) MusicPlayer.queue.append(MusicPlayer.normalizeTrack(t, "Mix"));
                    MusicPlayer.applyCurrentFromQueue(0);
                    MusicStore.nowPlayingTab = "queue";
                    MusicStore.nowPlayingOpen = true;
                    wait(1500);
                    const np = test.scene(it => it.panelReveal !== undefined && it.shownTab !== undefined);
                    for (const style of ["classic", "clean", "cover"]) {
                        MusicStore.npStyle = style;
                        MusicStore.nowPlayingTab = "queue";
                        wait(900);
                        const art = test.find(np, it => it.decodeSize > 0);
                        const top = () => art ? Math.round(art.mapToItem(np, 0, art.height / 2).y) : 0;
                        const y0 = top();
                        MusicStore.nowPlayingTab = "related";
                        wait(500);
                        const y1 = top();
                        MusicStore.nowPlayingTab = "lyrics";
                        wait(500);
                        test.check(y0 === y1 && y1 === top(), style + "_cover_stays_between_tabs");
                        shot(style + "-open");
                        np.showTab("lyrics");
                        const closing = sample(700, () => [np.panelReveal, top(), Date.now()]);
                        const mid = closing.filter(v => v[0] > 0 && v[0] < 1);
                        const gaps = mid.map((v, i) => i ? v[2] - mid[i - 1][2] : 0);
                        console.warn(style, "closing", mid.length, "steps, longest", Math.max(...gaps), "ms");
                        test.check(mid.length > 5 && np.panelReveal === 0, style + "_panel_closes_smoothly");
                        test.check(closing.every(v => Math.abs(v[1] - y0) <= 1), style + "_cover_keeps_its_height");
                        np.showTab("lyrics");
                        const opening = sample(200, () => [np.panelReveal, top(), Date.now()]);
                        shot(style + "-opening");
                        opening.push(...sample(500, () => [np.panelReveal, top(), Date.now()]));
                        const omid = opening.filter(v => v[0] > 0 && v[0] < 1);
                        console.warn(style, "opening", omid.length, "steps, longest", Math.max(...omid.map((v, i) => i ? v[2] - omid[i - 1][2] : 0)), "ms");
                        test.check(omid.length > 5 && np.panelReveal === 1, style + "_panel_opens_smoothly");
                    }
                }
            }
        }
    }
}
