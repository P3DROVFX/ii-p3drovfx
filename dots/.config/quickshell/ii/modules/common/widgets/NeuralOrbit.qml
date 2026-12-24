import QtQuick
import qs.modules.common

// The clock behind a light that travels along an outline: it loops while
// `active`, or makes one eased turn on sweep(). Nothing runs at rest.
QtObject {
    id: orbit

    property bool active: false
    property bool animated: true
    // Off for a host that picks the starting point and calls start() itself.
    property bool autoStart: true
    readonly property bool sweeping: sweepAnimation.running
    readonly property real phase: sweeping ? sweepTurn : turn
    readonly property real strength: sweeping ? Math.sin(Math.PI * sweepTurn) : power
    signal sweepFinished()

    property real turn: 0
    property real sweepTurn: 0
    property real power: animated && active ? 1 : 0
    Behavior on power {
        enabled: orbit.animated
        NumberAnimation {
            duration: orbit.active ? Appearance.animation.elementMoveFast.duration : Appearance.animation.elementMoveEnter.duration
            easing.type: Easing.InOutQuad
        }
    }

    function start(from: real): void {
        turnAnimation.stop()
        turnAnimation.from = from
        turnAnimation.start()
    }
    // Without motion this finishes at once, so a caller can always wait for it.
    function sweep(): void {
        if (animated)
            sweepAnimation.restart()
        else
            sweepFinished()
    }

    onActiveChanged: if (active && animated && autoStart) start(power > 0 ? turn % 1 : 0)
    onPowerChanged: if (power <= 0 && !active) turnAnimation.stop()
    Component.onCompleted: if (active && animated && !turnAnimation.running) start(0)

    readonly property NumberAnimation turnAnimation: NumberAnimation {
        target: orbit
        property: "turn"
        to: from + 1
        duration: Math.max(1, 6 * Appearance.animation.elementMoveEnter.duration)
        loops: Animation.Infinite
    }
    readonly property NumberAnimation sweepAnimation: NumberAnimation {
        target: orbit
        property: "sweepTurn"
        from: 0
        to: 1
        duration: Appearance.animation.elementMoveEnter.duration
        easing.type: Easing.InOutSine
        onFinished: orbit.sweepFinished()
    }
}
