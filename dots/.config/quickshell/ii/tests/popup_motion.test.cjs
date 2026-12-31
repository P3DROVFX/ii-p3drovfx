// node --test tests/popup_motion.test.cjs
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const dir = path.join(__dirname, '../modules/ii/bar/shared/popupMotion');
function load(name) {
    const context = vm.createContext({});
    vm.runInContext(fs.readFileSync(path.join(dir, name), 'utf8').replace(/^\.pragma library/, ''), context);
    return context;
}
const Styles = load('PopupMotionStyles.js');
const M = load('PopupMotionMath.js');
const FRAME = 1 / 60;

function popup(count = 5) {
    const state = M.createState();
    for (let i = 0; i < count; i++)
        state.sections.push(M.createSection(0));
    return state;
}
function run(style, state, to, watch = () => {}) {
    M.retarget(state, to);
    let time = 0;
    while (time < 2) {
        const done = M.advance(style, state, FRAME, 1);
        time += FRAME;
        watch(state, time);
        if (done)
            return time;
    }
    assert.fail('never came to rest');
}

for (const name of Object.keys(Styles.STYLES)) {
    const style = Styles.get(name);
    test(`${name}: opens and closes to an exact rest`, () => {
        const state = popup();
        const opening = run(style, state, 1);
        assert.equal(state.lead, 1);
        assert.ok(state.sections.every(s => s.p === 1));
        const closing = run(style, state, 0, s => assert.ok(s.lead > -0.01 && s.trail > -0.01));
        assert.equal(state.lead, 0);
        assert.ok(closing < opening && closing < 0.45, `closes in ${closing}`);
    });
    test(`${name}: turning around keeps position and speed`, () => {
        const state = popup();
        M.retarget(state, 1);
        for (let i = 0; i < 6; i++)
            M.advance(style, state, FRAME, 1);
        const { lead, vLead } = state;
        M.retarget(state, 0);
        assert.equal(state.lead, lead);
        assert.equal(state.vLead, vLead);
        M.advance(style, state, 1 / 480, 1);
        assert.ok(Math.abs(state.lead - lead) < 0.05);
    });
    test(`${name}: the frame rate does not change the motion`, () => {
        const at = hz => {
            const state = popup();
            M.retarget(state, 1);
            for (let i = 0; i < 0.15 * hz; i++)
                M.advance(style, state, 1 / hz, 1);
            return state.lead;
        };
        assert.ok(Math.abs(at(60) - at(240)) < 1e-6);
    });
}

test('only bounce overshoots visibly', () => {
    const peak = name => {
        let top = 0;
        run(Styles.get(name), popup(), 1, s => top = Math.max(top, s.lead));
        return top;
    };
    assert.ok(peak('seamless') < 1.01);
    assert.ok(peak('bounce') > 1.03);
    assert.ok(peak('morph') < 1.02);
});

test('morph starts on the widget and rests flush with the bar edge, on every side', () => {
    const style = Styles.get('morph');
    const homes = { top: { x: 500, y: 4, w: 80, h: 32 }, bottom: { x: 500, y: 1044, w: 80, h: 32 },
        left: { x: 5, y: 500, w: 34, h: 60 }, right: { x: 1881, y: 500, w: 34, h: 60 } };
    for (const [side, home] of Object.entries(homes)) {
        const rest = M.restRect(style, home, 300, 380, side, 50, 10, side === 'top' || side === 'bottom' ? 1910 : 1070);
        assert.deepEqual({ ...M.seedRect(style, home, rest, side) }, home);
        const edge = r => ({ top: r.y, bottom: r.y + r.h, left: r.x, right: r.x + r.w })[side];
        assert.equal(edge(rest), edge(home), side);
    }
});

test('a handoff starts exactly on the other card', () => {
    const style = Styles.get('seamless');
    const homeA = { x: 100, y: 4, w: 80, h: 32 }, homeB = { x: 900, y: 4, w: 60, h: 32 };
    const restA = M.restRect(style, homeA, 330, 380, 'top', 50, 10, 1910);
    const restB = M.restRect(style, homeB, 250, 220, 'top', 50, 10, 1910);
    const a = { state: popup(), rest: restA, seed: M.seedRect(style, homeA, restA, 'top') };
    M.retarget(a.state, 1);
    for (let i = 0; i < 9; i++)
        M.advance(style, a.state, FRAME, 1);
    const b = { state: popup(), rest: restB, seed: M.seedRect(style, homeB, restB, 'top') };
    M.takeOver(style, a, b, 'top');
    const before = M.pose(style, a.state, a.seed, a.rest, 'top', {});
    const after = M.pose(style, b.state, b.seed, b.rest, 'top', {});
    for (const key of ['x', 'y', 'w', 'h'])
        assert.ok(Math.abs(before[key] - after[key]) < 1e-9, key);
    run(style, b.state, 1);
    const end = M.pose(style, b.state, b.seed, b.rest, 'top', {});
    assert.equal(end.x, restB.x);
    assert.equal(end.w, restB.w);
});
