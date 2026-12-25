.pragma library
// The geometry of the app: shapes, curves, rings and the mosaic. Pure functions, no state.

const TAU = Math.PI * 2;
const N = 60;      // steps of a curve
const BARS = 30;   // capsules of a bar chart, two steps each

/// A circle with `n` soft petals, as an SVG path centred on 0,0 with a radius of 50.
function petals(n, depth, points) {
    const m = points || 120;
    let d = "";
    for (let i = 0; i < m; i++) {
        const t = i * TAU / m, q = 50 / (1 + depth) * (1 + depth * Math.cos(n * t));
        d += (i ? "L" : "M") + (q * Math.sin(t)).toFixed(1) + "," + (-q * Math.cos(t)).toFixed(1);
    }
    return d + "Z";
}

const SHAPES = {
    circle: petals(1, 0), cookie9: petals(9, .06), cookie12: petals(12, .045), flower: petals(8, .14),
    burst: petals(10, .085), clover: petals(4, .2), sunny: petals(12, .08), cookie7: petals(7, .07), cookie6: petals(6, .09)
};
const CYCLE = ["cookie9", "sunny", "clover", "cookie7", "flower", "cookie12", "cookie6", "burst"];

/// A B-spline through `N + 1` heights: it never makes a point. x goes 0..600, `y(k)` gives the height.
function spline(y, last = N) {
    const p = [];
    for (let k = -2; k <= last + 2; k++)
        p.push([k * 10, y(Math.max(0, Math.min(last, k)))]);
    const f = v => v.toFixed(1);
    let d = "";
    for (let i = 1; i < p.length - 2; i++) {
        const a = p[i - 1], b = p[i], c = p[i + 1], e = p[i + 2];
        if (i === 1)
            d = `M${f(b[0])},${f((a[1] + 4 * b[1] + c[1]) / 6)}`;
        d += `C${f((2 * b[0] + c[0]) / 3)},${f((2 * b[1] + c[1]) / 3)} ${f((b[0] + 2 * c[0]) / 3)},${f((b[1] + 2 * c[1]) / 3)} ${f(c[0])},${f((b[1] + 4 * c[1] + e[1]) / 6)}`;
    }
    return d;
}

/// The value the spline really draws at `x` (0..N).
function valueAt(v, x) {
    const g = k => v[Math.max(0, Math.min(v.length - 1, k))] || 0;
    const i = Math.floor(x), u = x - i, w = 1 - u;
    return (w * w * w * g(i - 1) + (3 * u * u * u - 6 * u * u + 4) * g(i) + (-3 * u * u * u + 3 * u * u + 3 * u + 1) * g(i + 1) + u * u * u * g(i + 2)) / 6;
}

/// Filled area in a 600x100 box, on the real scale.
function area(v, max) {
    return spline(k => 100 - Math.min(1, Math.max(0, (v[k] || 0) / max)) * 100, v.length - 1) + `L${v.length * 10},101L-10,101Z`;
}

/// One side of a mirrored chart in a 600x100 box, growing up or down from `centre`.
function half(v, max, up, centre) {
    const c = centre === undefined ? 50 : centre, z = up ? c - 1.5 : c + 1.5;
    return spline(k => {
        const f = Math.min(1, Math.max(0, (v[k] || 0) / max));
        return up ? z - f * (c - 3) : z + f * (97 - c);
    }, v.length - 1) + `L${v.length * 10},${z}L-10,${z}Z`;
}

/// A wavy progress ring centred on 0,0: `on` is the filled part, `track` the rest.
function ring(fraction, waves, radius, wobble) {
    const w = waves || 13, R = radius || 41, A = wobble === undefined ? 1.7 : wobble;
    const f = Math.max(.02, Math.min(.97, fraction || 0)), m = Math.max(6, Math.round(180 * f));
    let on = "";
    for (let i = 0; i <= m; i++) {
        const t = f * TAU * i / m, q = R + A * Math.sin(w * t);
        on += (i ? "L" : "M") + (q * Math.sin(t)).toFixed(2) + "," + (-q * Math.cos(t)).toFixed(2);
    }
    const a = f * TAU + .2, b = TAU - .2;
    const track = b > a ? `M${(R * Math.sin(a)).toFixed(2)},${(-R * Math.cos(a)).toFixed(2)}A${R},${R} 0 ${b - a > Math.PI ? 1 : 0} 1 ${(R * Math.sin(b)).toFixed(2)},${(-R * Math.cos(b)).toFixed(2)}` : "M0,0";
    return { on: on, track: track };
}

/// Splits a box between `items` ({v: weight, ...}, biggest first): adds x, y, w and h to each.
function mosaic(items, x, y, w, h) {
    const out = [];
    const cut = (it, x, y, w, h) => {
        if (it.length === 0)
            return;
        if (it.length === 1) {
            out.push(Object.assign({}, it[0], { x: x, y: y, w: w, h: h }));
            return;
        }
        const sum = it.reduce((a, b) => a + b.v, 0) || 1;
        let acc = 0, i = 0;
        while (i < it.length - 1 && (i === 0 || acc + it[i].v / 2 < sum / 2))
            acc += it[i++].v;
        const f = acc / sum;
        if (w >= h * 1.05) {
            cut(it.slice(0, i), x, y, w * f, h);
            cut(it.slice(i), x + w * f, y, w * (1 - f), h);
        } else {
            cut(it.slice(0, i), x, y, w, h * f);
            cut(it.slice(i), x, y + h * f, w, h * (1 - f));
        }
    };
    cut(items, x, y, w, h);
    return out;
}

/// Dynamic radius of a stacked list, as [topLeft, topRight, bottomRight, bottomLeft]: the selected
/// row is a pill, its neighbours round the side that touches it, the ends keep the outer radius.
function columnRadii(i, count, selected, height, outer) {
    const pill = Math.min(height / 2, 23), out = outer === undefined ? 23 : outer;
    const t = i === selected || (selected >= 0 && i - 1 === selected) ? pill : i === 0 ? out : 6;
    const b = i === selected || (selected >= 0 && i + 1 === selected) ? pill : i === count - 1 ? out : 6;
    return [t, t, b, b];
}
/// The same for a row of segments.
function rowRadii(i, count, selected) {
    const l = i === selected || (selected >= 0 && i - 1 === selected) || i === 0 ? 22 : 6;
    const r = i === selected || (selected >= 0 && i + 1 === selected) || i === count - 1 ? 22 : 6;
    return [l, r, r, l];
}
