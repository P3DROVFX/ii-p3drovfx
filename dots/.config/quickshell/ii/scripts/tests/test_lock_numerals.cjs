// The numeral lock styles (Relógio and Recorte): the faces, where they stand and the subject.
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');

const root = path.resolve(__dirname, '../..', 'modules/common/functions');
// A QML library as a function of what it imports.
function load(file, names, imports = {}) {
    const code = fs.readFileSync(path.join(root, file), 'utf8').replace(/^\.(pragma|import).*$/gm, '');
    return new Function(...Object.keys(imports), `${code};return {${names}}`)(...Object.values(imports));
}
const Glyphs = load('lock_face_glyphs.js', 'GLYPHS, SLIVERS');
const Faces = load('lock_faces.js', 'FACES, art, box, isFace, isLine, timeDigits, TALL_REST', { Glyphs });
const Layout = load('lock_layout.js', 'metrics, clock, clockStand, clockList, pill, pillSymbols, cutoutShape, cutoutClock, cutoutList', { Faces });
const Subject = load('lock_subject.js', 'IDENTITY, mul, move, grow, turn, invert, at, cover, stand');

// ── Every minute of the day has a drawing in every face, solid and thin ─────
for (const face of Faces.FACES) {
    for (let minute = 0; minute < 1440; minute++) {
        const time = String(Math.floor(minute / 60)).padStart(2, '0') + String(minute % 60).padStart(2, '0');
        for (const thin of [false, true]) {
            const art = Faces.art(face, time, { thin });
            assert.ok(art.width > 0 && art.height > 0, `${face} ${time}`);
            assert.equal(art.digits.length, 4);
            assert.deepEqual(art.digits.map(d => d.ch).join(''), time);
            for (const digit of art.digits) {
                assert.ok(digit.strokes.length > 0 && digit.strokes.every(s => s.d && !/NaN|undefined|Infinity/.test(s.d)), `${face} ${time}`);
                assert.ok(Number.isFinite(digit.x) && Number.isFinite(digit.y));
            }
        }
    }
}
// A face that isn't one (an old or hand-written config) still tells the time.
assert.deepEqual(Faces.art('nope', '1234', {}), Faces.art('bloco', '1234', {}));
assert.equal(Faces.isFace('nope'), false);

