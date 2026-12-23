import QtQuick
import qs.modules.common

/**
 * The clock of a dock tile that becomes its popup: two damped springs, one per
 * axis. `lead` carries the axis away from the dock and `trail` the one along
 * it, a beat behind, so the card rises and then spreads.
 *
 * Springs rather than eased animations because a folder is reversed mid-flight
 * all the time: position and speed both carry over a change of direction.
 * Opening lands with a hint of overshoot; closing is critically damped, since
 * overshooting there would shrink the tile below its own size.
 */
Item {
    id: root
    visible: false
    width: 0
    height: 0

    property real lead: 0
    property real trail: 0
    property real leadVelocity: 0
    property real trailVelocity: 0
    property real destination: 0
    readonly property bool running: clock.running

    /** Every step, after the values moved. */
    signal ticked()
    /** At rest exactly on `value` (0 or 1). */
    signal settled(real value)

    readonly property real _pace: 1 / Math.max(0.1, Appearance.animMultiplier ?? 1)

    function animateTo(value: real): void {
        root.destination = value;
        if (Appearance.reducedMotion) {
            root.reset(value);
            root.ticked();
            root.settled(value);
            return;
        }
        clock.running = true;
    }

    function reset(value: real): void {
        clock.running = false;
        root.destination = value;
        root.leadVelocity = 0;
        root.trailVelocity = 0;
        root.lead = value;
        root.trail = value;
    }

    function _advance(seconds: real): void {
        const opening = root.destination > 0.5;
        // Natural frequency (rad/s) and damping ratio.
        const leadW = (opening ? 24.5 : 27) * root._pace;
        const trailW = (opening ? 20.5 : 30) * root._pace;
        const leadZ = opening ? 0.84 : 1;
        const trailZ = opening ? 0.86 : 1;
        const steps = Math.max(1, Math.ceil(seconds * 480));
        const dt = seconds / steps;
        let x = root.lead, v = root.leadVelocity, y = root.trail, w = root.trailVelocity;
        for (let i = 0; i < steps; i++) {
            v += (leadW * leadW * (root.destination - x) - 2 * leadZ * leadW * v) * dt;
            x += v * dt;
            w += (trailW * trailW * (root.destination - y) - 2 * trailZ * trailW * w) * dt;
            y += w * dt;
        }
        const near = 0.0015;
        if (Math.abs(x - root.destination) < near && Math.abs(y - root.destination) < near
                && Math.abs(v) < 0.06 && Math.abs(w) < 0.06) {
            const value = root.destination;
            root.reset(value);
            root.ticked();
            root.settled(value);
            return;
        }
        root.leadVelocity = v;
        root.trailVelocity = w;
        root.lead = x;
        root.trail = y;
        root.ticked();
    }

    FrameAnimation {
        id: clock
        // A late frame slows the motion down instead of making it jump.
        onTriggered: root._advance(Math.min(Math.max(frameTime, 0.001), 0.025))
    }
}
