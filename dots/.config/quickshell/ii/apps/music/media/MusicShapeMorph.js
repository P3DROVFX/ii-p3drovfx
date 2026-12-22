.pragma library
.import "../../modules/common/widgets/shapes/material-shapes.js" as MaterialShapes
.import "../../modules/common/widgets/shapes/shapes/rounded-polygon.js" as RoundedPolygon
.import "../../modules/common/widgets/shapes/shapes/corner-rounding.js" as CornerRounding

// Outlines as distances from the centre, one per angle. The shell's Morph pairs corners, and a
// square has 4 to a cookie's 9: halfway the outline was lopsided. By angle, every lobe grows
// out of the edge at the same time. Kept per shape: every cover shares them.
var STEPS = 240;
var _rays = [];
for (let i = 0; i < STEPS; i++)
    _rays.push([Math.cos(i / STEPS * 2 * Math.PI), Math.sin(i / STEPS * 2 * Math.PI)]);
var _squares = {};
var _shapes = {};

function _outline(polygon) {
    const pts = [];
    for (const c of polygon.cubics) {
        const p = c.points;
        for (let k = 0; k < 24; k++) {
            const t = k / 24, u = 1 - t;
            const b0 = u * u * u, b1 = 3 * u * u * t, b2 = 3 * u * t * t, b3 = t * t * t;
            const x = b0 * p[0] + b1 * p[2] + b2 * p[4] + b3 * p[6] - 0.5;
            const y = b0 * p[1] + b1 * p[3] + b2 * p[5] + b3 * p[7] - 0.5;
            const a = Math.atan2(y, x);
            pts.push([a < 0 ? a + 2 * Math.PI : a, Math.hypot(x, y)]);
        }
    }
    pts.sort((a, b) => a[0] - b[0]);
    const n = pts.length, out = [];
    let j = 0;
    for (let i = 0; i < STEPS; i++) {
        const at = i / STEPS * 2 * Math.PI;
        while (j < n && pts[j][0] < at) j++;
        const hi = j < n ? pts[j] : [pts[0][0] + 2 * Math.PI, pts[0][1]];
        const lo = j > 0 ? pts[j - 1] : [pts[n - 1][0] - 2 * Math.PI, pts[n - 1][1]];
        const span = hi[0] - lo[0];
        out.push(span > 1e-9 ? lo[1] + (hi[1] - lo[1]) * (at - lo[0]) / span : hi[1]);
    }
    return out;
}

// A square of side 1 with corners of `ratio` (steps of 1/200).
function square(ratio) {
    const step = Math.max(0, Math.min(100, Math.round(ratio * 200)));
    if (!_squares[step])
        _squares[step] = _outline(RoundedPolygon.RoundedPolygon.rectangle(1, 1, new CornerRounding.CornerRounding(step / 200), null, 0.5, 0.5));
    return _squares[step];
}

// The MaterialShape called `name`.
function shape(name) {
    if (!_shapes[name])
        _shapes[name] = _outline((MaterialShapes["get" + name] || MaterialShapes.getCookie9Sided)());
    return _shapes[name];
}

// Fills the outline `t` of the way from `a` to `b` in a box of `size`.
function fill(ctx, a, b, t, size) {
    ctx.beginPath();
    for (let i = 0; i < STEPS; i++) {
        const r = (a[i] + (b[i] - a[i]) * t) * size;
        const x = size / 2 + r * _rays[i][0], y = size / 2 + r * _rays[i][1];
        if (i) ctx.lineTo(x, y); else ctx.moveTo(x, y);
    }
    ctx.closePath();
    ctx.fill();
}
