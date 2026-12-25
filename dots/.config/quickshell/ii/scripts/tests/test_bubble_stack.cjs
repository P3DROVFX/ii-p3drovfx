// Run with node scripts/tests/test_bubble_stack.cjs
//
// Contract for the stacked bubbles' pure parts: who sits where (StackOrder.js) and the
// liquid that moves them (LiquidSim.js).
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const assert = require('node:assert/strict');

// Values from the vm carry its realm's prototypes: compare by value.
const same = (actual, expected, message) =>
    assert.equal(JSON.stringify(actual), JSON.stringify(expected), message);

const folder = path.resolve(__dirname, '../../modules/ii/dynamicIsland/bubble/stacked');
function load(file) {
    const context = vm.createContext({ Math, Number, JSON });
    vm.runInContext(fs.readFileSync(path.join(folder, file), 'utf8').replace(/^\.pragma library\s*/, ''), context);
    return context;
}
const O = load('StackOrder.js');
const L = load('LiquidSim.js');
const ELIGIBLE = ['shelf', 'media', 'ai', 'recording', 'privacy', 'timer', 'mode', 'update', 'progress'];

const tests = {
    'what counts goes right, by urgency, and glyphs go left'() {
        const order = O.arrange(O.emptyOrder(), ['media', 'update', 'timer', 'ai', 'recording'], ELIGIBLE, {});
        same(order, { right: ['recording', 'timer', 'media'], left: ['ai', 'update'] });
    },
    'an event and a game count too; charging and a copy do not'() {
        const eligible = ELIGIBLE.concat(['event', 'sports', 'clipboard', 'charging']);
        const order = O.arrange(O.emptyOrder(), ['media', 'sports', 'charging', 'event', 'clipboard', 'timer'], eligible, {});
        same(order, { right: ['timer', 'event', 'sports', 'media'], left: ['clipboard', 'charging'] });
    },
    'an arrival takes the front, unless the front was chosen'() {
        const before = { right: ['media'], left: ['ai', 'update'] };
        same(O.arrange(before, ['media', 'ai', 'update', 'mode'], ELIGIBLE, {}).left, ['mode', 'ai', 'update']);
        same(O.arrange(before, ['media', 'ai', 'update', 'mode'], ELIGIBLE, { left: 'ai' }).left, ['ai', 'mode', 'update']);
    },
    'a leaver closes the pile without reordering it'() {
        same(O.arrange({ right: [], left: ['a', 'b', 'c'] }, ['a', 'c'], ['a', 'b', 'c'], {}).left, ['a', 'c']);
    },
    'a stale choice holds nothing'() {
        same(O.arrange({ right: [], left: ['ai'] }, ['ai', 'mode'], ELIGIBLE, { left: 'update' }).left, ['mode', 'ai']);
    },
    'focus and cycle keep every bubble'() {
        same(O.focus(['a', 'b', 'c'], 'c'), ['c', 'a', 'b']);
        same(O.focus(['a', 'b'], 'x'), ['a', 'b']);
        same(O.cycle(['a', 'b', 'c'], 1), ['b', 'c', 'a']);
        same(O.cycle(O.cycle(['a', 'b', 'c'], 1), -1), ['a', 'b', 'c']);
    },
    'the counter stands for the ones that do not fit'() {
        same(O.visible(['a', 'b', 'c', 'd'], 4), { ids: ['a', 'b', 'c', 'd'], hidden: 0 });
        same(O.visible(['a', 'b', 'c', 'd', 'e'], 4), { ids: ['a', 'b', 'c', O.MORE_ID], hidden: 2 });
    },
    'the pile overlaps, fans apart, and clears an open card'() {
        const metrics = { diameter: 40, gap: 6, tucked: 0.55, fanned: 0.88, fan: 0, counter: 0.85, counterLast: false, cardOpen: false };
        same(O.centres([40, 40, 40], metrics).map(Math.round), [26, 48, 70]);
        assert.ok(O.centres([40, 40], { ...metrics, fan: 1 })[1] > O.centres([40, 40], metrics)[1]);
        const [card, next] = O.centres([300, 40], { ...metrics, cardOpen: true });
        assert.ok(next - 20 - (card + 150) > 5.9);
    },
    'a drop lands on the place it was let go over'() {
        const rest = [26, 48, 70];
        assert.equal(O.dropIndex(rest, 2, 10), 0);
        assert.equal(O.dropIndex(rest, 0, 60), 1);
        assert.equal(O.dropIndex(rest, 1, 48), 1);
    },
    'every spring arrives, at any frame rate, without blowing up'() {
        for (const [name, spec] of Object.entries(L.SPRINGS)) {
            for (const dt of [1 / 240, 1 / 60, 1 / 20]) {
                const node = { x: 0, xV: 0 };
                let peak = 0;
                for (let t = 0; t < 3; t += dt) {
                    L.spring(node, 'x', 1, spec, dt);
                    peak = Math.max(peak, node.x);
                }
                assert.ok(L.settled(node, 'x', 1, 0.01), `${name} at ${dt}: ${node.x}`);
                assert.ok(peak < 1.4, `${name} overshoots to ${peak}`);
            }
        }
    },
    'a page-sized island settles without a bounce'() {
        for (const name of ['bodyHeavy', 'bodyHurried']) {
            const node = { x: 0, xV: 0 };
            for (let t = 0; t < 2; t += 1 / 60) {
                L.spring(node, 'x', 1, L.SPRINGS[name], 1 / 60);
                assert.ok(node.x <= 1.0001, `${name} overshoots`);
            }
        }
    },
    'stretch keeps its volume and its ceiling'() {
        const node = {};
        node.sx = node.sy = node.sxV = node.syV = 0;
        for (let i = 0; i < 60; i++)
            L.stretch(node, { growX: 0, growY: 0, travelX: 400, travelY: 0 }, 1, 1 / 60);
        assert.ok(node.sx > 0.1 && node.sx < L.STRETCH.max * 1.5);
        const scale = L.scaleOf(node.sx, node.sy);
        assert.ok(scale.x > 1 && scale.y < 1);
        assert.ok(Math.abs(scale.x * scale.y - 1) < 0.05);
    },
    'a neck forms only by touching, tears, and does not form again across a gap'() {
        const bond = L.newBond();
        for (let i = 0; i < 60; i++) L.stepBond(bond, 5, 30, 1 / 60);
        assert.equal(bond.strength, 0, 'never touched');
        for (let i = 0; i < 60; i++) L.stepBond(bond, -5, 30, 1 / 60);
        assert.ok(bond.strength > 0.99);
        L.stepBond(bond, 10, 30, 1 / 60);
        assert.ok(bond.strength > 0.6 && !bond.broken, 'trails');
        for (let i = 0; i < 90; i++) L.stepBond(bond, 10, 30, 1 / 60);
        assert.ok(bond.broken && bond.strength === 0, 'ages, tears and heals');
        assert.equal(L.stepBond(bond, 10, 30, 1 / 60), false, 'then rests');
    },
};

let failed = 0;
for (const [name, run] of Object.entries(tests)) {
    try { run(); console.log('ok   ' + name); }
    catch (error) { failed++; console.log('FAIL ' + name + '\n     ' + String(error.message).split('\n')[0]); }
}
process.exit(failed ? 1 : 0);
