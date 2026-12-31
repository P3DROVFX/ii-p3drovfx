//@ pragma UseQApplication
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
// Pictures of the app beside the prototype's. Run it through shots.py: TOOLS_SHOTS is a JSON list of
// out, page, sheet, width, height, edit, cards, category, scroll and wait.
import QtQuick
import QtQuick.Controls
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
import qs.monitor
import qs.iitools

ShellRoot {
    id: test
    readonly property var shots: JSON.parse(Quickshell.env("TOOLS_SHOTS"))
    property int at: 0
    property var window

    Component.onCompleted: {
        const c = Qt.createComponent("iitools.qml");
        if (c.status !== Component.Ready) {
            console.error("SHOT-ERROR " + c.errorString());
            Qt.quit();
            return;
        }
        test.window = c.createObject(test);
        test.next();
    }
    function next(): void {
        const s = test.shots[test.at];
        if (!s) {
            Qt.quit();
            return;
        }
        test.window.width = s.width;
        test.window.height = s.height;
        ToolsStore.go(s.page);
        if (s.category)
            ToolsStore.category = s.category;
        if (s.cards.length)
            ToolsStore.settings.cards = s.cards;
        ToolsStore.editing = s.edit;
        if (s.sheet === "contact")
            ToolsStore.openContact("c0");
        else if (s.sheet === "photo")
            ToolsStore.openPhoto("3");
        else
            ToolsStore.sheet = s.sheet;
        take.interval = s.wait;
        take.start();
    }
    /// Scrolls the tallest thing that scrolls.
    function scroll(item: Item, by: real): void {
        let best = null;
        const walk = i => {
            if (i.contentY !== undefined && i.contentHeight > i.height && (!best || i.width * i.height > best.width * best.height))
                best = i;
            for (const c of i.children)
                walk(c);
        };
        walk(item);
        if (best)
            best.contentY = Math.min(by, best.contentHeight - best.height);
    }
    Timer {
        id: take
        property bool scrolled: false
        onTriggered: {
            const s = test.shots[test.at];
            if (s.scroll && !take.scrolled) {
                take.scrolled = true;
                test.scroll(test.window.contentItem, s.scroll);
                take.interval = 700;
                take.start();
                return;
            }
            take.scrolled = false;
            test.window.contentItem.children[0].grabToImage(r => {
                r.saveToFile(s.out);
                test.at++;
                test.next();
            });
        }
    }
}