// ── The time is always in the digits the faces have, whatever the locale ─────
const when = (h, m) => new Date(2027, 0, 2, h, m);
assert.deepEqual([[0, 5], [9, 30], [12, 0], [23, 54]].map(t => Faces.timeDigits(when(...t), false)), ['0005', '0930', '1200', '2354']);
assert.deepEqual([[0, 5], [9, 30], [12, 0], [23, 54]].map(t => Faces.timeDigits(when(...t), true)), ['1205', '0930', '1200', '1154']);
for (const file of ['ii/lock/LockStyle.qml', 'ii/oledSaver/AodLockClock.qml']) {
    const source = fs.readFileSync(path.resolve(root, '../..', file), 'utf8');
    assert.match(source, /property string time: LockFaces\.timeDigits\(/, file);
    assert.doesNotMatch(source, /DateTime\.(hours|minutes)\b/, file);
}

// ── The clock never leaves the screen nor covers what it shares it with ─────
const SCREENS = [[1920, 1080], [1366, 768], [1280, 800], [2560, 1440], [3440, 1440], [3840, 2160], [1080, 1920], [1200, 1920]];
const inside = (r, W, H, what) => assert.ok(r.x >= -1 && r.y >= -1 && r.x + r.width <= W + 1 && r.y + r.height <= H + 1, `${what}: ${JSON.stringify(r)}`);
for (const [W, full] of SCREENS) {
    const m = Layout.metrics(W, full);
    // The second height is the screen over a touch keyboard.
    for (const H of [full, Math.round(full * (m.tall ? 0.75 : 0.66))]) {
        for (const face of Faces.FACES) {
            for (const time of ['0000', '1111', '1047', '2354']) {
                const art = Faces.art(face, time, {});
                const what = `${W}x${H} ${face} ${time}`;
                for (const state of [{}, { typing: true }, { list: true }]) {
                    const clock = Layout.clock(W, H, m, face, art, state);
                    inside(clock, W, H, what);
                    const pill = Layout.pill(W, H, m, !!state.typing, true);
                    inside(pill, W, H, `${what} pill`);
                    if (!state.list)
                        assert.ok(clock.y + clock.height <= pill.y, `${what} covers the password (${JSON.stringify(state)})`);
                }
                const shape = Layout.cutoutShape(W, H, m);
                for (const list of [false, true]) {
                    const clock = Layout.cutoutClock(W, H, m, shape, face, art, list);
                    inside(clock, W, H, `${what} cutout`);
                    assert.ok(m.tall ? clock.y >= shape.y + shape.radius : clock.x + clock.width <= shape.x - shape.radius, `${what} covers the shape`);
                }
            }
        }
        for (const count of [1, 8, 30, 200]) {
            const pill = Layout.pill(W, H, m, true, false);
            const row = Layout.pillSymbols(pill, m, count);
            assert.ok(row.start + (count - 1) * row.step + row.size <= pill.width - pill.height, `${count} symbols reach the button`);
        }
    }
}

// ── The maps and the place behind the subject ───────────────────────────────
const map = Subject.mul(Subject.mul(Subject.move(30, -12), Subject.turn(20, 400, 300)), Subject.cover(4000, 3000, 1920, 1080));
Subject.mul(map, Subject.invert(map)).forEach((v, i) => assert.ok(Math.abs(v - Subject.IDENTITY[i]) < 1e-9));

const W = 1920, H = 1080, m = Layout.metrics(W, H);
const profile = solid => ({ columns: 64, rows: 36, alpha: Array.from({ length: 64 * 36 }, (_, i) => solid(i % 64, Math.floor(i / 64)) ? 1 : 0) });
const toCutout = Subject.invert(Subject.grow(W, H, 0, 0));
const rect = Layout.clockStand(W, H, m, 'bloco', Faces.art('bloco', '1934', {}));
const standing = solid => Subject.stand(profile(solid), toCutout, rect, W, 72);
assert.equal(Subject.stand(null, toCutout, rect, W, 72), null);
assert.equal(standing(() => false), null, 'nothing to stand behind');
assert.equal(standing(() => true), null, 'a picture that is all subject would hide the clock');
assert.equal(standing((x, y) => x >= 28 && x < 36 && y > 8)?.side ?? 'none', 'left', 'a tall subject in the middle: step aside');

// ── A bound file's inline components cannot be built from another file ──────
// Qt only says so in the log, and not even there inside a Behavior: the motion just jumps.
const lockDir = path.resolve(root, '../..', 'ii/lock');
const sources = Object.fromEntries(fs.readdirSync(lockDir).filter(f => f.endsWith('.qml'))
    .map(f => [f.slice(0, -4), fs.readFileSync(path.join(lockDir, f), 'utf8')]));
for (const [name, source] of Object.entries(sources)) {
    for (const [, owner, type] of source.matchAll(/\b(Lock\w+)\.([A-Z]\w*)\s*\{/g)) {
        if (owner !== name && sources[owner]?.includes(`component ${type}:`))
            assert.doesNotMatch(sources[owner], /^pragma ComponentBehavior: Bound/m, `${name} builds ${owner}.${type}`);
    }
}

// ── A number as a Repeater's model rebuilds every item when it changes ──────
// Each key made all the characters of the password again, and they flickered.
for (const name of ['LockClockStyle', 'LockCutoutStyle', 'LockInbox'])
    assert.doesNotMatch(sources[name], /^\s*model: root\./m, name);

console.log('lock numerals: ok');
