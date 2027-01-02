.pragma library
.import "lock_face_glyphs.js" as Glyphs

// The lock clock's faces. Every face answers with the same drawing list, in its own units, so
// one component (LockClockFace.qml) paints them all and a new face is one more case here.
//
//   art(face, "2354", { thin, stretch }) → { width, height, digits }
//   digit → { ch, minutes, x, y, width, height, strokes, covers }
//   stroke → { d, tone, width, fill, cap, join }
//
// `tone` says which ink paints a stroke:
//   "main"  the hours' or the minutes' ink, whichever the digit belongs to
//   "first" / "second" / "soft"  Trilho's two lanes and its pale third tone
//   "gap"   nothing: it cuts what was painted before it, down to the wallpaper
// Strokes are painted in order, digits too.

var FACES = ["bloco", "trilho", "esticado", "redondo", "serifa"];

function isFace(face) {
    return FACES.indexOf(face) !== -1;
}

// Esticado alone stands in one line and can give up height.
function isLine(face) {
    return face === "esticado";
}

// The time a face draws, "0930". Always 0-9, the only digits with a drawing: a locale's own
// (Arabic, Persian, Bengali) have none.
function timeDigits(date, twelveHour) {
    const hours = twelveHour ? date.getHours() % 12 || 12 : date.getHours();
    return String(hours).padStart(2, "0") + String(date.getMinutes()).padStart(2, "0");
}

function round2(v) {
    return Math.round(v * 100) / 100;
}

// ── Trilho ──────────────────────────────────────────────────────────────────
// A digit is a 27 wide stroke split lengthwise into two lanes that trade tones at the seams.
// Moves along the centre line: [length, left, right] or [radius, degrees, left, right], a
// positive turn going right. Tones: A first, B second, C soft.
var RAIL_WIDTH = 100;
var RAIL_HEIGHT = 186.5;
var RAIL_STROKE = 27;

function lanes(x, y, degrees, moves, map) {
    const quarter = RAIL_STROKE / 4;
    const out = [];
    const current = [null, null];
    const point = (px, py) => {
        const at = map ? map.at(px, py) : [px, py];
        return round2(at[0]) + "," + round2(at[1]);
    };
    const flipped = !!(map && map.flipped);
    let angle = degrees * Math.PI / 180;

    for (const move of moves) {
        const arc = move.length === 4;
        const tones = arc ? [move[2], move[3]] : [move[1], move[2]];
        const from = [x, y, angle];
        let turn = 1;
        if (arc) {
            const sweep = move[1] * Math.PI / 180;
            turn = sweep > 0 ? 1 : -1;
            const cx = x - Math.sin(angle) * move[0] * turn;
            const cy = y + Math.cos(angle) * move[0] * turn;
            angle += sweep;
            x = cx + Math.sin(angle) * move[0] * turn;
            y = cy - Math.cos(angle) * move[0] * turn;
        } else {
            x += Math.cos(angle) * move[0];
            y += Math.sin(angle) * move[0];
        }
        for (let i = 0; i < 2; i++) {
            const offset = quarter * (i === 0 ? 1 : -1);
            const a = [from[0] + Math.sin(from[2]) * offset, from[1] - Math.cos(from[2]) * offset];
            const b = [x + Math.sin(angle) * offset, y - Math.cos(angle) * offset];
            if (!current[i] || current[i].tone !== tones[i]) {
                // An opaque lane starts a hair early, over the one before: no seam shows.
                const back = current[i] && tones[i] !== "C" ? 0.35 : 0;
                current[i] = {
                    "tone": tones[i],
                    "d": "M" + point(a[0] - Math.cos(from[2]) * back, a[1] - Math.sin(from[2]) * back)
                        + (back ? "L" + point(a[0], a[1]) : "")
                };
                out.push(current[i]);
            }
            if (arc) {
                const radius = round2(move[0] + offset * turn);
                const clockwise = (turn > 0) !== flipped ? 1 : 0;
                current[i].d += "A" + radius + "," + radius + " 0 0 " + clockwise + " " + point(b[0], b[1]);
            } else {
                current[i].d += "L" + point(b[0], b[1]);
            }
        }
    }
    return out;
}

