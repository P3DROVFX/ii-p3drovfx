import QtQuick
import QtMultimedia
import Quickshell.Widgets
import qs.iitools
import qs.monitor

/// The virtual webcam as any other app would see it. Loaded only while watched: this brings FFmpeg in.
Item {
    id: root
    readonly property var device: devices.videoInputs.find(d => String(d.id) === String(PhoneLink.camera.device)) ?? null
    MediaDevices { id: devices }
    CaptureSession {
        camera: Camera {
            id: camera
            cameraDevice: root.device ?? devices.defaultVideoInput
            active: root.device !== null && calm.ready
        }
        videoOutput: screen
    }
    Timer { // the device answers a moment after the stream starts
        id: calm
        property bool ready: false
        interval: 700
        running: true
        onTriggered: ready = true
    }
    ClippingRectangle {
        readonly property real ratio: screen.sourceRect.height > 0 ? screen.sourceRect.width / screen.sourceRect.height : 16 / 9
        anchors.centerIn: parent
        width: Math.min(parent.width, parent.height * ratio)
        height: width / ratio
        radius: 23
        color: MonitorStyle.hst
        VideoOutput {
            id: screen
            anchors.fill: parent
            fillMode: VideoOutput.PreserveAspectFit
        }
    }
}
