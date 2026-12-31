import QtQuick
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.monitor
import qs.monitor.components

/// The webcam's one big thing: starting it, and what it is sending once it runs.
NeuralCard {
    id: root
    readonly property var camera: PhoneLink.camera
    readonly property bool live: root.camera.state === "live"
    readonly property bool asking: root.camera.state === "asking"
    readonly property bool going: root.camera.state === "busy" || root.asking
    readonly property bool failed: root.camera.error !== "" && root.camera.state === "idle"
    readonly property bool droidcam: root.camera.backend !== "ii"
    /// A PipeWire output has no device a player can open.
    readonly property bool watchable: root.live && String(root.camera.device).startsWith("/dev/video")
    readonly property bool watching: root.watchable && ToolsStore.settings.watchCamera
    readonly property string detail: root.droidcam
        ? [`DroidCam ${PhoneLink.option("phone.webcam.connection", "wifi") === "usb" ? "USB" : "Wi-Fi"}`, `${String(PhoneLink.option("phone.webcam.resolution", "")).split("x")[1] ?? ""}p`].join(" · ")
        : ["ii tools", root.camera.quality, ({ front: Translation.tr("front lens"), main: Translation.tr("main lens"), wide: Translation.tr("wide lens"), tele: Translation.tr("telephoto lens") })[root.camera.lens] ?? "", "Phone Camera"].filter(Boolean).join(" · ")

    radius: MonitorStyle.radiusCard
    busy: root.going
    outcome: root.failed ? NeuralCard.Outcome.Failed : NeuralCard.Outcome.Settled

    Loader {
        id: picture
        anchors { fill: parent; margins: 16; topMargin: 60; bottomMargin: 76 }
        active: root.watching
        source: root.watching ? "CameraPicture.qml" : ""
    }
    BigMessage {
        visible: !root.watching
        anchors.centerIn: parent
        width: Math.min(460, root.width - 40)
        titleSize: root.width < 460 ? 26 : 34
        shapeSize: root.height < 420 ? 96 : 136
        icon: !root.camera.available ? "download" : root.asking ? "touch_app" : root.failed ? "videocam_off" : "videocam"
        shape: root.live ? MaterialShape.Shape.Cookie12Sided : root.going ? MaterialShape.Shape.Sunny : root.failed ? MaterialShape.Shape.Cookie6Sided : MaterialShape.Shape.Flower
        tone: "primary"
        title: !root.camera.available ? Translation.tr("Packages are missing") : root.live ? Translation.tr("Other apps see it now") : root.asking ? Translation.tr("Confirm on the phone") : root.going ? Translation.tr("Connecting") : root.failed ? Translation.tr("The camera did not open") : Translation.tr("Phone as webcam")
        body: !root.camera.available ? Translation.tr("Install FFmpeg and v4l2loopback to use the phone's camera.")
            : root.live ? Translation.tr("Choose \"Phone Camera\" in the call or recording app.")
            : root.asking ? Translation.tr("ii tools asked for your permission to open the camera.")
            : root.going ? (root.droidcam ? Translation.tr("Looking for DroidCam on the phone.") : Translation.tr("Opening the phone's camera."))
            : root.failed ? root.camera.error : Translation.tr("Your camera shows as \"Phone Camera\" in any video app.")
        NeuralButton {
            visible: !root.live
            tone: NeuralButton.Tone.Primary
            textWidth: 125
            mainText: !root.camera.available ? Translation.tr("How to install") : root.going ? Translation.tr("Cancel") : root.failed ? Translation.tr("Try again") : Translation.tr("Start camera")
            onClicked: ToolsStore.toggleCamera()
        }
        NeuralButton {
            visible: root.watchable
            lightIndex: 2
            materialIcon: "visibility"
            mainText: Translation.tr("See it here")
            onClicked: ToolsStore.settings.watchCamera = true
        }
    }
    Flow {
        visible: root.live
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
        spacing: 8
        Rectangle {
            width: time.implicitWidth + 40
            height: 28
            radius: 14
            color: MonitorStyle.tc
            MaterialSymbol { x: 10; anchors.verticalCenter: parent.verticalCenter; text: "videocam"; iconSize: 16; fill: 1; color: MonitorStyle.ontc }
            Elapsed { id: time; x: 30; anchors.verticalCenter: parent.verticalCenter; since: root.live ? root.camera.since : 0; write: clock => Translation.tr("On for %1").arg(clock); size: 13; axes: MonitorStyle.axesStrong; color: MonitorStyle.ontc }
        }
        Rectangle {
            width: Math.min(root.width - 32, what.implicitWidth + 22)
            height: 28
            radius: 14
            color: MonitorStyle.hi
            MText { id: what; x: 11; width: parent.width - 22; anchors.verticalCenter: parent.verticalCenter; text: root.detail; size: 13; tabular: false; axes: MonitorStyle.axesStrong }
        }
    }
    Row {
        visible: root.live
        anchors { right: parent.right; bottom: parent.bottom; margins: 16 }
        spacing: 8
        TextButton { visible: root.watching; compact: true; icon: "visibility_off"; text: Translation.tr("Hide the picture"); onClicked: ToolsStore.settings.watchCamera = false }
        TextButton { visible: root.watchable; icon: "preview"; text: Translation.tr("Test"); onClicked: PhoneLink.ask("camera.test") }
        TextButton { tone: "danger"; icon: "stop"; text: Translation.tr("Stop camera"); onClicked: PhoneLink.ask("camera.stop") }
    }
}
