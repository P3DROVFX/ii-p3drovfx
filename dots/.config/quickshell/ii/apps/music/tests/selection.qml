//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
import QtQuick
import QtQuick.Controls
import QtTest
import Quickshell
import qs.music
import "music/pages/ListLogic.js" as ListLogic

// Picking and dragging rows with a synthetic pointer, and the order/filter of lists.
// Run by test_selection.py.
ApplicationWindow {
    id: win
    visible: true
    width: 900
    height: 700
    property var landed: null
    property int played: -1
    readonly property var songs: ["Água", "beta", "Zeta", "casa", "delta"].map((t, i) => ({
        type: "song", videoId: "id" + i + "00000000".slice(0, 8), title: t, artists: [i % 2 ? "Bia" : "Ana"], album: "Al" + (5 - i), duration: 100
    }))
    function check(ok, name): void { console.warn((ok ? "PASS " : "FAIL ") + name); }

    ListView {
        id: view
        width: 600
        height: 500
        model: win.songs
        delegate: MusicTrackRow {
            required property var modelData
            required property int index
            width: view.width
            item: modelData
            itemIndex: index
            onActivated: win.played = index
        }
    }
    Rectangle {
        x: 650; y: 100; width: 200; height: 60
        MusicDropZone { label: "x"; onDropped: items => win.landed = items.map(i => i.title) }
    }

    TestCase {
        id: tc
        name: "selection"
        when: false          // no test runner here: the timer below calls it
        function row(i) { return view.itemAtIndex(i); }
        function test_all() {
            const titles = () => MusicSelection.items.map(i => i.title).join();
            mouseClick(row(1), 300, 20);
            win.check(win.played === 1 && !MusicSelection.active, "plain_click_plays");
            mouseClick(row(1), 300, 20, Qt.LeftButton, Qt.ControlModifier);
            win.check(titles() === "beta" && win.played === 1, "ctrl_click_picks");
            mouseClick(row(3), 300, 20, Qt.LeftButton, Qt.ShiftModifier);
            win.check(titles() === "beta,Zeta,casa", "shift_takes_the_range");
            mouseClick(row(2), 300, 20);
            win.check(titles() === "beta,casa" && win.played === 1, "click_removes_while_picking");

            mousePress(row(3), 200, 20);
            for (let x = 210; x <= 740; x += 30) mouseMove(row(3), x, 20);
            const dragging = MusicSelection.dragging && MusicSelection.dragItems.length === 2;
            const c = row(3).mapFromItem(null, 750, 130);
            mouseMove(row(3), c.x, c.y);
            const over = MusicSelection.zone !== null;
            mouseRelease(row(3), c.x, c.y);
            win.check(dragging && over, "drag_carries_the_pick");
            win.check(String(win.landed) === "beta,casa" && !MusicSelection.active && !MusicSelection.dragging, "drop_lands_and_clears");

            win.landed = null;
            mousePress(row(0), 200, 20);
            for (let x = 210; x <= 400; x += 30) mouseMove(row(0), x, 20);
            mouseRelease(row(0), 400, 20);
            win.check(win.landed === null && win.played === 1 && !MusicSelection.dragging, "drop_outside_does_nothing");

            const plays = t => t.title === "casa" ? 5 : 0;
            const names = (s, f) => ListLogic.apply(win.songs, s, f || "", plays).map(t => t.title).join();
            win.check(names("title") === "Água,beta,casa,delta,Zeta", "sort_title_ignores_accents");
            win.check(names("album") === "delta,casa,Zeta,beta,Água" && names("plays").startsWith("casa,Água"), "sort_album_and_plays");
            win.check(names("order", "agua ana") === "Água" && names("artist", "bia") === "casa,beta", "filter");
        }
    }
    Timer {
        interval: 1200
        running: true
        onTriggered: {
            try { tc.test_all(); } catch (e) { console.warn("FAIL threw " + e + " " + e.stack); }
            console.warn("DONE");
            Qt.exit(0);
        }
    }
}
