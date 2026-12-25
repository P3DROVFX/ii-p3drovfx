pragma ComponentBehavior: Bound

import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.bar.widgets.indicators
import qs.modules.ii.dynamicIsland.activities.parts

/**
 * The phone as this computer's webcam, microphone, or both: for how long, through which
 * lens, and the way out. The picture itself is a click on the phone away, in a window of its
 * own: drawn in here it would keep the camera's reader in the shell for good.
 */
Item {
    id: root

    readonly property bool camera: GlobalStates.phoneCameraRunning
    readonly property bool microphone: GlobalStates.phoneMicRunning
    /** Held through the fold, when both have already stopped. */
    property bool showsCamera: true
    onCameraChanged: root.settle()
    onMicrophoneChanged: root.settle()
    Component.onCompleted: root.settle()
    function settle() {
        if (root.camera || root.microphone)
            root.showsCamera = root.camera;
    }
    readonly property bool muted: root.microphone && PhoneMicService.muted
    readonly property bool ownRelay: PhoneCameraService.backend === "ii"
    readonly property var phoneStatus: root.ownRelay ? (IiCameraService.phoneStatus ?? ({})) : ({})
    readonly property var lenses: root.showsCamera && root.ownRelay
        ? Array.from(root.phoneStatus.lenses?.length > 0 ? root.phoneStatus.lenses : ["front", "main"]).map(String) : []
    readonly property int seconds: Math.floor((root.showsCamera ? PhoneCameraService.elapsedMs : PhoneMicService.elapsedMs) / 1000)
    readonly property var heroItems: [portrait]

    function lensLabel(lens) {
        return lens === "front" ? Translation.tr("Front") : lens === "main" ? Translation.tr("Main")
            : lens === "wide" ? Translation.tr("Wide") : lens === "tele" ? Translation.tr("Tele") : lens;
    }
    function lensIcon(lens) {
        return lens === "front" ? "camera_front" : lens === "wide" ? "panorama_wide_angle" : lens === "tele" ? "zoom_in" : "camera_rear";
    }

    readonly property real margin: 22
    readonly property real inner: root.preferredExpandedWidth - 2 * root.margin
    readonly property real preferredExpandedWidth: 400
    readonly property real preferredExpandedRadius: Math.round(1.4 * Appearance.rounding.large)
    readonly property real preferredExpandedHeight: root.margin + portrait.size + root.margin
        + (root.lenses.length > 1 ? 16 + lensPicker.implicitHeight : 0) + 16 + 52
    implicitHeight: root.preferredExpandedHeight

    DevicePortrait {
        id: portrait
        x: root.margin
        y: root.margin
        size: 88
        source: BluetoothDeviceImages.sourceForPhone(KdeConnectService.activeDeviceDisplayName)
        symbol: root.showsCamera ? "videocam" : "mic"
        connected: !root.muted || root.showsCamera
        shape: root.showsCamera ? MaterialShape.Shape.Cookie4Sided : MaterialShape.Shape.Cookie9Sided
        Accessible.role: Accessible.Button
        Accessible.name: Translation.tr("See the picture")
        TapHandler {
            enabled: root.camera
            cursorShape: Qt.PointingHandCursor
            onTapped: {
                portrait.nudge();
                PhoneCameraService.openExternalPreview();
            }
        }
        StyledToolTip {
            text: Translation.tr("See the picture")
            extraVisibleCondition: root.camera
        }
    }
    Column {
        anchors.verticalCenter: portrait.verticalCenter
        x: portrait.x + portrait.size + 18
        width: root.margin + root.inner - x
        spacing: -2
        CardTitle {
            width: parent.width
            text: KdeConnectService.activeDeviceDisplayName || Translation.tr("Phone")
        }
        RecordTimerText {
            value: String(Math.floor(root.seconds / 60)).padStart(2, "0") + ":" + String(root.seconds % 60).padStart(2, "0")
            pixelSize: 40
            axes: ({ "wght": 760, "wdth": 108, "ROND": 100 })
            roll: 0.24
            colText: Appearance.colors.colOnLayer0
            animate: !Appearance.reducedMotion
        }
    }

    SlideSelector {
        id: lensPicker
        visible: root.lenses.length > 1
        x: root.margin
        y: root.margin + portrait.size + 16
        width: root.inner
        // The way out below is the card's strongest thing.
        tone: NeuralButton.Tone.Tonal
        modes: root.lenses.map(lens => ({ key: lens, icon: root.lensIcon(lens), label: root.lensLabel(lens) }))
        current: String(root.phoneStatus.lens ?? "front")
        onShownChanged: portrait.nudge()
        onPicked: key => IiCameraService.set({ lens: key })
    }

    Row {
        id: tools
        x: root.margin
        y: root.preferredExpandedHeight - root.margin - 52
        spacing: 8
        IconAction {
            visible: root.showsCamera
            materialIcon: "flip"
            hint: Translation.tr("Mirror")
            on: PhoneCameraService.mirrored
            onClicked: PhoneCameraService.toggleMirror()
        }
        IconAction {
            visible: root.showsCamera
            materialIcon: "rotate_90_degrees_cw"
            hint: Translation.tr("Rotate")
            on: Config.options.phone.webcam.rotateDegrees !== 0
            onClicked: PhoneCameraService.setRotation((Config.options.phone.webcam.rotateDegrees + 90) % 360)
        }
        IconAction {
            visible: root.microphone
            materialIcon: root.muted ? "mic_off" : "mic"
            hint: root.muted ? Translation.tr("Unmute microphone") : Translation.tr("Mute microphone")
            on: root.muted
            onClicked: PhoneMicService.toggleMute()
        }
    }
    NeuralButton {
        x: tools.x + (tools.width > 0 ? tools.width + 8 : 0)
        y: tools.y
        width: root.margin + root.inner - x
        height: 52
        minimumWidth: 0
        tone: NeuralButton.Tone.Danger
        materialIcon: root.showsCamera ? "videocam_off" : "mic_off"
        iconSize: 22
        mainText: Translation.tr("Stop")
        textSize: Appearance.font.pixelSize.large
        onClicked: {
            if (root.camera)
                PhoneCameraService.stopCamera();
            if (root.microphone)
                PhoneMicService.stopMic();
        }
    }
}
