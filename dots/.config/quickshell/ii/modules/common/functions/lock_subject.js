.pragma library

// Where the wallpaper and its subject (services/DepthEffect.qml) are on a screen, for the lock
// styles that draw with them. Maps are affine, [a, b, c, d, e, f]:
//   x' = a·x + c·y + e,  y' = b·x + d·y + f

var IDENTITY = [1, 0, 0, 1, 0, 0];

// m after n.
function mul(m, n) {
    return [m[0] * n[0] + m[2] * n[1], m[1] * n[0] + m[3] * n[1],
        m[0] * n[2] + m[2] * n[3], m[1] * n[2] + m[3] * n[3],
        m[0] * n[4] + m[2] * n[5] + m[4], m[1] * n[4] + m[3] * n[5] + m[5]];
}

function move(x, y) {
    return [1, 0, 0, 1, x, y];
}

function grow(sx, sy, cx, cy) {
    return [sx, 0, 0, sy, (cx ?? 0) * (1 - sx), (cy ?? 0) * (1 - sy)];
}

function turn(degrees, cx, cy) {
    const t = degrees * Math.PI / 180;
    const c = Math.cos(t);
    const s = Math.sin(t);
    return mul(move(cx, cy), mul([c, s, -s, c, 0, 0], move(-cx, -cy)));
}

function invert(m) {
    const det = m[0] * m[3] - m[1] * m[2];
    if (!det)
        return IDENTITY;
    return [m[3] / det, -m[1] / det, -m[2] / det, m[0] / det,
        (m[2] * m[5] - m[3] * m[4]) / det, (m[1] * m[4] - m[0] * m[5]) / det];
}

function at(m, x, y) {
    return { "x": m[0] * x + m[2] * y + m[4], "y": m[1] * x + m[3] * y + m[5] };
}

// The upright frame of a mapped rectangle.
function frame(m, x, y, width, height) {
    const corners = [at(m, x, y), at(m, x + width, y), at(m, x, y + height), at(m, x + width, y + height)];
    const xs = corners.map(p => p.x);
    const ys = corners.map(p => p.y);
    const left = Math.min(...xs);
    const top = Math.min(...ys);
    return { "x": left, "y": top, "width": Math.max(...xs) - left, "height": Math.max(...ys) - top };
}

// A picture of pw × ph, cover-fit in a w × h box: texture coordinates to the box.
function cover(pw, ph, w, h) {
    const k = Math.max(w / Math.max(1, pw), h / Math.max(1, ph));
    return [pw * k, 0, 0, ph * k, (w - pw * k) / 2, (h - ph * k) / 2];
}

// ── What the subject covers ─────────────────────────────────────────────────
// `profile` is the cutout's alpha on a coarse grid, { columns, rows, alpha: 0…1 by rows }, and
// `toCutout` takes the screen to the cutout's texture coordinates.
function covered(profile, toCutout, rect) {
    const steps = 12;
    let sum = 0;
    for (let j = 0; j < steps; j++) {
        for (let i = 0; i < steps; i++) {
            const p = at(toCutout, rect.x + rect.width * (i + 0.5) / steps, rect.y + rect.height * (j + 0.5) / steps);
            if (p.x < 0 || p.y < 0 || p.x >= 1 || p.y >= 1)
                continue;
            sum += profile.alpha[Math.floor(p.y * profile.rows) * profile.columns + Math.floor(p.x * profile.columns)] ?? 0;
        }
    }
    return sum / (steps * steps);
}

// No number is given up to the picture: a digit may lose this much of its box.
var MOST_COVERED = 0.25;
var LEAST_COVERED = 0.005;

function readable(profile, toCutout, rect) {
    let any = 0;
    for (let row = 0; row < 2; row++) {
        for (let column = 0; column < 2; column++) {
            const share = covered(profile, toCutout, {
                "x": rect.x + column * rect.width / 2, "y": rect.y + row * rect.height / 2,
                "width": rect.width / 2, "height": rect.height / 2
            });
            if (share > MOST_COVERED)
                return false;
            any = Math.max(any, share);
        }
    }
    return any > LEAST_COVERED;
}

// How a two by two clock stands behind the subject: { side, x } for the edge it goes behind (x is
// where that edge of the clock lands), { side: "" } to stay in the middle, or null when every
// place would hide a number. `rect` is the clock in the middle, `width` and `margin` the screen's.
function stand(profile, toCutout, rect, width, margin) {
    if (!profile)
        return null;
    const middle = rect.x + rect.width / 2;
    const depth = 0.11 * rect.width; // 22 % of a digit
    const columns = 96;
    // The subject's columns on the screen, in the clock's rows.
    const solid = [];
    for (let i = 0; i < columns; i++) {
        solid.push(covered(profile, toCutout, {
            "x": width * i / columns, "y": rect.y, "width": width / columns, "height": rect.height
        }) > 0.3);
    }
    const first = solid.indexOf(true);
    const last = solid.lastIndexOf(true);
    const places = [];
    if (first > 0) {
        const x = width * first / columns + depth;
        places.push({ "side": "left", "x": x, "left": x - rect.width });
    }
    if (last !== -1 && last < columns - 1) {
        const x = width * (last + 1) / columns - depth;
        places.push({ "side": "right", "x": x, "left": x });
    }
    const good = places.filter(p => p.left >= margin && p.left + rect.width <= width - margin
            && readable(profile, toCutout, { "x": p.left, "y": rect.y, "width": rect.width, "height": rect.height }))
        .sort((a, b) => Math.abs(a.left + rect.width / 2 - middle) - Math.abs(b.left + rect.width / 2 - middle));
    if (good.length > 0)
        return { "side": good[0].side, "x": good[0].x };
    return readable(profile, toCutout, rect) ? { "side": "", "x": middle } : null;
}
