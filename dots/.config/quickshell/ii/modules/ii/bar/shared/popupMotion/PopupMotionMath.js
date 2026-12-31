.pragma library

// Springs and geometry of the bar popups. Pure functions over plain objects: no QML,
// no singletons, so qmltestrunner (and the HTML prototype) run this same file.
//
// `side` is the screen edge the bar sits on: "top", "bottom", "left" or "right".
// Rects are {x, y, w, h}.

var STEP = 1 / 480;
var NEAR = 0.0015;
var SLOW = 0.06;
var REVEAL = 0.18;

function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)); }
function mix(a, b, t) { return a + (b - a) * t; }
function sideways(side) { return side === "left" || side === "right"; }

// 0 → 1 while `value` crosses [from, to].
function phase(value, from, to) {
    var t = clamp((value - from) / (to - from), 0, 1);
    return t * t * (3 - 2 * t);
}

// ── State ───────────────────────────────────────────────────────────────────

function createState() {
    return {
        target: 0, elapsed: 0, running: false,
        // `aim` is the target as the springs see it, a moment behind.
        aim: 0,
        lead: 0, trail: 0, vLead: 0, vTrail: 0,
        // How far each edge of the card still is from where it belongs, in px: what
        // a change of widget or of content size leaves to travel.
        off: { l: 0, t: 0, r: 0, b: 0 },
        vOff: { l: 0, t: 0, r: 0, b: 0 },
        aimOff: { l: 0, t: 0, r: 0, b: 0 },
        // The edge in front on each axis: it goes first and stretches the card.
        front: { l: false, t: false, r: false, b: false },
        // 0 → 1 while the content of a card taken from another popup is replaced.
        reveal: 1,
        sections: []
    };
}

function reset(state, value) {
    state.target = value;
    state.running = false;
    state.elapsed = 0;
    state.aim = state.lead = state.trail = value;
    state.vLead = state.vTrail = 0;
    state.reveal = 1;
    for (var k in state.off)
        state.off[k] = state.vOff[k] = state.aimOff[k] = 0;
    for (var i = 0; i < state.sections.length; i++) {
        var s = state.sections[i];
        s.p = s.goal = value;
        s.v = 0;
    }
}

// A section's own spring; the state only holds the ones taking part.
function createSection(value) {
    return { p: value, v: 0, goal: value };
}

// Turning around mid-flight keeps position and speed.
function retarget(state, value) {
    state.target = value;
    state.elapsed = 0;
    state.running = true;
}

function sectionDelay(sections, index, count, opening) {
    var c = opening ? sections.open : sections.close;
    var rank = opening ? index : count - 1 - index;
    return c.after + Math.min(c.maximumDelay, rank * c.step);
}

var EDGES = ["l", "t", "r", "b"];

// One step of a damped spring; the caller owns {p, v}.
function springForce(p, v, target, omega, damping) {
    return omega * omega * (target - p) - 2 * damping * omega * v;
}

