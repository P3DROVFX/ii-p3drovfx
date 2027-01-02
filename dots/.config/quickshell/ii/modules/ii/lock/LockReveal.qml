import QtQuick
import qs.modules.common
import qs.modules.common.widgets

/**
 * How a piece of a lock style comes and goes: it slides, grows and sharpens into place, with the
 * islands' own blur (LockEdgeBlur). Give it the size of what it holds.
 *
 * Three clocks drive it. `entry` is the style's entrance, where `delay` is the piece's turn.
 * `exit` runs both ways with the unlock and the Always On Display. `shown` is its own business.
 */
Item {
    id: root

    property real entry: 1
    property real exit: 1
    // The share of the entrance it waits for, 0 to 0.5.
    property real delay: 0
    property bool shown: true
    // Where it comes from, and how much smaller it is there.
    property real fromX: 0
    property real fromY: 24
    property real shrink: 0.1
    property bool blurs: true

    function soften(x) {
        const t = Math.max(0, Math.min(1, x));
        return t * t * (3 - 2 * t);
    }
    // Goes a little past the end and comes back.
    function spring(x) {
        const t = Math.max(0, Math.min(1, x)) - 1;
        return 1 + 2.1 * t * t * t + 1.1 * t * t;
    }

    readonly property real turn: (root.entry - root.delay) / 0.5
    // The last to come is the first to leave.
    readonly property real staying: root.soften((root.exit - root.delay * 0.6) / (1 - root.delay * 0.6))
    property real presence: root.shown ? 1 : 0
    property real place: root.shown ? 1 : 0
    Behavior on presence {
        enabled: !Appearance.reducedMotion
        NumberAnimation {
            duration: Appearance.animation.elementMoveFast.duration * (root.shown ? 1.5 : 1)
            easing.type: Easing.OutSine
        }
    }
    Behavior on place {
        enabled: !Appearance.reducedMotion
        NumberAnimation {
            duration: Appearance.animation.elementMove.duration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
        }
    }

    readonly property real clearness: root.soften(root.turn) * root.staying * root.presence
    readonly property real pose: root.spring(root.turn) * root.staying * root.place
    readonly property bool settled: root.clearness >= 1

    // ── What LockEdgeBlur reads ─────────────────────────────────────────────
    readonly property real blur: 1 - root.clearness
    readonly property real fold: 1
    readonly property real visibleWidth: root.width + 400

    // It is there before it is sharp, or the blur would never be seen.
    opacity: Math.min(1, root.clearness * 1.7)
    visible: opacity > 0
    scale: 1 - root.shrink * (1 - root.pose)
    transform: Translate {
        x: root.fromX * (1 - root.pose)
        y: root.fromY * (1 - root.pose)
    }

    layer.enabled: root.blurs && root.visible && !root.settled && GraphicsInfo.api !== GraphicsInfo.Software
    layer.smooth: true
    layer.mipmap: true
    layer.sourceRect: Qt.rect(-24, -24, root.width + 48, root.height + 48)
    layer.effect: LockEdgeBlur { motion: root }
}
