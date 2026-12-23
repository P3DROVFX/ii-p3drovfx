//@ pragma UseQApplication
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
// Scrolling over a card strip: sideways and Shift+wheel move the strip, a vertical wheel moves
// the page, and paged blocks turn one page per notch.
import QtQuick
import QtTest
import Quickshell
import qs.music

ShellRoot {
    id: test
    readonly property var items: Array.from({ length: 24 }, (_, i) => ({ title: "Item " + i, videoId: "v" + i, type: "song" }))

    FloatingWindow {
        id: win
        implicitWidth: 1000
        implicitHeight: 700
        visible: true
        MusicHomeList {
            id: page
            anchors.fill: parent
            status: "ready"
            header: Column {
                width: 1000
                property alias shelf: shelf
                property alias carousel: carousel
                property alias row: row
                property alias hero: hero
                MusicShelf { id: shelf; width: 1000; section: ({ title: "Shelf", items: test.items }) }
                HomeCarousel { id: carousel; width: 1000; section: ({ title: "Carousel", items: test.items }) }
                ImmersiveContinueRow { id: row; width: 1000; items: test.items }
                ImmersiveHero { id: hero; width: 1000; slides: [{ title: "a" }, { title: "b" }, { title: "c" }] }
                Item { width: 1; height: 2000 }
            }
        }
    }
    TestCase {
        id: tc
        when: false
        name: "strip"
    }
    function check(ok, text): void {
        if (ok) { console.info("ok", text); return; }
        console.error("STRIP_SCROLL_FAIL", text);
        Qt.exit(1);
        throw new Error(text);
    }
    function wheel(item, x, y, mods): void {
        const p = item.mapToItem(win.contentItem, item.width / 2, item.height / 2);
        tc.mouseWheel(win.contentItem, p.x, p.y, x, y, Qt.NoButton, mods ?? Qt.NoModifier);
        tc.wait(700);
    }
    Timer {
        running: true
        interval: 1500
        onTriggered: {
            const h = page.headerItem;
            const strip = h.shelf.children.find(c => c.orientation === ListView.Horizontal);
            const top = page.contentY;
            test.check(strip.overflows, "strip overflows");
            test.wheel(strip, -120, 0);
            const a = strip.contentX;
            test.check(a > 50 && page.contentY === top, "sideways moves only the strip " + a);
            test.wheel(strip, 0, -120, Qt.ShiftModifier);
            const b = strip.contentX;
            test.check(b > a && page.contentY === top, "shift+wheel moves only the strip " + b);
            strip.shift(1);
            strip.shift(1);
            tc.wait(1200);
            test.check(strip.contentX >= b + 2 * strip.step, "quick arrow clicks add up " + strip.contentX);
            const c = strip.contentX;
            test.wheel(strip, 0, -120);
            test.check(strip.contentX === c && page.contentY > top, "vertical wheel moves only the page " + page.contentY);
            const y = page.contentY;
            test.wheel(strip, -10, -120);
            test.check(strip.contentX === c && page.contentY > y, "sideways drift of a vertical swipe is ignored");

            page.contentY = page.originY + h.carousel.y;
            tc.wait(100);
            test.wheel(h.carousel, -120, 0);
            test.check(h.carousel.page === 1, "carousel turns");
            test.wheel(h.carousel, 0, 120, Qt.ShiftModifier);
            test.check(h.carousel.page === 0, "carousel turns back with shift");
            page.contentY = page.originY + h.row.y;
            tc.wait(100);
            test.wheel(h.row, -120, 0);
            test.check(h.row.page === 1, "continue row turns");
            page.contentY = page.originY + h.hero.y;
            tc.wait(100);
            const z = page.contentY;
            test.wheel(h.hero, -120, 0);
            test.check(h.hero.currentIndex === 1 && page.contentY === z, "hero turns");
            test.wheel(h.hero, 0, -120);
            test.check(h.hero.currentIndex === 1 && page.contentY > z, "vertical over the hero moves the page");
            console.info("STRIP_SCROLL_OK");
            Qt.quit();
        }
    }
}
