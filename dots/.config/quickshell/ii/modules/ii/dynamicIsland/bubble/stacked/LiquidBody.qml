import QtQuick
import qs.modules.common
import "LiquidSim.js" as Liquid

/**
 * The island's own size as a liquid, for the stacked engine: springs in place of the
 * morph's authored curves, so a face changing half way through a change carries on from
 * the speed it had, and the stretch of LiquidSim over them.
 *
 * `width`/`height` are where the size really is, which is what the bar and the layout go
 * by; `drawnWidth`/`drawnHeight` carry the jelly as well and are only ever drawn. The
 * jelly is geometry, not a scale: the text on the island is never stretched with it.
 */
Item {
    id: body

    /** Off, it stays on its targets and costs nothing. */
    required property bool active
    required property real targetWidth
    required property real targetHeight
    /** A page-sized face: it settles without a bounce, which on that size is a wobble. */
    required property bool heavy
    /** On its way out: it may not lag behind the reveal. */
    required property bool hurried
    required property bool pressed
    property real liquidity: 1

    property real bodyWidth: body.targetWidth
    property real bodyHeight: body.targetHeight
    readonly property real drawnWidth: body.bodyWidth * body.scaleX
    readonly property real drawnHeight: body.bodyHeight * body.scaleY
    property real scaleX: 1
    property real scaleY: 1

    visible: false

    /** Not reactive on purpose: written every frame, read only by the next one. */
    property var sim: ({ w: 0, wV: 0, h: 0, hV: 0, sx: 0, sxV: 0, sy: 0, syV: 0, press: 0, pressV: 0 })
    property bool awake: false
    property int calmFrames: 0

    /** A drop joining the body (above 0) or leaving it: it swells, or gives, and wobbles. */
    function kick(amount) {
        if (!body.active || body.heavy || Appearance.reducedMotion)
            return;
        const limit = 1.6;
        body.sim.sxV = Math.max(-limit, Math.min(limit, body.sim.sxV + amount * body.liquidity));
        body.wake();
    }

    function wake() {
        if (!body.active)
            return;
        body.calmFrames = 0;
        body.awake = true;
    }
    function settle() {
        body.awake = false;
        body.sim = { w: body.targetWidth, wV: 0, h: body.targetHeight, hV: 0, sx: 0, sxV: 0, sy: 0, syV: 0, press: 0, pressV: 0 };
        body.bodyWidth = body.targetWidth;
        body.bodyHeight = body.targetHeight;
        body.scaleX = 1;
        body.scaleY = 1;
    }
    onActiveChanged: body.settle()
    onTargetWidthChanged: body.active ? body.wake() : body.settle()
    onTargetHeightChanged: body.active ? body.wake() : body.settle()
    onPressedChanged: body.wake()
    Component.onCompleted: body.settle()

    FrameAnimation {
        running: body.awake
        onTriggered: body.step(Math.min(0.05, frameTime > 0 ? frameTime : 1 / 60) / Math.max(0.25, Appearance.animMultiplier))
    }

    function step(dt) {
        if (Appearance.reducedMotion) {
            body.settle();
            return;
        }
        const sim = body.sim;
        const spec = body.hurried ? Liquid.SPRINGS.bodyHurried : body.heavy ? Liquid.SPRINGS.bodyHeavy : Liquid.SPRINGS.body;
        let busy = false;
        const moved = (key, target, how, epsilon) => {
            if (Liquid.settled(sim, key, target, epsilon)) {
                Liquid.land(sim, key, target);
                return;
            }
            Liquid.spring(sim, key, target, how, dt);
            busy = true;
        };
        const wasW = sim.w;
        const wasH = sim.h;
        moved("w", body.targetWidth, spec, 0.05);
        moved("h", body.targetHeight, spec, 0.05);
        moved("press", body.pressed && !body.heavy ? -0.035 : 0, body.pressed ? Liquid.SPRINGS.press : Liquid.SPRINGS.jelly, 0.0004);

        Liquid.stretch(sim, {
            growX: (sim.w - wasW) / Math.max(1, sim.w) / dt, growY: (sim.h - wasH) / Math.max(1, sim.h) / dt,
            travelX: 0, travelY: 0
        }, body.liquidity * (body.heavy || body.hurried ? 0.2 : 0.7), dt);
        if (Math.abs(sim.sx) + Math.abs(sim.sy) > 0.0006 || Math.abs(sim.sxV) + Math.abs(sim.syV) > 0.008) {
            busy = true;
        } else {
            Liquid.land(sim, "sx", 0);
            Liquid.land(sim, "sy", 0);
        }

        const scale = Liquid.scaleOf(sim.sx, sim.sy);
        body.bodyWidth = sim.w;
        body.bodyHeight = sim.h;
        body.scaleX = scale.x * (1 + sim.press * 0.6);
        body.scaleY = scale.y * (1 + sim.press);

        body.calmFrames = busy ? 0 : body.calmFrames + 1;
        if (body.calmFrames > 4)
            body.awake = false;
    }
}