// 6 is 9 turned round, 5 is 2 upside down.
function railDigit(ch) {
    const H = RAIL_HEIGHT;
    const r = 36.5;
    const a = RAIL_STROKE / 2;
    const turned = { "at": (x, y) => [RAIL_WIDTH - x, H - y], "flipped": false };
    const upsideDown = { "at": (x, y) => [x, H - y], "flipped": true };
    const two = map => lanes(a, 50, -90, [[r, 45, "A", "C"], [r, 135, "A", "B"], [r, 50, "B", "B"], [r, 40, "B", "A"],
            [r, -90, "B", "A"], [13, "B", "A"], [23.5, "B", "C"]], map)
        .concat(lanes(0, H - a, 0, [[50, "A", "B"], [50, "B", "A"]], map));
    const nine = map => lanes(86.5, 50, 90, [[86.5, "B", "A"], [r, 20, "B", "A"], [r, 20, "B", "B"], [r, 100, "A", "B"],
            [r, 15, "B", "B"], [r, 25, "B", "A"]], map)
        .concat(lanes(a, 50, -90, [[r, 180, "A", "C"], [r, 180, "B", "A"]], map));

    switch (ch) {
    case "0":
        return lanes(a, 136.5, -90, [[86.5, "A", "C"], [r, 180, "A", "C"], [86.5, "C", "A"], [r, 180, "B", "A"]]);
    case "1":
        return lanes(0, r, 0, [[r, -90, "B", "A"]])
            .concat(lanes(50, 0, 90, [[56, "A", "B"], [70, "A", "C"], [60.5, "B", "A"]]));
    case "2":
        return two();
    case "3":
        return lanes(a, 50, -90, [[r, 45, "A", "C"], [r, 135, "A", "B"], [r, 60, "B", "B"], [r, 30, "B", "A"], [9, "B", "A"]])
            .concat(lanes(41, 100, 0, [[9, "A", "B"], [r, 50, "A", "B"], [r, 130, "B", "A"], [r, 45, "A", "B"], [r, 45, "A", "C"]]));
    case "4":
        return lanes(42.3, 0, 90, [[84, 25, "B", "A"], [41.5, "A", "B"], [r, -115, "A", "B"], [23, "A", "B"]])
            .concat(lanes(86.5, 60, 90, [[51.5, "A", "B"], [27, "B", "A"], [48, "A", "C"]]));
    case "5":
        return two(upsideDown);
    case "6":
        return nine(turned);
    case "7":
        return lanes(0, a, 0, [[50, "A", "B"], [50, "B", "A"]])
            .concat(lanes(86.5, 27, 90, [[14, "B", "C"], [84, 42, "B", "A"], [84, -42, "A", "B"],
                [H - 27 - 14 - 168 * Math.sin(42 * Math.PI / 180), "A", "C"]]));
    case "8":
        return lanes(a, 50, -90, [[r, 180, "A", "C"], [r, 180, "B", "A"]])
            .concat(lanes(a, 136.5, -90, [[r, 180, "A", "C"], [r, 180, "B", "A"]]));
    default:
        return nine();
    }
}

// The pieces of one tone, joined: three strokes paint any digit, the pale one first.
function railStrokes(ch, thin) {
    const pieces = railDigit(ch);
    const joined = (tone, name, width) => ({
        "d": pieces.filter(piece => piece.tone === tone).map(piece => piece.d).join(""),
        "tone": name,
        "width": thin ? 1.7 : width,
        "cap": "flat",
        "join": "round"
    });
    return [joined("C", "soft", 13.5), joined("A", "first", 13.9), joined("B", "second", 13.9)];
}

