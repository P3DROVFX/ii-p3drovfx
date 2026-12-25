import QtQuick
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/** The phone as this computer's camera or microphone. The word is what matters: on air, or muted. */
MarkerPill {
    readonly property bool camera: GlobalStates.phoneCameraRunning
    // PhoneMicService is only asked once a microphone runs: building it probes its dependencies.
    readonly property bool muted: !camera && GlobalStates.phoneMicRunning && PhoneMicService.muted
    symbol: camera ? "videocam" : muted ? "mic_off" : "mic"
    shape: camera ? MaterialShape.Shape.Cookie4Sided : MaterialShape.Shape.Circle
    text: camera ? Translation.tr("Webcam") : muted ? Translation.tr("Muted") : Translation.tr("Mic")
    dimmed: muted
}
