import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/** A call on the phone: how long it has lasted, or who is calling while its ringer is silenced. */
MarkerPill {
    id: call

    readonly property bool ringing: PhoneCallService.callState === "ringing"
    property int seconds: 0
    Timer {
        interval: 1000
        repeat: true
        triggeredOnStart: true
        running: call.visible && PhoneCallService.callState === "talking"
        onTriggered: call.seconds = Math.max(0, Math.floor((Date.now() - PhoneCallService.stateSince) / 1000))
    }

    symbol: call.ringing ? "ring_volume" : PhoneCallService.pcAudio ? "headset_mic" : "call"
    shape: call.ringing ? MaterialShape.Shape.Cookie9Sided : MaterialShape.Shape.Circle
    text: call.ringing ? PhoneCallService.displayName : (call.seconds >= 3600 ? Math.floor(call.seconds / 3600) + ":" : "")
        + String(Math.floor((call.seconds % 3600) / 60)).padStart(2, "0") + ":" + String(call.seconds % 60).padStart(2, "0")
    tabular: true
    markerColor: Appearance.m3colors.m3success
    markerInk: Appearance.m3colors.m3onSuccess
}
