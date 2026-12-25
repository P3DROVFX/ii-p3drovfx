pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Quickshell
import qs.services
import qs.modules.common
import qs.gallery

ApplicationWindow {
    id: win
    visible: true
    width: Number(Quickshell.env("GAL_SHOT_W") ?? 1100)
    height: Number(Quickshell.env("GAL_SHOT_H") ?? 720)
    title: "Gallery Shot"
    color: Appearance.m3colors.m3background

    readonly property string outPath: String(Quickshell.env("GAL_SHOT_OUT") ?? "")
    readonly property string mediaFile: String(Quickshell.env("GAL_SHOT_FILE") ?? "")
    property int ticks: 0
    property bool grabbing: false

    GalleryStore {
        id: store
        autoplay: false
        startMuted: false
        videoVolume: 0.75
    }

    PhoneGalleryBridge {
        id: phoneBridge
    }

    Item {
        id: grabRoot
        anchors.fill: parent

        Loader {
            id: viewerLoader
            anchors.fill: parent
            active: true
            sourceComponent: GalleryViewer {
                id: gv
                store: store
                phoneBridge: phoneBridge
                open: store.viewerOpen
                isFullscreen: false
            }
        }
    }

    Component.onCompleted: {
        store.viewerSource = "local";
        store.viewerList = [
            { type: "video", path: win.mediaFile, file: "vid1.mp4", title: "Sample video", folder: "media", w: 640, h: 360, size: 123456, mtime: 1700000004000 }
        ];
        store.viewerIndex = 0;
        store.viewerOpen = true;
    }

    Timer {
        interval: 150
        repeat: true
        running: true
        onTriggered: {
            win.ticks++;
            const gv = viewerLoader.item;
            const eng = gv?.videoEngine ?? null;
            const ready = eng && (eng.status === "ready" || eng.status === "ended" || win.ticks >= 22);
            if ((ready && win.ticks >= 8 && gv.openProgress >= 0.99) || win.ticks >= 28) {
                if (!win.grabbing) {
                    win.grabbing = true;
                    stop();
                    grabRoot.grabToImage(res => {
                        const ok = res.saveToFile(win.outPath);
                        console.log("SHOT " + (ok ? "OK " : "FAIL ") + win.outPath + " backend=" + (eng?.backendName ?? "none"));
                        Qt.exit(ok ? 0 : 1);
                    });
                }
            }
        }
    }
}