// ── Esticado ────────────────────────────────────────────────────────────────
// Width and stroke stay, the height is whatever there is.
function tallDigit(ch, w, h, stroke) {
    const a = stroke / 2;
    const b = w - stroke / 2;
    const y = stroke / 2;
    const z = h - stroke / 2;
    const B = b - a;
    const H = z - y;
    const R = B / 2;
    const m = a + R;
    const c = stroke * 0.28;
    const ease = Math.max(0, Math.min(1, (h / w - 1.7) / 1.3));
    const path = parts => parts.map(v => typeof v === "number" ? round2(v) : v).join(" ");
    const arc = (x, yy, sweep = 1) => ["A", R, R, 0, 0, sweep, x, yy];
    const topLeft = y + R + H * 0.09 * ease;
    const bottomLeft = z - R - H * 0.09 * ease;
    const mid = y + H * 0.47;
    const top = ["M", a, topLeft, "L", a, y + R, ...arc(b, y + R)];
    const end = [...arc(a, z - R), "L", a, bottomLeft];

    switch (ch) {
    case "0":
        return path(["M", a, y + R, ...arc(b, y + R), "L", b, z - R, ...arc(a, z - R), "Z"]);
    case "1":
        return path(["M", a, y + B * 0.78, "L", b - c, y + c * 0.5, "Q", b, y, b, y + c * 1.3, "L", b, z]);
    case "2": {
        const C = [b, y + Math.max(R * 1.35, H * 0.30)];
        const E = [a + B * 0.01, z - c * 1.1];
        const D = [C[0] + (E[0] - C[0]) * 0.17, C[1] + (E[1] - C[1]) * 0.17];
        return path([...top, "L", b, Math.max(y + R, C[1] - H * 0.17), "Q", ...C, ...D, "L", ...E,
            "Q", a - c * 0.1, z, a + c, z, "L", b, z]);
    }
    case "3":
        return path([...top, "L", b, Math.max(y + R, mid - R), ...arc(m, mid), "L", m - B * 0.16, mid, "L", m, mid,
            ...arc(b, mid + R), "L", b, z - R, ...end]);
    case "4": {
        const q = y + H * 0.74;
        const x = b - B * 0.14;
        return path(["M", x - B * 0.18, y, "L", a + c * 0.1, q - c, "Q", a - c * 0.1, q, a + c, q, "L", b, q,
            "M", x, q - H * 0.24, "L", x, z]);
    }
    case "5": {
        const k = y + Math.max(R * 1.75, H * 0.47);
        return path(["M", b - B * 0.04, y, "L", a + c, y, "Q", a, y, a, y + c, "L", a, k - R * 0.5,
            "C", a + R * 0.12, k - R * 0.86, m - R * 0.34, k - R, m, k - R, ...arc(b, k), "L", b, Math.max(k, z - R), ...end]);
    }
    case "6":
        return path(["M", b, topLeft, "L", b, y + R, ...arc(a, y + R, 0), "L", a, z - R, ...arc(b, z - R, 0),
            "L", b, mid + R * 0.9, ...arc(a, mid + R * 0.9, 0)]);
    case "7":
        return path(["M", a, y, "L", b - c, y, "Q", b, y, b - c * 0.12, y + c, "L", a + B * 0.2, z]);
    case "8":
        return path(["M", m, mid, ...arc(a, mid - R), "L", a, y + R, ...arc(b, y + R), "L", b, mid - R, ...arc(m, mid),
            ...arc(b, mid + R), "L", b, z - R, ...arc(a, z - R), "L", a, mid + R, ...arc(m, mid), "Z"]);
    default:
        return path(["M", a, bottomLeft, "L", a, z - R, ...arc(b, z - R, 0), "L", b, y + R, ...arc(a, y + R, 0),
            "L", a, z - mid + y - R * 0.9, ...arc(b, z - mid + y - R * 0.9, 0)]);
    }
}

// ── The five faces ──────────────────────────────────────────────────────────
var TALL_REST = 3.92; // Esticado's height over a digit's width when nothing asks for room

function tallArt(digits, options) {
    const stretch = options.stretch > 0 ? options.stretch : TALL_REST;
    const height = Math.max(150, stretch * 100);
    let x = 0;
    const list = digits.map((ch, i) => {
        const width = ch === "1" ? 62 : 100;
        const digit = {
            "ch": ch, "minutes": i > 1, "x": x, "y": 0, "width": width, "height": height, "covers": [],
            "strokes": [{ "d": tallDigit(ch, width, height, 25), "tone": "main", "width": options.thin ? 3.4 : 25, "cap": "round", "join": "round" }]
        };
        x += width + (i === 1 ? 62 : 25);
        return digit;
    });
    return { "width": x - 25, "height": height, "digits": list };
}

