//@ pragma UseQApplication
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
// F5 and Ctrl+R: the home and the page on screen load again, asking the backend to skip its cache.
import QtQuick
import QtTest
import Quickshell
import qs.music

ShellRoot {
    id: test
    property var window
    property int step: 0
    property int failures: 0
    function check(name, ok): void {
        if (!ok) failures++;
        console.info((ok ? "PASS " : "FAIL ") + name);
    }
    Component.onCompleted: {
        window = Qt.createComponent("music.qml").createObject(test).window;
        keys.createObject(window.contentItem);
    }
    property var tester: null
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
        interval: 700
        onTriggered: {
            if (!MusicStore.preferencesReady || !["ready", "partial"].includes(MusicStore.homeStatus)) return;
            const feed = MusicStore.homeFeed;
            switch (test.step++) {
            case 0:
                test.check("opens with the saved pages", !feed.fresh);
                test.window.requestActivate();
                feed.more();
                break;
            case 1: {
                const before = feed.revision;
                test.check("the feed grew", feed.blocks.length > 0);
                test.tester.keyClick(Qt.Key_F5);
                test.check("F5 reloads the home past the cache", feed.revision === before + 1 && feed.fresh);
                MusicStore.refreshPage();
                MusicStore.refreshPage();
                test.check("again while loading does nothing", feed.revision === before + 2 && MusicStore.homeStatus === "loading");
                break;
            }
            case 2: {
                const before = feed.revision;
                test.tester.keyClick(Qt.Key_R, Qt.ControlModifier);
                test.check("Ctrl+R too, and repeat stays off", feed.revision === before + 1 && MusicPlayer.repeatMode === "off");
                break;
            }
            case 3:
                MusicStore.reload("");
                test.check("other reloads may use the cache", !feed.fresh);
                break;
            case 4:
                MusicNav.go("history");
                break;
            case 5: {
                const before = feed.revision;
                test.tester.keyClick(Qt.Key_F5);
                test.check("another page: its list, not the home", MusicStore.refreshAnswers > 0 && feed.revision === before);
                MusicNav.go("preferences");
                break;
            }
            case 6:
                test.tester.keyClick(Qt.Key_F5);
                test.check("a page with nothing to load stays quiet", MusicStore.refreshAnswers === 0);
                console.info(test.failures ? "RESULT FAIL" : "RESULT PASS");
                Qt.exit(test.failures ? 1 : 0);
            }
        }
    }
}
