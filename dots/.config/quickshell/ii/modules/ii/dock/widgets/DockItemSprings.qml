import QtQuick
import qs.modules.common

/**
 * What makes a dock item feel like an object: it comes up with the
 * dock, squashes against the dock's edge when pressed, leans into the way it is
 * dragged and settles like something with weight. Every channel is a damped
 * spring on one clock, which runs only while something is moving.
 *
 * The host puts `squash`, `turn` and `shift` in its `transform` list.
 */
Item {
    id: root
    visible: false
    width: 0
    height: 0

    required property Item host
    property string dockPos: "bottom"
    readonly property bool isVertical: root.dockPos === "left" || root.dockPos === "right"
    /** The icon's size: it squashes against its own dock-side edge. */
    property real iconSize: 48

    // ── Where it wants to be ─────────────────────────────────────────────────
    /** Pixels away from the dock's edge. */
    property real liftTarget: 0
    /** 1 while held down. */
    property real pressTarget: 0
    property bool dragged: false
    /** Where the drag has taken it, along the dock. */
    property real dragPosition: 0

    onLiftTargetChanged: root._wake()
    onPressTargetChanged: root._wake()
    onDragPositionChanged: if (root.dragged) root._wake()
    onDraggedChanged: {
        root._lastDrag = root.dragPosition;
        if (!root.dragged)
            root.land();
    }

    // ── Where it is ──────────────────────────────────────────────────────────
    property real lift: 0
    /** Pixels along the dock: the shake of a refusal. */
    property real nudge: 0
    property real press: 0
    property real lean: 0
    readonly property bool running: clock.running

    property real _liftV: 0
    property real _nudgeV: 0
    property real _pressV: 0
    property real _leanV: 0
    property real _lastDrag: 0
    property real _dragV: 0
    property real _hold: 0
    property bool _shaking: false
    property bool _arriving: false

    /** Rises the last few pixels into place, after `delay` ms, with no bounce:
     *  it goes along with the dock's own reveal instead of standing out. */
    function arrive(delay: real): void {
        if (Appearance.reducedMotion)
            return;
        root.lift = -root.iconSize * 0.16;
        root._liftV = 0;
        root._arriving = true;
        root._hold = delay / 1000;
        root._wake();
    }
    /** Touches down: a short squash that springs back. */
    function land(): void {
        if (Appearance.reducedMotion)
            return;
        root._pressV += 14;
        root._wake();
    }
    /** "Nothing to do here": a small shake along the dock. */
    function refuse(): void {
        if (Appearance.reducedMotion)
            return;
        root._shaking = true;
        root._nudgeV = 190;
        root._wake();
    }

    readonly property real _side: root.dockPos === "top" || root.dockPos === "left" ? 1 : -1
    readonly property real _grow: 1 + Math.max(0, root.lift) * 0.012
    readonly property Scale squash: Scale {
        origin.x: root.host.width / 2 - (root.isVertical ? root._side * root.iconSize / 2 : 0)
        origin.y: root.host.height / 2 - (root.isVertical ? 0 : root._side * root.iconSize / 2)
        xScale: root._grow + (root.isVertical ? -0.16 : 0.07) * root.press
        yScale: root._grow + (root.isVertical ? 0.07 : -0.16) * root.press
    }
    readonly property Rotation turn: Rotation {
        origin.x: root.host.width / 2
        origin.y: root.host.height / 2
        angle: root.lean
    }
    readonly property Translate shift: Translate {
        x: root.isVertical ? root._side * root.lift : root.nudge
        y: root.isVertical ? root.nudge : root._side * root.lift
    }

    function _wake(): void {
        if (Appearance.reducedMotion) {
            clock.running = false;
            root.lift = root.liftTarget;
            root.nudge = 0;
            root.press = root.pressTarget;
            root.lean = 0;
            return;
        }
        clock.running = true;
    }

    function _advance(seconds: real): void {
        const pace = 1 / Math.max(0.1, Appearance.animMultiplier ?? 1);
        if (root.dragged) {
            const now = (root.dragPosition - root._lastDrag) / seconds;
            root._lastDrag = root.dragPosition;
            root._dragV += (now - root._dragV) * Math.min(1, seconds * 18);
        } else {
            root._dragV = 0;
        }
        const leanTarget = Math.max(-14, Math.min(14, root._dragV * 0.014)) * (root.isVertical ? -root._side : 1);
        root._hold = Math.max(0, root._hold - seconds);

        const steps = Math.max(1, Math.ceil(seconds * 480));
        const dt = seconds / steps;
        // Picked up or offered a file mid-arrival: the livelier spring takes over.
        const arriving = root._arriving && root.liftTarget === 0;
        const w = (arriving ? 15 : 25) * pace;
        const liftZ = arriving ? 1 : 0.55;
        const nudgeW = (root._shaking ? 38 : 25) * pace;
        const nudgeZ = root._shaking ? 0.22 : 0.62;
        // Down quickly, back up with a bounce.
        const held = root.pressTarget > 0;
        const pressW = (held ? 42 : 27) * pace;
        const pressZ = held ? 0.9 : 0.36;
        const leanW = 17 * pace;
        let lift = root.lift, liftV = root._liftV, nudge = root.nudge, nudgeV = root._nudgeV;
        let press = root.press, pressV = root._pressV, lean = root.lean, leanV = root._leanV;
        for (let i = 0; i < steps; i++) {
            if (root._hold <= 0) {
                liftV += (w * w * (root.liftTarget - lift) - 2 * liftZ * w * liftV) * dt;
                lift += liftV * dt;
            }
            nudgeV += (nudgeW * nudgeW * -nudge - 2 * nudgeZ * nudgeW * nudgeV) * dt;
            nudge += nudgeV * dt;
            pressV += (pressW * pressW * (root.pressTarget - press) - 2 * pressZ * pressW * pressV) * dt;
            press += pressV * dt;
            leanV += (leanW * leanW * (leanTarget - lean) - 2 * 0.42 * leanW * leanV) * dt;
            lean += leanV * dt;
        }
        const still = root._hold <= 0
            && Math.abs(lift - root.liftTarget) < 0.05 && Math.abs(liftV) < 1
            && Math.abs(nudge) < 0.05 && Math.abs(nudgeV) < 1
            && Math.abs(press - root.pressTarget) < 0.004 && Math.abs(pressV) < 0.05
            && Math.abs(leanTarget) < 0.05 && Math.abs(lean) < 0.05 && Math.abs(leanV) < 1;
        if (still) {
            clock.running = false;
            lift = root.liftTarget;
            nudge = 0;
            press = root.pressTarget;
            lean = 0;
            liftV = nudgeV = pressV = leanV = 0;
            root._dragV = 0;
            root._shaking = false;
            root._arriving = false;
        }
        root._liftV = liftV;
        root._nudgeV = nudgeV;
        root._pressV = pressV;
        root._leanV = leanV;
        root.lift = lift;
        root.nudge = nudge;
        root.press = press;
        root.lean = lean;
    }

    FrameAnimation {
        id: clock
        // A late frame slows the motion down instead of making it jump.
        onTriggered: root._advance(Math.min(Math.max(frameTime, 0.001), 0.025))
    }
}
