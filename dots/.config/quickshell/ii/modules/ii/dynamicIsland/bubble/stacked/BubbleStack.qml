pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import qs.modules.common
import qs.modules.common.widgets
import "LiquidSim.js" as Liquid
import "StackOrder.js" as Order

/**
 * One side's bubbles as a pile: the focused one whole beside the island, the rest tucked
 * behind it, and all of them one liquid.
 *
 * Nothing here is an authored animation. A single simulation steps every bubble on one
 * clock: springs for where it sits and how large it is, a loose one for the stretch its
 * own speed gives it, and a bond between any two shapes that have touched. Whatever
 * happens in the middle of something else (a click during an arrival, the island growing
 * under a drag) only moves a target, and the velocities already there carry on.
 *
 * The clock runs while something moves and stops a moment after: the window is as wide
 * as the screen, so every frame it draws at rest would be paid in full.
 */
Item {
    id: pile

    // ── What the island says ─────────────────────────────────────────────────
    required property string side
    /** This side's activities, front first. */
    required property var ids
    /** The island is showing its resting face: the bubbles are out. */
    required property bool out
    required property string expandedBubbleId
    required property bool mayExpand
    /** The most bubbles drawn; past it the last one counts the rest. */
    property int maxVisible: 4
    /** Resting the pointer on the pile spreads it. */
    property bool fans: true
    /** What one of them has to say (see BubbleNews); its bubble is handed over in front. */
    property var news: null
    /** How much it stretches, wobbles and clings: 0 is a plain spring, 1 the design. */
    property real liquidity: 1

    required property real diameter
    required property real gap
    required property real centerY
    required property real bodyCenterX
    required property real bodyTop
    required property real bodyWidth
    required property real bodyHeight
    required property real bodyRadius
    required property real reservedEdge
    required property color surfaceColor
    required property bool shadowEnabled
    property bool cutAtEdge: false

    signal expandRequested(string activityId)
    signal collapseRequested(string activityId)
    signal focusRequested(string activityId)
    signal moveRequested(string activityId, int index)
    signal cycleRequested(int step)
    signal pointerChanged(bool over)
    signal reachChanged(real reach)
    /** A drop left the island (below 0) or went into it. */
    signal bodyKicked(real amount)

    readonly property bool toRight: pile.side !== "left"
    readonly property real direction: pile.toRight ? 1 : -1
    readonly property real edge: pile.bodyCenterX + pile.direction * pile.bodyWidth / 2
    readonly property vector4d bodyShape: Qt.vector4d(pile.bodyCenterX, pile.bodyTop + pile.bodyHeight / 2,
        pile.bodyWidth, pile.bodyHeight)

    // ── Who is drawn ─────────────────────────────────────────────────────────
    readonly property var drawn: Order.visible(pile.ids, pile.maxVisible)
    readonly property var shownIds: pile.drawn.ids
    /** Kept through the counter's exit, which would otherwise read "+0". */
    property int hiddenCount: 0
    onDrawnChanged: if (pile.drawn.hidden > 0) pile.hiddenCount = pile.drawn.hidden

    /** Every bubble there is, by activity: the ones on show and the ones going home. */
    property var bubbles: ({})
    property ListModel model: ListModel {}

    function bubbleAt(rank) {
        return rank >= 0 && rank < pile.shownIds.length ? (pile.bubbles[pile.shownIds[rank]] ?? null) : null;
    }
    readonly property var lifted: Object.values(pile.bubbles).find(bubble => bubble && bubble.dragging) ?? null
    /** The one over all the others: in the hand, or grown under the pointer. */
    readonly property var raised: pile.lifted ?? Object.values(pile.bubbles).find(bubble => bubble && bubble.risen) ?? null
    /** The size of a bubble behind once the pointer has rested on it: a click now opens it. */
    readonly property real primedSize: 2 * Math.round(pile.diameter * 0.65)

    function sync() {
        for (const id of pile.shownIds) {
            if (!pile.bubbles[id])
                pile.model.append({ activityId: id });
        }
        pile.wake();
    }
    function retire(id) {
        for (let i = 0; i < pile.model.count; i++) {
            if (pile.model.get(i).activityId === id) {
                pile.model.remove(i);
                return;
            }
        }
    }
    onShownIdsChanged: Qt.callLater(pile.sync)
    Component.onCompleted: pile.sync()

    /** The mask entries of every bubble's hit target. */
    readonly property var maskRegions: Object.values(pile.bubbles).filter(bubble => bubble).map(bubble => bubble.maskRegion)

    // ── The layout: where everything is heading ──────────────────────────────
    readonly property var front: pile.bubbleAt(0)
    readonly property bool cardOpen: pile.front !== null && pile.front.isExpanded
    readonly property var restWidths: pile.shownIds.map((id, rank) => rank === 0
        ? Math.max(pile.diameter, pile.bubbles[id]?.wantedWidth ?? pile.diameter) : pile.diameter)
    readonly property var restOffsets: Order.centres(pile.restWidths, {
        diameter: pile.diameter,
        gap: pile.gap,
        tucked: 0.55,
        fanned: 0.88,
        fan: pile.fanned && !pile.cardOpen ? 1 : 0,
        counter: 0.85,
        counterLast: pile.drawn.hidden > 0,
        cardOpen: pile.cardOpen
    })
    readonly property real restReach: !pile.out || pile.restWidths.length === 0 ? 0
        : Math.max(...pile.restOffsets.map((offset, rank) => offset + pile.restWidths[rank] / 2))
    onRestOffsetsChanged: pile.wake()
    onRestReachChanged: pile.wake()
    onOutChanged: pile.wake()
    onEdgeChanged: pile.wake()

    // ── The pointer ──────────────────────────────────────────────────────────
    property var hoveredIds: []
    readonly property bool hovered: pile.hoveredIds.length > 0
    property bool fanned: false
    function notePointer(id, over) {
        const others = pile.hoveredIds.filter(other => other !== id);
        if (!over && others.length === pile.hoveredIds.length)
            return;
        pile.hoveredIds = over ? others.concat(id) : others;
    }
    onHoveredChanged: {
        pile.pointerChanged(pile.hovered);
        if (pile.hovered) {
            fanTimer.stop();
            pile.fanned = pile.fans && pile.shownIds.length > 1;
        } else {
            fanTimer.restart();
        }
    }
    // Between two bubbles, or off the edge for a moment, the pile stays open.
    Timer {
        id: fanTimer
        interval: 180
        onTriggered: pile.fanned = false
    }

    function tapped(id) {
        if (id === Order.MORE_ID) {
            pile.cycleRequested(-1);
        } else if (pile.shownIds[0] !== id) {
            const primed = pile.bubbles[id]?.primed === true;
            pile.focusRequested(id);
            if (primed)
                pile.expandRequested(id);
        } else if (pile.front && pile.front.card.canExpand) {
            pile.expandRequested(id);
        }
    }

    /** Let go of after a drag: opened if pulled down, else seated where it was dropped. */
    function dropped(bubble, outwards, down) {
        const id = bubble.activityId;
        if (id === Order.MORE_ID)
            return;
        if (down > pile.diameter * 0.9 && bubble.card.canExpand) {
            if (bubble.rank > 0)
                pile.focusRequested(id);
            pile.expandRequested(id);
            return;
        }
        const index = Order.dropIndex(pile.restOffsets, bubble.rank, bubble.restOffset + outwards);
        const last = pile.drawn.hidden > 0 ? pile.shownIds.length - 2 : pile.shownIds.length - 1;
        if (Math.min(index, last) !== bubble.rank)
            pile.moveRequested(id, Math.min(index, last));
    }

    property real wheelTravel: 0
    /** Turns the pile by whole notches. False with nothing to turn, so the wheel goes on. */
    function turn(delta) {
        if (pile.ids.length < 2 || pile.cardOpen)
            return false;
        pile.wheelTravel += delta;
        if (Math.abs(pile.wheelTravel) >= 120) {
            pile.cycleRequested(pile.wheelTravel < 0 ? 1 : -1);
            pile.wheelTravel = 0;
        }
        return true;
    }

    // ── The simulation ───────────────────────────────────────────────────────
    property bool awake: false
    property int calmFrames: 0
    /** Not reactive on purpose: written every frame, read only by the next one. */
    property var world: ({ edge: NaN, room: 0, roomV: 0, bonds: ({}) })

    function wake() {
        pile.calmFrames = 0;
        if (!pile.awake)
            pile.awake = true;
    }

    FrameAnimation {
        running: pile.awake
        onTriggered: pile.step(Math.min(0.05, frameTime > 0 ? frameTime : 1 / 60) / Math.max(0.25, Appearance.animMultiplier))
    }

    /** A bubble with something to say gives a start. */
    function excite(bubble) {
        if (!bubble.sim || Appearance.reducedMotion)
            return;
        bubble.sim.swellV += 2.6 * pile.liquidity;
        bubble.sim.syV += 0.9 * pile.liquidity;
        pile.wake();
    }

    /** A bubble on its first frame: a drop of the island, or of the bubble it hides behind. */
    function born(bubble) {
        const ahead = bubble.rank > 0 ? pile.bubbleAt(bubble.rank - 1) : null;
        const behind = ahead !== null && ahead.sim && ahead.presence > 0.5;
        if (!behind)
            pile.bodyKicked(-0.5);
        return {
            offset: behind ? ahead.sim.offset : -pile.diameter / 2, offsetV: 0,
            w: pile.diameter, wV: 0, h: pile.diameter, hV: 0,
            presence: behind ? 0.4 : 0.85, presenceV: 0,
            swell: 0, swellV: 0, leanX: 0, leanXV: 0, leanY: 0, leanYV: 0,
            pull: 0, pullV: 0, sag: 0, sagV: 0, sx: 0, sxV: 0, sy: 0, syV: 0,
            melt: 0, meltV: 0, x: NaN, y: 0, asleep: false, lastRank: bubble.rank
        };
    }

    function step(dt) {
        const world = pile.world;
        const d = pile.diameter;
        const snap = Appearance.reducedMotion;
        const liquid = snap ? 0 : pile.liquidity;
        let busy = false;
        const moved = (node, key, target, spec, epsilon) => {
            if (snap || Liquid.settled(node, key, target, epsilon)) {
                Liquid.land(node, key, target);
                return;
            }
            Liquid.spring(node, key, target, spec, dt);
            busy = true;
        };

        // The body's edge carries the bubbles, but not all at once: they lag it, so an
        // island growing runs into them and one shrinking pulls away.
        let edgeStep = isNaN(world.edge) ? 0 : (pile.edge - world.edge) * pile.direction;
        world.edge = pile.edge;
        if (Math.abs(edgeStep) > 0.01)
            busy = true;
        const lag = Math.max(-d * 0.6, Math.min(d * 0.6, edgeStep)) * 0.5 * liquid;

        const list = Object.values(pile.bubbles).filter(bubble => bubble);
        const nodes = [];
        const gone = [];
        for (const bubble of list) {
            if (!bubble.sim)
                bubble.sim = pile.born(bubble);
            const sim = bubble.sim;
            const present = bubble.present;
            if (bubble.rank >= 0)
                sim.lastRank = bubble.rank;
            if (sim.asleep) {
                if (!present) {
                    if (bubble.rank < 0)
                        gone.push(bubble.activityId);
                    continue;
                }
                Object.assign(sim, pile.born(bubble));
            }

            // Where to.
            const left = bubble.rank < 0;
            const ahead = left && sim.lastRank > 0 && pile.out ? pile.bubbleAt(Math.min(sim.lastRank, pile.shownIds.length) - 1) : null;
            const home = ahead !== null && ahead.sim ? ahead.sim.offset : -d * 0.95;
            const target = present ? (pile.restOffsets[bubble.rank] ?? 0) : home;
            const large = bubble.isExpanded || sim.h > d * 1.4;
            const seat = !present ? Liquid.SPRINGS.home : (large || pile.cardOpen ? Liquid.SPRINGS.card : Liquid.SPRINGS.seat);
            if (present) {
                // Never lagged deeper into the body than a kiss.
                const kiss = sim.w / 2 - d * 0.16;
                sim.offset = lag > 0 ? Math.max(sim.offset - lag, Math.min(sim.offset, kiss)) : sim.offset - lag;
            }
            const wasW = sim.w;
            const wasH = sim.h;
            moved(sim, "offset", target, seat, 0.05);
            moved(sim, "w", present ? Math.max(d, bubble.reducedToCircle && !bubble.primed ? d : bubble.wantedWidth) : d, seat, 0.05);
            moved(sim, "h", present ? Math.max(d, bubble.reducedToCircle && !bubble.primed ? d : bubble.wantedHeight) : d, seat, 0.05);
            moved(sim, "presence", present ? 1 : (ahead !== null ? 0 : 0.85), Liquid.SPRINGS.seat, 0.002);

            // Under the hand.
            const holding = bubble.card.holdPending === true;
            const swell = !present || bubble.isExpanded ? 0 : bubble.pressed && !bubble.dragging ? -0.1
                : bubble.dragging ? 0.06 : bubble.hovered && !holding ? 0.07 : 0;
            moved(sim, "swell", swell, bubble.pressed ? Liquid.SPRINGS.press : Liquid.SPRINGS.jelly, 0.0008);
            moved(sim, "leanX", bubble.leanX * pile.direction * d * 0.055, Liquid.SPRINGS.lean, 0.03);
            moved(sim, "leanY", bubble.leanY * d * 0.045, Liquid.SPRINGS.lean, 0.03);
            const outwards = bubble.dragX * pile.direction;
            // Inwards there is the rest of the pile to cross, but not the island.
            const inwards = Math.max(d * 0.4, target - (pile.restOffsets[0] ?? 0) + d * 0.4);
            const hand = bubble.dragging ? Liquid.SPRINGS.drag : Liquid.SPRINGS.jelly;
            moved(sim, "pull", Liquid.rubber(outwards, outwards > 0 ? d * 2.4 : inwards * 1.3, outwards > 0 ? d * 2.2 : inwards * 1.3), hand, 0.05);
            moved(sim, "sag", Liquid.rubber(bubble.dragY, d * 1.4, d * 1.1), hand, 0.05);

            // The stretch, off how fast it really went across the screen.
            const x = pile.edge + pile.direction * (sim.offset + sim.pull + sim.leanX);
            const y = sim.sag + sim.leanY;
            const width = Math.max(1, sim.w);
            const height = Math.max(1, sim.h);
            const jumped = isNaN(sim.x) || dt <= 0;
            const open = Math.max(0, Math.min(1, (sim.h - d) / (d * 1.5)));
            Liquid.stretch(sim, {
                growX: jumped ? 0 : (sim.w - wasW) / width / dt, growY: jumped ? 0 : (sim.h - wasH) / height / dt,
                travelX: jumped ? 0 : (x - sim.x) / width / dt, travelY: jumped ? 0 : (y - sim.y) / height / dt
            }, liquid * (1 - 0.85 * open), dt);
            const speed = jumped ? 0 : Math.hypot(x - sim.x, y - sim.y) / d / dt;
            sim.x = x;
            sim.y = y;
            if (Math.abs(sim.sx) + Math.abs(sim.sy) > 0.0012 || Math.abs(sim.sxV) + Math.abs(sim.syV) > 0.012)
                busy = true;
            else {
                Liquid.land(sim, "sx", 0);
                Liquid.land(sim, "sy", 0);
            }
            moved(sim, "melt", Math.min(1, speed * 0.16 + (bubble.dragging ? 0.5 : 0)) * liquid, Liquid.SPRINGS.home, 0.004);

            // Home, and still: it stops being drawn, and one that left is forgotten.
            const drowned = !present && (sim.presence < 0.06 || sim.offset < -d * 0.85);
            if (drowned) {
                sim.asleep = true;
                if (ahead === null)
                    pile.bodyKicked(0.7);
                if (left)
                    gone.push(bubble.activityId);
            }

            const held = Math.min(0.14, Math.hypot(sim.pull, sim.sag) / d * 0.07) * liquid * (bubble.dragging ? 1 : 0);
            const sideways = Math.abs(sim.pull) >= Math.abs(sim.sag);
            const scale = Liquid.scaleOf(sim.sx + (sideways ? held : 0), sim.sy + (sideways ? 0 : held));
            bubble.offset = sim.offset + sim.pull + sim.leanX;
            bubble.drift = sim.sag + sim.leanY;
            bubble.liveWidth = sim.w;
            bubble.liveHeight = sim.h;
            bubble.presence = sim.asleep ? 0 : Math.max(0, sim.presence);
            bubble.scaleX = scale.x * (1 + sim.swell);
            // Under the island's edge it may not stand taller than the island: the bulge
            // would show above and below it.
            const under = Math.max(0, Math.min(1, 0.5 - bubble.offset / Math.max(d, sim.w)));
            bubble.scaleY = Math.min(scale.y * (1 + sim.swell), 1.3 - 0.34 * Math.min(1, under * 2));
            // Melted shapes swell where they lie over each other: not under the island either.
            bubble.melt = Math.max(0, sim.melt) * d * 0.4 * (1 - Math.min(1, under * 2));

            if (!sim.asleep) {
                const halfW = sim.w * bubble.presence * bubble.scaleX / 2;
                const cap = Math.min(d * bubble.presence * bubble.scaleY / 2, halfW);
                // A card's corner is rounder than the neck's end: the end sits inside the corner.
                const inset = Math.max(0, bubble.radius * bubble.scaleX - cap);
                nodes.push({ id: bubble.activityId, bubble: bubble, x: x, y: pile.centerY + y, half: halfW - inset, cap: cap, held: bubble.dragging });
            }
        }

        if (pile.stepBonds(nodes, liquid, dt))
            busy = true;
        moved(world, "room", pile.restReach, Liquid.SPRINGS.room, 0.1);
        pile.reportReach();

        for (const id of gone)
            pile.retire(id);
        pile.poseField(nodes);

        pile.calmFrames = busy ? 0 : pile.calmFrames + 1;
        // Asleep only after a pause: starting and stopping the clock with every event of
        // a moving pointer costs more than the frames it saves.
        if (pile.calmFrames > 24)
            pile.awake = false;
    }

    /** Moves every bond on, and picks the necks worth drawing. */
    function stepBonds(nodes, liquid, dt) {
        const world = pile.world;
        const d = pile.diameter;
        const bodyCap = Math.max(1, Math.min(pile.bodyRadius, pile.bodyHeight / 2, d * 0.6,
            pile.centerY - pile.bodyTop));
        const bodyInset = Math.max(0, Math.min(pile.bodyRadius, pile.bodyHeight / 2) - bodyCap);
        const everyone = nodes.concat({ id: "", x: pile.edge - pile.direction * (bodyCap + bodyInset), y: pile.centerY,
            half: bodyCap, cap: bodyCap, held: false });
        const live = {};
        const necks = [];
        let busy = false;
        for (let i = 0; i < everyone.length; i++) {
            for (let j = i + 1; j < everyone.length; j++) {
                const a = everyone[i].x <= everyone[j].x ? everyone[i] : everyone[j];
                const b = a === everyone[i] ? everyone[j] : everyone[i];
                const key = a.id < b.id ? a.id + "|" + b.id : b.id + "|" + a.id;
                const bond = live[key] = world.bonds[key] ?? Liquid.newBond();
                const held = a.held || b.held;
                const gap = b.x - b.half - (a.x + a.half);
                const withBody = a.id === "" || b.id === "";
                // In the hand it holds for as long as it can reach; let go, it ages.
                if (held && !bond.broken)
                    bond.apart = 0;
                const reach = held ? d * 0.85 : (withBody ? (pile.gap + 4) * 2.2 : d * 0.3);
                if (liquid <= 0.01) {
                    bond.strength = 0;
                    continue;
                }
                if (Liquid.stepBond(bond, gap, reach, dt))
                    busy = true;
                // A sculpted body's wall curves away from its box: what is left of a torn neck
                // would hang in the air beside it.
                if (bond.strength > 0.01 && !(withBody && pile.cutAtEdge && bond.broken))
                    necks.push({ strength: Math.min(1, bond.strength), left: a.x + a.half - a.cap - pile.edge, leftCap: a.cap, leftY: a.y,
                        right: b.x - b.half + b.cap - pile.edge, rightCap: b.cap, rightY: b.y });
            }
        }
        world.bonds = live;
        // Shapes this far into each other have no neck between them (see the shader).
        const open = necks.filter(neck => neck.left + neck.leftCap * 0.574 < neck.right - neck.rightCap * 0.574)
            .sort((first, second) => second.strength - first.strength);
        field.necks = open.slice(0, 5);
        return busy;
    }

    function reportReach() {
        const room = Math.max(0, pile.world.room);
        const outer = pile.edge + pile.direction * room;
        const reach = room < 0.5 ? 0 : Math.max(0, Math.ceil((outer - pile.reservedEdge) * pile.direction));
        if (reach !== field.reportedReach) {
            field.reportedReach = reach;
            pile.reachChanged(reach);
        }
    }

    function poseField(nodes) {
        field.poses = nodes.map(node => node.bubble)
            .sort((a, b) => (a.rank < 0 ? 99 : a.rank) - (b.rank < 0 ? 99 : b.rank)).slice(0, 7);
    }

    // ── What is drawn ────────────────────────────────────────────────────────
    Item {
        id: field
        /** From the edge, as the bubbles are: the island may move between a step and its frame. */
        property var necks: []
        property var poses: []
        property int reportedReach: 0

        readonly property real bleed: 24
        readonly property real inner: Math.min(pile.bodyWidth / 2, Math.max(pile.bodyRadius, pile.diameter) + field.bleed)
        /** Room for the pile and for a bubble pulled off it, stepped so it is not resized as it moves. */
        readonly property real outer: Math.ceil((Math.max(pile.restReach, pile.world.room, ...pile.restWidths)
            + pile.diameter * 2.6 + field.bleed) / 32) * 32
        readonly property real tallest: Math.max(pile.diameter, ...field.poses.map(bubble => bubble.wantedHeight),
            ...field.poses.map(bubble => bubble.liveHeight))
        x: pile.toRight ? Math.floor(pile.edge - field.inner) : Math.ceil(pile.edge + field.inner) - field.width
        y: Math.floor(pile.centerY - pile.diameter * 1.7 - field.bleed)
        width: Math.ceil(field.inner + field.outer)
        height: Math.ceil((pile.diameter * 2.4 + field.tallest * 1.1 + 2 * field.bleed) / 32) * 32
        visible: field.poses.length > 0

        /** As AuxiliaryBubbleSurface: tucked under an opaque body, met exactly by a see-through one. */
        readonly property real bodyCut: pile.surfaceColor.a >= 0.999 && !pile.cutAtEdge ? 1.5 : 0

        function shapeAt(index) {
            const bubble = field.poses[index];
            return bubble ? Qt.vector4d(bubble.shape.x - field.x, bubble.shape.y - field.y, bubble.shape.z, bubble.shape.w)
                : Qt.vector4d(0, 0, 0, 0);
        }
        function formAt(index) {
            return field.poses[index]?.form ?? Qt.vector4d(1, 1, 0, 0);
        }
        function neckAt(index) {
            const neck = field.necks[index];
            return neck ? Qt.vector4d(pile.edge + neck.left - field.x, neck.leftCap, pile.edge + neck.right - field.x, neck.rightCap) : Qt.vector4d(0, 0, 0, 0);
        }
        function bondAt(index) {
            const neck = field.necks[index];
            return neck ? Qt.vector4d(neck.leftY - field.y, neck.rightY - field.y, neck.strength, 0) : Qt.vector4d(0, 0, 0, 0);
        }

        ShaderEffect {
            id: silhouette
            anchors.fill: parent
            opacity: pile.surfaceColor.a
            // As a layer of its own, not a MultiEffect beside a hidden source: that one kept
            // the texture of the size the field had before, and drew the pile beside itself.
            layer.enabled: pile.shadowEnabled
            layer.effect: MultiEffect {
                autoPaddingEnabled: true
                shadowEnabled: true
                shadowColor: Qt.rgba(0, 0, 0, 0.45)
                shadowBlur: 1.8
                shadowVerticalOffset: 0
                shadowHorizontalOffset: 0
            }

            property vector2d resolution: Qt.vector2d(width, height)
            property color fillColor: Qt.rgba(pile.surfaceColor.r, pile.surfaceColor.g, pile.surfaceColor.b, 1)
            property vector4d mainShape: Qt.vector4d(pile.bodyShape.x - field.x, pile.bodyShape.y - field.y,
                pile.bodyShape.z, pile.bodyShape.w)
            property real mainRadius: pile.bodyRadius
            property real bodyCut: field.bodyCut
            property vector4d shape0: field.shapeAt(0)
            property vector4d shape1: field.shapeAt(1)
            property vector4d shape2: field.shapeAt(2)
            property vector4d shape3: field.shapeAt(3)
            property vector4d shape4: field.shapeAt(4)
            property vector4d shape5: field.shapeAt(5)
            property vector4d shape6: field.shapeAt(6)
            property vector4d form0: field.formAt(0)
            property vector4d form1: field.formAt(1)
            property vector4d form2: field.formAt(2)
            property vector4d form3: field.formAt(3)
            property vector4d form4: field.formAt(4)
            property vector4d form5: field.formAt(5)
            property vector4d form6: field.formAt(6)
            property vector4d neck0: field.neckAt(0)
            property vector4d neck1: field.neckAt(1)
            property vector4d neck2: field.neckAt(2)
            property vector4d neck3: field.neckAt(3)
            property vector4d neck4: field.neckAt(4)
            property vector4d bond0: field.bondAt(0)
            property vector4d bond1: field.bondAt(1)
            property vector4d bond2: field.bondAt(2)
            property vector4d bond3: field.bondAt(3)
            property vector4d bond4: field.bondAt(4)
            fragmentShader: Qt.resolvedUrl("shaders/liquidField.frag.qsb")
        }
    }

    Repeater {
        model: pile.model
        StackedBubble {
            id: entry
            stack: pile
            Component.onCompleted: {
                const next = Object.assign({}, pile.bubbles);
                next[entry.activityId] = entry;
                pile.bubbles = next;
                pile.wake();
            }
            Component.onDestruction: {
                // Gone first when the whole pile goes.
                if (!pile)
                    return;
                pile.notePointer(entry.activityId, false);
                if (pile.bubbles[entry.activityId] !== entry)
                    return;
                const next = Object.assign({}, pile.bubbles);
                delete next[entry.activityId];
                pile.bubbles = next;
            }
        }
    }
}
