//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

// ii Camera: standalone Material 3 Expressive camera app.
// Runs in its own qs -p process so QtMultimedia's FFmpeg backend and capture
// buffers never cost memory in the main shell:
//   qs -p ~/.config/quickshell/ii/apps/camera.qml [ipc call camera open|quit|capture]

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtMultimedia
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.camera

ApplicationWindow {
    id: root

    readonly property real screenWidth: Screen.width || 1920
    readonly property real screenHeight: Screen.height || 1080

    visible: true
    width: Math.round(Math.min(1500, Math.max(900, 0.92 * root.screenWidth)) + 40)
    height: Math.round(Math.min(700, Math.max(460, 0.62 * root.screenHeight)) + 100)
    minimumWidth: CameraStyle.windowMinWidth
    minimumHeight: CameraStyle.windowMinHeight
    title: Translation.tr("Camera")
    color: CameraStyle.colBackground

    property bool _quittingAfterRecord: false
    readonly property bool overlaySheetMode: (root.width - CameraStyle.windowPadding * 2 - CameraStyle.sheetWidth - CameraStyle.paneGap) < CameraStyle.overlaySheetBreakpoint
    readonly property bool fullWidthSheetMode: root.width < CameraStyle.compactBreakpoint

    onClosing: close => {
        if (store && store.recording && !root._quittingAfterRecord) {
            close.accepted = false;
            root._quittingAfterRecord = true;
            store.videoStopRequested();
            return;
        }
        root.quitApp();
    }

    function quitApp(): void {
        if (store) {
            store.stopPreviewRelay();
            store.stopVirtualWriter();
        }
        Qt.quit();
    }

    function handleEscape(): void {
        if (!store)
            return;
        if (store.countdownActive) {
            store.cancelCountdown();
            return;
        }
        if (store.recording) {
            store.requestVideoToggle();
            return;
        }
        if (store.filterStripOpen) {
            store.filterStripOpen = false;
            return;
        }
        if (store.sheetOpen)
            store.closeSheet();
    }

    IpcHandler {
        target: "camera"

        function open(): void {
            root.show();
            root.raise();
            root.requestActivate();
        }

        function quit(): void {
            root.quitApp();
        }

        function capture(): void {
            if (store)
                store.shutter();
        }

        function setDevice(path: string): void {
            if (store)
                store.selectDevice(path);
        }

        function toggleVirtual(): void {
            if (store)
                store.toggleVirtualWebcam();
        }

        function toggleSheet(): void {
            if (store)
                store.toggleSheet();
        }

        function toggleFilterStrip(): void {
            if (store)
                store.toggleFilterStrip();
        }
    }

    CameraStore {
        id: store
        windowVisible: root.visible
        onRecordingChanged: {
            if (!recording && root._quittingAfterRecord)
                Qt.callLater(root.quitApp);
        }
    }

    // ── Capture pipeline ────────────────────────────────────────────────
    MediaDevices {
        id: mediaDevices
        onVideoInputsChanged: store.syncDevices(videoInputs, defaultVideoInput)
    }

    CaptureSession {
        id: session
        camera: Camera {
            id: camera
            cameraDevice: store.cameraPreviewDevice ?? mediaDevices.defaultVideoInput
            active: store.cameraPreviewActive
            onErrorOccurred: (error, message) => store.reportCameraError(error, message)
        }
        videoOutput: viewfinder.cameraVideoOutput
        imageCapture: ImageCapture {
            id: imageCapture
            onImageSaved: (requestId, path) => store.onPhotoSaved(path)
            onErrorOccurred: (requestId, error, message) => store.reportCaptureError(message)
        }
        recorder: MediaRecorder {
            id: recorder
            outputLocation: store.pendingVideoUrl
            mediaFormat.fileFormat: MediaFormat.FileFormat.MPEG4
            mediaFormat.videoCodec: MediaFormat.VideoCodec.H264
            mediaFormat.audioCodec: mediaDevices.defaultAudioInput
                ? MediaFormat.AudioCodec.AAC
                : MediaFormat.AudioCodec.Unspecified
            onRecorderStateChanged: {
                store.syncRecorderState(recorderState === MediaRecorder.RecordingState
                    ? "recording"
                    : recorderState === MediaRecorder.StoppedState ? "stopped" : "paused");
            }
            onErrorOccurred: (error, message) => store.reportRecordError(message)
        }
        audioInput: AudioInput {
            device: mediaDevices.defaultAudioInput
        }
    }

    MediaPlayer {
        id: player
        source: store.playerActive ? store.playerSourceUrl : ""
        videoOutput: viewfinder.playerVideoOutput
        onErrorOccurred: (error, message) => store.reportPlayerError(message)
        onSourceChanged: {
            if (store.playerActive && String(source).length > 0)
                player.play();
            else
                player.stop();
        }
    }

    Connections {
        target: store
        function onPlayerActiveChanged() {
            if (store.playerActive && store.playerSourceUrl.length > 0)
                player.play();
            else
                player.stop();
        }
        function onPhotoCaptureRequested(path) {
            if (path && path.length > 0)
                imageCapture.captureToFile(path);
        }
        function onPhotoFallbackRequested() {
            root.captureFallback();
        }
        function onVideoRecordRequested() {
            if (store.pendingVideoUrl.length === 0)
                return;
            recorder.outputLocation = store.pendingVideoUrl;
            recorder.record();
        }
        function onVideoStopRequested() {
            if (recorder.recorderState !== MediaRecorder.StoppedState)
                recorder.stop();
        }
    }

    Connections {
        target: viewfinder.cameraVideoOutput.videoSink
        enabled: !store._frameSeen && store.previewMode === "camera"
        function onVideoFrameChanged() {
            store.noteFrame();
        }
    }

    Connections {
        target: viewfinder.playerVideoOutput.videoSink
        enabled: !store._frameSeen && store.previewMode === "player"
        function onVideoFrameChanged() {
            if (viewfinder.playerVideoOutput.videoSink.videoSize.width > 0)
                store.noteFrame();
        }
    }

    function captureFallback(): void {
        const path = store.pendingPhotoPath;
        if (!path || path.length === 0) {
            store.failPhoto("");
            return;
        }
        viewfinder.captureTarget.grabToImage(result => {
            let ok = false;
            try {
                ok = result.saveToFile("file://" + path);
            } catch (e) {
                ok = false;
            }
            store.completePhotoFallback(ok, path);
        });
    }

    // ── Main window layout (§6) ─────────────────────────────────────────
    Item {
        id: rootContainer
        anchors.fill: parent
        anchors.topMargin: CameraStyle.windowPaddingTop
        anchors.leftMargin: CameraStyle.windowPadding
        anchors.rightMargin: CameraStyle.windowPadding
        anchors.bottomMargin: CameraStyle.windowPadding

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            CameraAppBar {
                Layout.fillWidth: true
                store: store
                onCloseRequested: root.close()
            }

            Item {
                id: workspace
                Layout.fillWidth: true
                Layout.fillHeight: true

                RowLayout {
                    anchors.fill: parent
                    spacing: (store.sheetOpen && !root.overlaySheetMode) ? CameraStyle.paneGap : 0

                    Behavior on spacing {
                        enabled: !CameraStyle.reducedMotion
                        animation: CameraStyle.motionDefault.numberAnimation.createObject(this)
                    }

                    CameraViewfinder {
                        id: viewfinder
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        store: store
                    }

                    // Push side-sheet slot (desktop widths)
                    Item {
                        id: pushSheetSlot
                        readonly property bool shown: store.sheetOpen && !root.overlaySheetMode
                        Layout.fillHeight: true
                        Layout.preferredWidth: shown ? CameraStyle.sheetWidth : 0
                        clip: true
                        visible: shown || width > 1

                        Behavior on Layout.preferredWidth {
                            enabled: !CameraStyle.reducedMotion
                            animation: CameraStyle.motionDefault.numberAnimation.createObject(this)
                        }

                        CameraSettingsSheet {
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            anchors.right: parent.right
                            width: CameraStyle.sheetWidth
                            store: store
                            previewSource: viewfinder.activeVideoItem
                        }
                    }
                }

                // Overlay side-sheet (responsive < 820px viewfinder width, §6.12)
                CameraSettingsSheet {
                    id: overlaySheet
                    readonly property bool shown: store.sheetOpen && root.overlaySheetMode
                    visible: shown || opacity > 0.01
                    opacity: shown ? 1 : 0
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.right: parent.right
                    width: root.fullWidthSheetMode ? parent.width : Math.min(CameraStyle.sheetWidth, parent.width)
                    store: store
                    previewSource: viewfinder.activeVideoItem

                    Behavior on opacity {
                        enabled: !CameraStyle.reducedMotion
                        animation: CameraStyle.motionFast.numberAnimation.createObject(this)
                    }
                }
            }
        }
    }

    // ── Keyboard shortcuts (§7) ─────────────────────────────────────────
    Shortcut { sequence: "Space"; onActivated: store.shutter() }
    Shortcut { sequence: "Return"; onActivated: store.shutter() }
    Shortcut { sequence: "Enter"; onActivated: store.shutter() }
    Shortcut { sequence: "Escape"; onActivated: root.handleEscape() }
    Shortcut { sequence: "P"; onActivated: store.setMode("photo") }
    Shortcut { sequence: "V"; onActivated: store.setMode("video") }
    Shortcut { sequence: "T"; onActivated: store.cycleTimer() }
    Shortcut { sequence: "B"; onActivated: store.toggleBurst() }
    Shortcut { sequence: "G"; onActivated: store.toggleGrid() }
    Shortcut { sequence: "M"; onActivated: store.toggleMirror() }
    Shortcut { sequence: "F"; onActivated: store.toggleFilterStrip() }
    Shortcut { sequence: "C"; onActivated: if (!store.recording) store.cycleDevice() }
    Shortcut { sequence: "+"; onActivated: store.zoomIn() }
    Shortcut { sequence: "="; onActivated: store.zoomIn() }
    Shortcut { sequence: "-"; onActivated: store.zoomOut() }
    Shortcut { sequence: "0"; onActivated: store.resetZoom() }
    Shortcut { sequence: "Ctrl+,"; onActivated: store.toggleSheet() }

    Component.onCompleted: {
        store.syncDevices(mediaDevices.videoInputs, mediaDevices.defaultVideoInput);
    }
}