// Moves everything by `seconds`. Returns true once it is at rest on the target.
// `pace` is 1 / animationMultiplier.
function advance(style, state, seconds, pace) {
    var opening = state.target > 0.5;
    var c = opening ? style.open : style.close;
    var turn = 2 * Math.PI * pace;
    var wl = turn / c.lead.response, zl = c.lead.damping;
    var wt = turn / c.trail.response, zt = c.trail.damping;
    var gf = style.glide.front, gb = style.glide.back;
    var sc = style.sections ? (opening ? style.sections.open : style.sections.close) : null;
    var ws = sc ? turn / sc.response : 0;
    var n = state.sections.length;
    var steps = Math.max(1, Math.ceil(seconds / STEP));
    var dt = seconds / steps;
    var off = state.off, vOff = state.vOff, aimOff = state.aimOff;
    var gliding = false;
    for (var g = 0; g < 4; g++)
        gliding = gliding || off[EDGES[g]] !== 0 || vOff[EDGES[g]] !== 0;
    // The share of the way to its target `aim` covers in one step.
    var soft = style.soften > 0 ? Math.min(1, dt * pace / style.soften) : 1;
    state.reveal = Math.min(1, state.reveal + seconds * pace / REVEAL);

    for (var i = 0; i < steps; i++) {
        state.aim += (state.target - state.aim) * soft;
        state.vLead += springForce(state.lead, state.vLead, state.aim, wl, zl) * dt;
        state.lead += state.vLead * dt;
        state.vTrail += springForce(state.trail, state.vTrail, state.aim, wt, zt) * dt;
        state.trail += state.vTrail * dt;
        for (var e = 0; gliding && e < 4; e++) {
            var edge = EDGES[e];
            var spring = state.front[edge] ? gf : gb;
            aimOff[edge] -= aimOff[edge] * soft;
            vOff[edge] += springForce(off[edge], vOff[edge], aimOff[edge], turn / spring.response, spring.damping) * dt;
            off[edge] += vOff[edge] * dt;
        }
        state.elapsed += dt * pace;
        if (!sc)
            continue;
        for (var k = 0; k < n; k++) {
            var s = state.sections[k];
            // A section waits for its turn only from rest; one caught in
            // flight turns around at once.
            if (s.goal !== state.target && (s.v !== 0 || state.elapsed >= sectionDelay(style.sections, k, n, opening)))
                s.goal = state.target;
            if (s.p === s.goal && s.v === 0)
                continue;
            s.v += springForce(s.p, s.v, s.goal, ws, sc.damping) * dt;
            s.p += s.v * dt;
            if (Math.abs(s.p - s.goal) < NEAR && Math.abs(s.v) < SLOW) {
                s.p = s.goal;
                s.v = 0;
            }
        }
    }

    // Once a closing card has faded out there is nothing left to wait for.
    if (!opening && style.surfaceFade && Math.max(state.lead, state.trail) < 0.015) {
        reset(state, 0);
        return true;
    }
    var resting = Math.abs(state.lead - state.target) < NEAR && Math.abs(state.trail - state.target) < NEAR
        && Math.abs(state.vLead) < SLOW && Math.abs(state.vTrail) < SLOW && state.reveal === 1;
    for (var o in off)
        resting = resting && Math.abs(off[o]) < 0.25 && Math.abs(vOff[o]) < 4;
    for (var j = 0; resting && opening && sc && j < n; j++)
        resting = state.sections[j].p === state.target;
    if (resting)
        reset(state, state.target);
    return resting;
}

// ── Geometry ────────────────────────────────────────────────────────────────

// Where the open card rests. `inner` is the coordinate a card outside the bar starts
// at; `lo`/`hi` bound it along the bar.
function restRect(style, home, w, h, side, inner, lo, hi) {
    var r = { x: 0, y: 0, w: w, h: h };
    if (sideways(side)) {
        r.y = Math.max(lo, Math.min(hi - h, home.y + (home.h - h) / 2));
        if (style.overWidget)
            r.x = side === "left" ? home.x : home.x + home.w - w;
        else
            r.x = side === "left" ? inner : inner - w;
    } else {
        r.x = Math.max(lo, Math.min(hi - w, home.x + (home.w - w) / 2));
        if (style.overWidget)
            r.y = side === "top" ? home.y : home.y + home.h - h;
        else
            r.y = side === "top" ? inner : inner - h;
    }
    r.x = Math.round(r.x);
    r.y = Math.round(r.y);
    return r;
}

// Where it comes from and goes back to.
function seedRect(style, home, rest, side) {
    var seed = style.seed;
    if (seed.kind === "widget")
        return { x: home.x, y: home.y, w: home.w, h: home.h };
    var across = sideways(side);
    // As wide as the widget, hanging from the bar's edge.
    if (seed.kind === "drop") {
        if (across)
            return { x: side === "left" ? rest.x - seed.shift : rest.x + rest.w + seed.shift - seed.extent, y: home.y, w: seed.extent, h: home.h };
        return { x: home.x, y: side === "top" ? rest.y - seed.shift : rest.y + rest.h + seed.shift - seed.extent, w: home.w, h: seed.extent };
    }
    var point = seed.kind === "point";
    var w = rest.w * (point || across ? seed.extent : 1);
    var h = rest.h * (point || !across ? seed.extent : 1);
    var r = { x: rest.x, y: rest.y, w: w, h: h };
    if (across) {
        r.x = side === "left" ? rest.x - seed.shift : rest.x + rest.w + seed.shift - w;
        if (point) {
            var cy = clamp(home.y + home.h / 2, rest.y, rest.y + rest.h);
            r.y = cy - (cy - rest.y) * seed.extent;
        }
    } else {
        r.y = side === "top" ? rest.y - seed.shift : rest.y + rest.h + seed.shift - h;
        if (point) {
            var cx = clamp(home.x + home.w / 2, rest.x, rest.x + rest.w);
            r.x = cx - (cx - rest.x) * seed.extent;
        }
    }
    return r;
}

