import QtQuick
import QtQuick.Shapes
import qs.modules.common

/**
 * Material 3 Expressive circular progress: a wavy indicator, a flat track, and a gap
 * between them.
 *
 * Two things keep it from looking mechanical. A running countdown moves the value once a
 * second; with `tickDuration` set, each tick glides linearly over exactly that second, so
 * the arc drains continuously instead of stepping and settling. Anything larger than a
 * tick (a reset, +1:00, a new phase) takes the eased spatial curve instead. And the wave
 * never switches off: pausing flattens it and resuming raises it again, over the same
 * motion, so the ring does not swap shapes under you.
 */
Item {
    id: root

    property real value: 0
    // The curve renderer leaves the ring's edges as hard steps at small sizes; a
    // multisampled layer smooths them. Off by default: big clock rings do not need it.
    property bool multisample: false
    property real thickness: 10
    property bool wavy: true
    property int waves: 14
    property real maxAmplitude: root.thickness * 0.32
    property real gapDegrees: 8
    property real pointsPerDegree: 1
    /// Duration of one regular tick of `value`, in ms. 0 eases every change.
    property int tickDuration: 0
    /// Opt-in: the wave travels along the ring while it is on screen.
    property bool animateWave: false
    property real wavePhase: 0
    property color colIndicator: ClockStyle.colPrimary
    property color colTrack: ClockStyle.colSecondaryContainer

    readonly property real clampedValue: Math.max(0, Math.min(1, root.value))
    property real animatedValue: 0
    Component.onCompleted: root.animatedValue = root.clampedValue
    property real waveAmount: root.wavy ? 1 : 0

    Behavior on waveAmount {
        enabled: !ClockStyle.reducedMotion
        animation: ClockStyle.motionDefault.numberAnimation.createObject(this)
    }
    Behavior on colIndicator {
        animation: ClockStyle.motionFast.colorAnimation.createObject(this)
    }

    NumberAnimation {
        id: glide
        target: root
        property: "animatedValue"
    }

    onClampedValueChanged: {
        const delta = Math.abs(root.clampedValue - root.animatedValue);
        const arcDeltaPx = delta * 2 * Math.PI * root.ringRadius;
        const tick = root.tickDuration > 0 && delta < 0.05;
        if (ClockStyle.reducedMotion || !root.visible) {
            glide.stop();
            root.animatedValue = root.clampedValue;
            return;
        }
        // On long countdowns (e.g. a 25-min pomodoro on a small dock tile), each
        // 1-second tick moves the arc by a fraction of a pixel. Running a 60 FPS
        // NumberAnimation to glide < 1.5 px rebuilds the CurveRenderer polyline
        // 60 times/s for zero visible change (~38% CPU + ~400 QObjects/s churn).
        if (tick && arcDeltaPx < 1.5) {
            if (glide.running)
                glide.stop();
            // Only snap once the accumulated sub-pixel movement is visible (>= 0.25 px)
            // or at the endpoints (0 / 1), avoiding pointless CurveRenderer retessellations.
            if (arcDeltaPx >= 0.25 || root.clampedValue <= 0 || root.clampedValue >= 1)
                root.animatedValue = root.clampedValue;
            return;
        }
        glide.stop();
        glide.from = root.animatedValue;
        glide.to = root.clampedValue;
        glide.duration = tick ? root.tickDuration : ClockStyle.motionDefault.duration;
        glide.easing.type = tick ? Easing.Linear : Easing.BezierSpline;
        glide.easing.bezierCurve = ClockStyle.motionDefault.bezierCurve;
        glide.start();
    }

    readonly property real amplitude: root.maxAmplitude * root.waveAmount
    readonly property real centre: Math.min(root.width, root.height) / 2
    readonly property real ringRadius: Math.max(0, root.centre - root.thickness / 2 - root.maxAmplitude)
    readonly property real sweep: root.animatedValue * 360
    readonly property real gap: root.sweep > 0 && root.sweep < 360 ? root.gapDegrees : 0

    readonly property var wavePoints: {
        const points = [];
        const sweep = root.sweep;
        if (sweep <= 0 || root.ringRadius <= 0)
            return points;
        const count = Math.max(2, Math.ceil(sweep * root.pointsPerDegree));
        const cx = root.width / 2;
        const cy = root.height / 2;
        for (let i = 0; i <= count; i++) {
            const degrees = sweep * i / count;
            const theta = (degrees - 90) * Math.PI / 180;
            const r = root.ringRadius + root.amplitude * Math.sin(degrees * Math.PI / 180 * root.waves - root.wavePhase);
            points.push(Qt.point(cx + r * Math.cos(theta), cy + r * Math.sin(theta)));
        }
        return points;
    }

    NumberAnimation on wavePhase {
        running: root.animateWave && root.visible && root.amplitude > 0.01 && root.sweep > 0
        from: 0
        to: Math.PI * 2
        duration: 1600
        loops: Animation.Infinite
    }

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        layer.enabled: root.multisample
        layer.samples: 4

        ShapePath {
            strokeColor: root.sweep >= 360 ? "transparent" : root.colTrack
            strokeWidth: root.thickness
            capStyle: ShapePath.RoundCap
            fillColor: "transparent"

            PathAngleArc {
                centerX: root.width / 2
                centerY: root.height / 2
                radiusX: root.ringRadius
                radiusY: root.ringRadius
                startAngle: -90 + root.sweep + root.gap
                sweepAngle: Math.max(0, 360 - root.sweep - root.gap * 2)
            }
        }

        ShapePath {
            strokeColor: root.sweep > 0 ? root.colIndicator : "transparent"
            strokeWidth: root.thickness
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            fillColor: "transparent"

            PathPolyline {
                path: root.wavePoints
            }
        }
    }
}