function railArt(digits, options) {
    const gapX = 7;
    const gapY = 10;
    const list = digits.map((ch, i) => ({
        "ch": ch,
        "minutes": i > 1,
        // A 1 is narrow: it stands against its neighbour.
        "x": (i % 2) * (RAIL_WIDTH + gapX) + (ch === "1" && i % 2 === 0 ? RAIL_WIDTH - 63.5 : 0),
        "y": i > 1 ? RAIL_HEIGHT + gapY : 0,
        "width": ch === "1" ? 63.5 : RAIL_WIDTH,
        "height": RAIL_HEIGHT,
        "strokes": railStrokes(ch, options.thin),
        "covers": []
    }));
    return { "width": 2 * RAIL_WIDTH + gapX, "height": 2 * RAIL_HEIGHT + gapY, "digits": list };
}

// Bloco: each digit is cut by the outline of the ones in front of it, 38 units away.
var BLOCK_GAP = 38;

function glyphArt(face, digits, options) {
    const block = face === "bloco";
    const set = Glyphs.GLYPHS[!block && options.thin ? face + "A" : face];
    const spacing = { "bloco": [-150, -95], "redondo": [70, 130], "serifa": [-40, 40] }[face];
    const column = block ? 0 : Math.max(...Glyphs.GLYPHS[face].map(glyph => glyph.w));
    const width = block ? 1680 : 2 * column + spacing[0];
    const gap = options.gap > 0 ? options.gap : BLOCK_GAP;
    const slivers = block ? (Glyphs.SLIVERS[options.thin ? "outline" : "solid"][digits.join("")] ?? []) : [];

    const list = digits.map((ch, i) => {
        const glyph = set[+ch];
        const row = i > 1 ? 1 : 0;
        const pair = [set[+digits[row * 2]], set[+digits[row * 2 + 1]]];
        let x;
        if (block) {
            const overlap = digits[row * 2] === "1" || digits[row * 2 + 1] === "1" ? -85 : spacing[0];
            x = (width - pair[0].w - pair[1].w - overlap) / 2 + (i % 2 ? pair[0].w + overlap : 0);
        } else {
            x = (i % 2) * (column + spacing[0]) + (column - glyph.w) / 2;
        }
        const strokes = [];
        if (block && i > 0)
            strokes.push({ "d": glyph.d, "tone": "gap", "width": 2 * gap, "fill": true, "cap": "flat", "join": "miter" });
        strokes.push(block && options.thin
            ? { "d": glyph.d, "tone": "main", "width": 14, "cap": "flat", "join": "miter" }
            : { "d": glyph.d, "tone": "main", "width": 0, "fill": true, "cap": "flat", "join": "miter" });
        const y = row * (1000 + spacing[1]);
        return {
            "ch": ch, "minutes": i > 1, "x": Math.round(x), "y": y, "width": glyph.w, "height": 1000,
            "strokes": strokes,
            // Measured on the whole clock, painted inside the digit.
            "covers": slivers.filter(s => s[0] === i)
                .map(s => ({ "x": s[1] - Math.round(x), "y": s[2] - y, "width": s[3], "height": s[4] }))
        };
    });
    return { "width": width, "height": 2000 + spacing[1], "digits": list };
}

function art(face, time, options) {
    const given = options ?? {};
    const digits = String(time).padStart(4, "0").split("").slice(0, 4);
    if (face === "esticado")
        return tallArt(digits, given);
    if (face === "trilho")
        return railArt(digits, given);
    return glyphArt(isFace(face) ? face : "bloco", digits, given);
}

// The box a face takes, whatever the time: what a layout needs before it draws.
function box(face, stretch) {
    if (face === "esticado")
        return { "width": 4 * 100 + 2 * 25 + 62, "height": Math.max(150, (stretch > 0 ? stretch : TALL_REST) * 100) };
    const drawn = art(face, "0000", {});
    return { "width": drawn.width, "height": drawn.height };
}
