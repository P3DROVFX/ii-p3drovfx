.pragma library
.import "lock_faces.js" as Faces

// Where the big-numeral lock styles put things, in the pixels of one screen. Pure numbers, so
// the lock, its preview and the Always On face place the same clock without sharing an item.
//
//   state: { typing, list, stand }
//     typing  a password is being typed, checked or was just refused
//     list    the notification list is open
//     stand   how the clock stands behind the wallpaper's subject (lock_subject.js), or null
//
// Every clock answers { unit, scale, stretch, x, y, width, height }: `unit` is the face's size
// at rest and only follows the screen, so `scale` and the position are all that animate.

// 1 at 1920 × 1080. `height` is the whole screen's, also while a touch keyboard takes a part.
function metrics(width, height) {
    const tall = width < height;
    const s = tall ? Math.min(width / 1080, height / 1700) : Math.min(width / 1920, height / 1080, 2);
    return { "tall": tall, "s": Math.max(0.58, s) };
}

function busy(state) {
    return !!(state.typing || state.list);
}

// ── Relógio ─────────────────────────────────────────────────────────────────
function clock(W, H, m, face, art, state) {
    const s = m.s;
    const tall = m.tall;
    const list = !!state.list;
    const typing = !list && !!state.typing;
    const line = Faces.isLine(face);
    const stand = line ? null : state.stand ?? null;
    const edge = stand?.side && !list && !typing && !tall ? stand : null;
    let unit, scale = 1, stretch = 0, height;

    if (line) {
        const digit = Math.min((tall ? H * 0.5 : H * 0.66) / 3.92, (tall ? W - 144 * s : W * 0.5) / 5.12);
        const rest = tall ? Math.min(H * 0.46, digit * 5) : digit * 3.92;
        height = list ? H * (tall ? 0.2 : 0.42) : typing ? H * (tall ? 0.3 : 0.4) : rest;
        unit = digit / 100;
        stretch = height / digit;
    } else {
        const fit = (room, wide) => Math.min(room / art.height, wide / art.width);
        unit = tall ? fit(H * 0.36, W - 144 * s) : fit(H * (stand ? 0.655 : 0.7), W * 0.66);
        if (list)
            scale = fit(H * (tall ? 0.36 : 0.7), tall ? W - 144 * s : W * 0.42) * (tall ? 0.56 : 0.86) / unit;
        else if (typing)
            scale = fit(H * (tall ? 0.36 : 0.7), tall ? W - 144 * s : W * 0.66) * 0.74 / unit;
        height = art.height * unit * scale;
    }

    const width = art.width * unit * scale;
    let centre = list && !tall ? W * 0.28 : W / 2;
    if (edge)
        centre = edge.side === "left" ? edge.x - width / 2 : edge.x + width / 2;
    const y = tall ? (list ? 300 * s : H * 0.165)
        : list ? (H - height) / 2 - 20 * s
        : typing ? H * 0.15
        : line ? H * 0.13
        : edge ? H * 0.165 : H * 0.105;
    return { "unit": unit, "scale": scale, "stretch": stretch, "x": centre - width / 2, "y": y, "width": width, "height": height };
}

// The clock in the middle of the screen, as tall as it is behind a subject: where a stand is
// looked for.
function clockStand(W, H, m, face, art) {
    const middle = clock(W, H, m, face, art, { "stand": { "side": "" } });
    return { "x": middle.x, "y": m.tall ? middle.y : H * 0.165, "width": middle.width, "height": middle.height };
}

function clockList(W, H, m, place) {
    const s = m.s;
    const top = m.tall ? place.y + place.height + 64 * s : H / 2 - 190 * s;
    return m.tall ? { "x": 72 * s, "y": top, "width": W - 144 * s }
        : { "x": W * 0.55, "y": top, "width": Math.min(680 * s, W * 0.39) };
}

// The password pill. `wide` leaves room for what the password is for.
function pill(W, H, m, typing, wide) {
    const s = m.s;
    const height = 84 * s;
    const width = typing ? Math.min(660 * s, W - 144 * s) : (wide ? 400 : 300) * s;
    return { "x": (W - width) / 2, "y": H - (m.tall ? 190 : 124) * s, "width": width, "height": height };
}

// Symbols in a pill: they close up first, then the oldest leave by the left.
function pillSymbols(place, m, count) {
    const s = m.s;
    const size = 42 * s;
    const room = place.width - place.height - 62 * s;
    const step = count > 1 ? Math.max(40 * s, Math.min(50 * s, (room - size) / (count - 1))) : 50 * s;
    return { "size": size, "step": step, "start": 32 * s + Math.min(0, room - size - (count - 1) * step) };
}

