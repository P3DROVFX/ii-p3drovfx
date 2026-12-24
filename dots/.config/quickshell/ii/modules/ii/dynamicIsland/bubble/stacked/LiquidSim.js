.pragma library

/**
 * The liquid: springs, jelly stretch and the necks between shapes. Pure functions, so
 * node can test them.
 *
 * Ported from Essentials Island's LiquidBody.kt and LiquidField.kt (MIT, (c) 2025 Sameera
 * Sandakelum, github.com/sameerasw/Island), with its constants. Two ideas carry it:
 *
 *  - A body has no authored squash. It reads how fast it travels and grows, and a loose
 *    spring turns that speed into stretch along the movement, keeping its volume. Any
 *    movement at all then looks liquid, interruptions included.
 *  - A neck is a bond with a memory. Shapes that touch are bonded; pulled apart they trail
 *    a neck that thins with distance and with age, tears, and each half heals back into
 *    its cap. Only touching again bonds them back.
 */

/** Essentials runs its liquid this much faster than its springs' nominal rate. */
var PACE = 1.35;
var SUBSTEP = 1 / 120;

/** Stiffness and damping ratio of each movement. */
var SPRINGS = {
    // A bubble taking its place: the loose one, because this is the movement being watched.
    seat: { k: 150 * PACE * PACE, z: 0.72 },
    // A card growing out of a bubble: large, so it must not wobble.
    card: { k: 300, z: 0.86 },
    // Going home into the island.
    home: { k: 220 * PACE, z: 1 },
    // Under the hand: close behind it, not glued to it.
    drag: { k: 1100, z: 0.8 },
    press: { k: 900, z: 0.6 },
    // Let go of.
    jelly: { k: 520, z: 0.42 },
    lean: { k: 420, z: 0.7 },
    // The island itself. A page-sized face only settles: a bounce that size is a wobble.
    body: { k: 300, z: 0.8 },
    bodyHeavy: { k: 330, z: 1 },
    bodyHurried: { k: 900, z: 1 },
    // The room the bar makes: it follows, it never bounces.
    room: { k: 320, z: 1 }
};

var STRETCH = { k: 520, z: 0.34, size: 0.035, travel: 0.05, max: 0.22, volume: 0.85 };

var BOND = {
    k: 700, z: 0.6,         // while it holds
    healK: 140, healZ: 1,   // each half going back into its cap
    life: 0.42,             // seconds a neck lasts however near the two stay
    tear: 0.22,             // strength it breaks at
    epsilon: 0.002
};

/** One spring, `node[key]` with its velocity beside it in `node[key + "V"]`. */
function spring(node, key, target, spec, dt) {
    var velocityKey = key + "V";
    var value = node[key];
    var velocity = node[velocityKey] || 0;
    var damping = 2 * spec.z * Math.sqrt(spec.k);
    for (var left = dt; left > 1e-6; left -= SUBSTEP) {
        var h = Math.min(left, SUBSTEP);
        velocity += (spec.k * (target - value) - damping * velocity) * h;
        value += velocity * h;
    }
    node[key] = value;
    node[velocityKey] = velocity;
}

function settled(node, key, target, epsilon) {
    return Math.abs(node[key] - target) < epsilon && Math.abs(node[key + "V"] || 0) < epsilon * 12;
}

function land(node, key, target) {
    node[key] = target;
    node[key + "V"] = 0;
}

/** A hard value eased into a ceiling it never crosses. */
function soft(raw, max) {
    return max <= 0 ? 0 : max * Math.tanh(raw / max);
}

/** A pull that gives less the further it goes. */
function rubber(distance, range, max) {
    return Math.sign(distance) * max * (1 - Math.exp(-Math.abs(distance) / range));
}

/**
 * The stretch, driven by speed. `motion` in units of the body per second: how fast it
 * travels and grows along each axis. `amount` is the user's liquidity.
 */
function stretch(node, motion, amount, dt) {
    var max = STRETCH.max * amount;
    var targetX = soft((STRETCH.size * motion.growX + STRETCH.travel * Math.abs(motion.travelX)) * amount, max);
    var targetY = soft((STRETCH.size * motion.growY + STRETCH.travel * Math.abs(motion.travelY)) * amount, max);
    spring(node, "sx", targetX, STRETCH, dt * PACE);
    spring(node, "sy", targetY, STRETCH, dt * PACE);
    node.sx = soft(node.sx, max * 1.5);
    node.sy = soft(node.sy, max * 1.5);
}

/** The drawn scale of a stretch: what one axis gains the other gives back. */
function scaleOf(sx, sy) {
    var x = 1 + sx;
    var y = 1 + sy;
    var volume = Math.pow(x * y, 0.5 * STRETCH.volume);
    return { x: x / volume, y: y / volume };
}

function newBond() {
    return { strength: 0, strengthV: 0, apart: 0, broken: true };
}

function bondTarget(gap, reach, apart) {
    if (gap <= 0)
        return 1;
    if (reach <= 0)
        return 0;
    var far = Math.min(1, gap / reach);
    var age = Math.min(1, apart / BOND.life);
    return (1 - far * far * far) * (1 - age * age);
}

/** Moves one bond on. Returns whether it still has somewhere to go. */
function stepBond(bond, gap, reach, dt) {
    var time = dt * PACE;
    if (gap <= 0) {
        bond.apart = 0;
        bond.broken = false;
    } else {
        bond.apart += time;
    }
    var target = bond.broken ? 0 : bondTarget(gap, reach, bond.apart);
    if (gap > 0 && target < BOND.tear) {
        bond.broken = true;
        target = 0;
    }
    spring(bond, "strength", target, bond.broken ? { k: BOND.healK, z: BOND.healZ } : BOND, time);
    var still = Math.abs(bond.strength - target) < BOND.epsilon && Math.abs(bond.strengthV) < BOND.epsilon * 12;
    if (still)
        land(bond, "strength", target);
    return !still || (gap > 0 && !bond.broken);
}
