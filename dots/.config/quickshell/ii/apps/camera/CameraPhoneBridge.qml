pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

/**
 * Slim IPC bridge to the shell's PhoneCameraService & PhoneGalleryService
 * (`qs -c ii ipc call phoneCamera status` + `phoneGallery status` for deviceName).
 * Never imports shell services/ directly (apps/README.md).
 * Polls every 3s only while the window is visible.
 */
QtObject {
    id: bridge

    property bool active: true
    property bool connected: false
    property string phoneName: ""
    property bool cameraAvailable: false
    property bool cameraRunning: false
    property bool cameraConnecting: false
    property string videoDevice: ""
    property string backend: ""
    property string lastError: ""
    property string lens: ""
    property var lenses: []
    property string quality: ""

    signal phoneDisconnected(string previousName)

    function setLens(nextLens): void {
        const l = String(nextLens ?? "").trim();
        if (!l)
            return;
        bridge.lens = l;
        Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "phoneCamera", "setLens", l]);
        refreshSoonTimer.restart();
    }

    function setQuality(nextQuality): void {
        const q = String(nextQuality ?? "").trim();
        if (q !== "720p" && q !== "1080p")
            return;
        bridge.quality = q;
        Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "phoneCamera", "setQuality", q]);
        refreshSoonTimer.restart();
    }

    function checkNow(): void {
        if (!camStatusProc.running)
            camStatusProc.running = true;
        if (!galleryStatusProc.running)
            galleryStatusProc.running = true;
    }

    function _applyCamStatus(raw): void {
        try {
            const d = JSON.parse(raw || "{}");
            bridge.backend = String(d.backend ?? "");
            bridge.cameraAvailable = d.available === true;
            bridge.cameraRunning = d.running === true;
            bridge.cameraConnecting = d.connecting === true;
            bridge.videoDevice = String(d.videoDevice ?? "");
            bridge.lastError = String(d.lastError ?? "");
            bridge.lens = String(d.lens ?? "");
            bridge.lenses = Array.isArray(d.lenses) ? d.lenses.map(l => String(l)) : [];
            bridge.quality = String(d.quality ?? "");
        } catch (e) {
            bridge.cameraRunning = false;
            bridge.videoDevice = "";
        }
    }

    function _applyGalleryStatus(raw): void {
        try {
            const d = JSON.parse(raw || "{}");
            const wasConnected = bridge.connected;
            const prevName = bridge.phoneName;
            const nowConnected = d.connected === true;
            const name = String(d.deviceName ?? "").trim();
            if (name.length > 0)
                bridge.phoneName = name;
            bridge.connected = nowConnected;
            if (wasConnected && !nowConnected)
                bridge.phoneDisconnected(prevName);
        } catch (e) {
            if (bridge.connected) {
                const prevName = bridge.phoneName;
                bridge.connected = false;
                bridge.phoneDisconnected(prevName);
            }
        }
    }

    property Timer refreshSoonTimer: Timer {
        interval: 600
        repeat: false
        onTriggered: bridge.checkNow()
    }

    property Timer pollTimer: Timer {
        interval: 3000
        repeat: true
        running: bridge.active
        onTriggered: bridge.checkNow()
    }

    property Process camStatusProc: Process {
        command: ["qs", "-c", "ii", "ipc", "call", "phoneCamera", "status"]
        stdout: StdioCollector {
            onStreamFinished: bridge._applyCamStatus(this.text.trim())
        }
    }

    property Process galleryStatusProc: Process {
        command: ["qs", "-c", "ii", "ipc", "call", "phoneGallery", "status"]
        stdout: StdioCollector {
            onStreamFinished: bridge._applyGalleryStatus(this.text.trim())
        }
    }

    Component.onCompleted: bridge.checkNow()
}
