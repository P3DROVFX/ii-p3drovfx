//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Wayland
import qs.music

// The mini player's surface loads, goes to a corner, and the window can come back.
// Run by test_mini.py.
ApplicationWindow {
    id: win
    visible: true
    width: 900
    height: 600
    function check(ok, name): void { console.warn((ok ? "PASS " : "FAIL ") + name); }
    LazyLoader {
        id: mini
        active: MusicStore.miniOpen
        source: Qt.resolvedUrl("music/chrome/MusicMiniPlayer.qml")
    }
    IdleInhibitor { id: inhibitor; window: win; enabled: true }
    MusicAmbient { id: ambient; anchors.fill: parent; visible: false }
    Timer {
        interval: 800
        running: true
        onTriggered: { MusicStore.miniOpen = true; win.hide(); next.start(); }
    }
    Timer {
        id: next
        interval: 1200
        onTriggered: {
            win.check(!!mini.item && mini.item.backingWindowVisible && mini.item.width === MusicStyle.miniWidth, "mini_on_screen");
            win.check(!mini.item.atTop && !mini.item.atLeft, "starts_bottom_right");
            MusicStore.miniCorner = "topLeft";
            win.check(mini.item.anchors.top && mini.item.anchors.left && !mini.item.anchors.right, "moves_to_corner");
            win.check(ambient.coverSide > 0 && !ambient.withLyrics, "ambient_loads");
            MusicStore.miniOpen = false;
            win.show();
            win.check(!mini.active && win.visible, "window_comes_back");
            console.warn("DONE");
            Qt.exit(0);
        }
    }
}
