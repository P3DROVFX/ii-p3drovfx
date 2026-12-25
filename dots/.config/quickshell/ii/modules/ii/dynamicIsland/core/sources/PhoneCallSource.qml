pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.ii.dynamicIsland.core

/**
 * A call on the paired phone.
 *
 * Three shapes of one activity. Ringing is an interrupt with the highest priority on the
 * island: it takes the centre and nothing - a notification included - takes it back until
 * the call is answered, silenced or gone. Silenced, it goes on in its bubble with the answers
 * on its card; without bubbles it stays, for there would be no way left to answer it. Talking
 * is a bubble with the call's length. A missed call is said once, in the centre, and leaves.
 */
ContinuousSource {
    id: source

    activityId: "phoneCall"

    readonly property string callState: PhoneCallService.callState
    /** "ringing", "talking" or "missed", for the face. */
    readonly property string phase: source.missedShowing ? "missed" : source.callState

    property bool missedShowing: false
    property string missedName: ""

    condition: PhoneCallService.active || source.missedShowing
    payload: source.phase

    readonly property bool announcing: source.missedShowing && !PhoneCallService.active
    /** A missed call is a one-line pill, not the ringing card's box; see NotchIsland. */
    readonly property var sizeOverride: source.phase === "missed" ? ({ width: 320, height: -1 })
        : source.answersHere ? ({ width: 480, height: 84 }) : null
    /** The ringing face has room for one more button; see FloatingNotchPhoneCall. */
    readonly property bool answersHere: source.phase === "ringing" && PhoneCallService.canUsePc && !PhoneCallService.pcAudioAuto
    readonly property string tierOverride: source.callState === "ringing" && !(PhoneCallService.silenced && IslandPolicy.auxiliaryBubble) ? "interrupt"
        : (source.announcing ? "transient" : "live")

    onPhaseChanged: if (source.active) source.revision += 1

    property Connections _missed: Connections {
        target: PhoneCallService
        function onMissed(displayName, number) {
            if (!source.allowed)
                return;
            source.missedName = displayName !== "" ? displayName : number;
            source.missedShowing = true;
            source._missedTimer.restart();
        }
    }

    property Timer _missedTimer: Timer {
        interval: 5000
        onTriggered: {
            if (source.hovered)
                source._missedTimer.restart();
            else
                source.missedShowing = false;
        }
    }
}