// ── Recorte ─────────────────────────────────────────────────────────────────
// One outline an hour: lobes and how deep they are.
var HOUR_SHAPES = [[12, 0.05], [9, 0.06], [6, 0.09], [8, 0.11], [4, 0.12], [7, 0.07],
    [5, 0.08], [10, 0.06], [4, 0.17], [12, 0.07], [8, 0.07], [6, 0.07]];

// [lobes, depth, star]: a key adds a lobe, a refused password is a star.
function outline(hour, typed, failed) {
    if (failed)
        return [14, 0, 1];
    if (typed > 0)
        return [Math.min(16, 4 + typed), Math.max(0.035, 0.1 - typed * 0.005), 0];
    return [...HOUR_SHAPES[hour % 12], 0];
}

function cutoutShape(W, H, m) {
    const s = m.s;
    const radius = m.tall ? Math.min(W * 0.41, H * 0.25) : Math.min(H * 0.42, W * 0.25);
    return { "radius": radius, "x": m.tall ? W / 2 : W - 110 * s - radius, "y": m.tall ? 170 * s + radius : H / 2 + 6 * s };
}

function onRing(shape, degrees, radius) {
    const t = degrees * Math.PI / 180;
    return { "x": shape.x + radius * Math.sin(t), "y": shape.y - radius * Math.cos(t) };
}

function cutoutClock(W, H, m, shape, face, art, list) {
    const s = m.s;
    const tall = m.tall;
    const margin = 104 * s;
    const column = tall ? W - 2 * margin : shape.x - shape.radius - 100 * s - margin;
    const listWidth = Math.min(640 * s, tall ? W - 2 * margin : shape.x - shape.radius - margin - 24 * s);
    const room = tall ? Math.min(430 * s, H - (shape.y + shape.radius + 190 * s) - 210 * s)
        // Over a touch keyboard the date below the clock needs its room too.
        : Math.min(H * 0.72, H - 262 * s);
    let unit, scale = 1, stretch = 0, height;
    if (Faces.isLine(face)) {
        const digit = Math.min(column, H * 0.8) / 5.12;
        const small = Math.min(listWidth, column) / 5.12;
        unit = digit / 100;
        scale = list ? small / digit : 1;
        height = list ? Math.min(small * 2.2, tall ? 300 * s : H * 0.27) : Math.min(room, digit * 5);
        stretch = height / (digit * scale);
    } else {
        unit = Math.min(room / art.height, column / art.width);
        scale = list ? (tall ? 0.62 : 0.42) : 1;
        height = art.height * unit * scale;
    }
    const width = art.width * unit * scale;
    // A narrow face steps towards the shape, and the date goes with it.
    const inset = tall || list ? 0 : Math.min((column - width) / 2, 110 * s);
    return {
        "unit": unit, "scale": scale, "stretch": stretch, "width": width, "height": height,
        "x": tall && !list ? (W - width) / 2 : margin + inset,
        "y": tall ? shape.y + shape.radius + (list ? 60 : 190) * s : list ? 116 * s : Math.max(104 * s, 104 * s + (room - height) / 2)
    };
}

function cutoutList(W, m, shape, place) {
    const s = m.s;
    const margin = 104 * s;
    return { "x": margin, "y": place.y + place.height + 52 * s,
        "width": Math.min(640 * s, m.tall ? W - 2 * margin : shape.x - shape.radius - margin - 24 * s) };
}

// The password's ring: it starts beside the button and goes round clockwise.
function ringSymbols(m, shape, count) {
    return { "size": 40 * m.s, "radius": shape.radius + 40 * m.s, "first": 189.5,
        "step": Math.min(5.6, count > 1 ? 340 / (count - 1) : 5.6) };
}

// How the wallpaper sits in the shape: { scale, x, y }, a move of the whole screen. The subject
// fills the shape and its head may leave through the top; `box` is its frame on the screen, and
// `picture` the picture's. Without a subject the picture's middle is what shows.
function cutoutPicture(shape, picture, box) {
    const R = shape.radius;
    const least = 2.04 * R / Math.min(picture.width, picture.height);
    const scale = Math.max(least, Math.min(1.6, box ? 2.06 * R / box.height : 0));
    const clamp = (v, lo, hi) => lo > hi ? (lo + hi) / 2 : Math.max(lo, Math.min(hi, v));
    const over = R * 1.02;
    const aimX = box ? box.x + box.width / 2 : picture.x + picture.width / 2;
    const wantX = shape.x - aimX * scale;
    const wantY = box ? shape.y + 0.86 * R - (box.y + box.height) * scale
        : shape.y - (picture.y + picture.height / 2) * scale;
    return {
        "scale": scale,
        "x": clamp(wantX, shape.x + over - (picture.x + picture.width) * scale, shape.x - over - picture.x * scale),
        "y": clamp(wantY, shape.y + over - (picture.y + picture.height) * scale, shape.y - over - picture.y * scale)
    };
}
