pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.gallery

ApplicationWindow {
    id: win
    visible: true
    width: 1100
    height: 720
    title: "Gallery PSS"
    color: Appearance.m3colors.m3background

    readonly property string mediaFile: String(Quickshell.env("GAL_PSS_FILE") ?? "")
    property int ticks: 0

    GalleryStore {
        id: store
    }

    PhoneGalleryBridge {
        id: phoneBridge
    }

    Loader {
        id: viewerLoader
        anchors.fill: parent
        active: true
        sourceComponent: GalleryViewer {
            store: store
            phoneBridge: phoneBridge
            open: store.viewerOpen
            isFullscreen: false
        }
    }

    Process {
        id: pssProc
        command: ["sh", "-c", "awk '/^Pss:/{print $2}' /proc/$PPID/smaps_rollup"]
        stdout: SplitParser {
            onRead: data => {
                console.log("PSS_KB " + data.trim());
                Qt.exit(0);
            }
        }
    }

    Component.onCompleted: {
        store.viewerSource = "local";
        store.viewerList = [
            { type: "photo", path: win.mediaFile, file: "photo1.png", title: "photo1", folder: "media", w: 640, h: 360, size: 10000, mtime: 1700000001000 }
        ];
        store.viewerIndex = 0;
        store.viewerOpen = true;
    }

    Timer {
        interval: 200
        repeat: true
        running: true
        onTriggered: {
            win.ticks++;
            if (win.ticks >= 10) {
                stop();
                gc();
                pssProc.running = true;
            }
        }
    }
}
