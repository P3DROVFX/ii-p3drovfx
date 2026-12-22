//@ pragma UseQApplication
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
// Toasts leave by themselves: plain, with an action, in a row, and with the pointer
// resting on them. Run by test_toasts.py.
import QtQuick
import QtTest
import Quickshell
import qs.music

ShellRoot {
    id: test
    property var window
    property var tester: null
    property var toasts: null
    property int failures: 0
    function check(name, ok): void {
        if (!ok) failures++;
        console.info((ok ? "PASS " : "FAIL ") + name);
    }
    function find(item): var {
        if (String(item).startsWith("MusicToasts")) return item;
        for (const c of item.children || []) {
            const r = find(c);
            if (r) return r;
        }
        return null;
    }
    // Calls back with the milliseconds until nothing is on screen, or -1 past the limit.
    property var after: null
    property real started: 0
    property real limit: 0
    function gone(ms, cb): void {
        started = Date.now();
        limit = ms;
        after = cb;
    }
    function info(text): void { MusicStore.toast(text, "info", "info", "", null); }
    Component.onCompleted: {
        window = Qt.createComponent("music.qml").createObject(test).window;
        mouse.createObject(window.contentItem);
        begin.start();
    }
    Component {
        id: mouse
        TestCase {
            when: false
            Component.onCompleted: test.tester = this
        }
    }
    Timer {
        repeat: true
        running: !!test.after
        interval: 50
        onTriggered: {
            const took = Date.now() - test.started;
            if (test.toasts.visible && took < test.limit) return;
            const cb = test.after;
            test.after = null;
            cb(test.toasts.visible ? -1 : took);
        }
    }
    // Once it is on screen: hover starts with a movement.
    Timer {
        id: rest
        interval: 400
        onTriggered: {
            test.tester.mouseMove(test.toasts, 60, 20);
            test.tester.mouseMove(test.toasts, 62, 22);
            console.info("hovered " + test.toasts.hovered);
        }
    }
    Timer {
        id: begin
        interval: 1500
        onTriggered: {
            const t = test.toasts = test.find(test.window.contentItem);
            const w = test.window.contentItem;
            test.info("plain");
            test.gone(6000, a => {
                console.info("plain " + a);
                test.check("a plain one leaves", a > 0);
                MusicSources.select("local");
                test.gone(11000, b => {
                    console.info("source " + b);
                    test.check("the source one leaves", b > 0);
                    for (const id of ["online", "local", "online", "local"]) MusicSources.select(id);
                    test.gone(13000, c => {
                        console.info("four switches " + c);
                        test.check("switching back and forth leaves one, not a queue", c > 0);
                        t.current = null;
                        t.queue = [];
                        MusicSources.select("online");
                        rest.start();
                        test.gone(20000, d => {
                            console.info("pointer resting " + d);
                            test.check("a resting pointer holds it, not forever", d > 8500);
                            console.info(test.failures ? "RESULT FAIL" : "RESULT PASS");
                            Qt.exit(test.failures ? 1 : 0);
                        });
                    });
                });
            });
        }
    }
}