// The card right now, written into `out`.
function pose(style, state, seed, rest, side, out) {
    var across = sideways(side);
    var px = across ? state.lead : state.trail;
    var py = across ? state.trail : state.lead;
    var w = mix(seed.w, rest.w, px);
    var h = mix(seed.h, rest.h, py);
    out.x = mix(seed.x, rest.x, px) + state.off.l;
    out.y = mix(seed.y, rest.y, py) + state.off.t;
    out.w = Math.max(1, w + state.off.r - state.off.l);
    out.h = Math.max(1, h + state.off.b - state.off.t);
    out.open = clamp(state.lead, 0, 1);
    // Ends exactly on 0 and 1: hosts compare against both.
    var both = Math.min(state.lead, state.trail);
    // A drop is round from the start; a card popping out of a point scales its corner.
    out.corner = style.seed.kind === "point" ? Math.min(1, w / rest.w) : 1;
    // The content keeps its proportions inside whatever the card is, and its place in
    // the middle of it along the bar.
    out.contentScale = Math.max(0.01, Math.min(w / rest.w, h / rest.h));
    out.contentX = across ? 0 : (out.w - rest.w * out.contentScale) / 2;
    out.contentY = across ? (out.h - rest.h * out.contentScale) / 2 : 0;
    out.surfaceOpacity = style.surfaceFade ? phase(both, style.surfaceFade[0], style.surfaceFade[1]) : 1;
    out.contentOpacity = phase(both, style.contentFade[0], style.contentFade[1]);
    // What is left of the content the card held for the popup before this one.
    out.ghost = 1 - phase(state.reveal, 0, 0.8);
    if (!style.sections)
        out.contentOpacity *= state.reveal;
    // How much of the widget is still in the card: colour, corner and drawing.
    out.widgetColor = style.overWidget ? 1 - phase(both, 0, 0.7) : 0;
    out.widgetFace = style.overWidget ? 1 - phase(both, 0.2, 0.6) : 0;
    // The leading edge bulges with the speed and the flanks draw in behind it.
    var reach = Math.min(1, (across ? out.w : out.h) / 160) * style.stretch;
    out.bow = clamp(state.vLead * 1.3, -7, 12) * reach;
    out.pinch = clamp(state.vLead * 0.5, 0, 5) * reach;
    return out;
}

// Leaves the card where `from` is and lets it glide to the pose it has now.
function glideFrom(state, from, now) {
    var off = state.off, front = state.front;
    off.l += from.x - now.x;
    off.t += from.y - now.y;
    off.r += from.x + from.w - now.x - now.w;
    off.b += from.y + from.h - now.y - now.h;
    for (var k in off)
        state.aimOff[k] = off[k];
    var h = off.l + off.r, v = off.t + off.b;
    front.l = h > 1;
    front.r = h < -1;
    front.t = v > 1;
    front.b = v < -1;
    state.running = true;
}

// `state` becomes the card another popup has on screen: same openness, and the way
// from there to its own place, at the same speed, left for the springs.
// `other` and `mine` are {state, seed, rest}.
function takeOver(style, other, mine, side) {
    var state = mine.state;
    var live = pose(style, other.state, other.seed, other.rest, side, {});
    var speed = velocity(other.state, other.seed, other.rest, side);
    state.aim = other.state.aim;
    state.lead = other.state.lead;
    state.trail = other.state.trail;
    state.vLead = other.state.vLead;
    state.vTrail = other.state.vTrail;
    state.reveal = 0;
    glideFrom(state, live, pose(style, state, mine.seed, mine.rest, side, {}));
    var own = velocity(state, mine.seed, mine.rest, side);
    for (var k in state.vOff)
        state.vOff[k] = speed[k] - own[k];
}

// px/s of each edge, for the popup that takes the card over.
function velocity(state, seed, rest, side) {
    var across = sideways(side);
    var vx = across ? state.vLead : state.vTrail;
    var vy = across ? state.vTrail : state.vLead;
    return {
        l: (rest.x - seed.x) * vx + state.vOff.l, t: (rest.y - seed.y) * vy + state.vOff.t,
        r: (rest.x + rest.w - seed.x - seed.w) * vx + state.vOff.r, b: (rest.y + rest.h - seed.y - seed.h) * vy + state.vOff.b
    };
}

// ── Sections ────────────────────────────────────────────────────────────────

// How a section `p` of the way in looks: {opacity, scale, x, y}. `place` is how far
// down the body it sits.
function sectionPose(style, p, side, place, out) {
    var s = style ? style.sections : null;
    if (!s) {
        out.opacity = out.scale = 1;
        out.x = out.y = 0;
        return out;
    }
    // From the far side of the card, towards the bar.
    var away = (1 - p) * s.shift * (side === "top" || side === "left" ? 1 : -1);
    out.opacity = clamp(p / 0.6, 0, 1);
    out.scale = mix(s.fromScale, 1, p);
    out.x = sideways(side) ? away : 0;
    out.y = (sideways(side) ? 0 : away) - (1 - p) * s.fold * place;
    return out;
}
