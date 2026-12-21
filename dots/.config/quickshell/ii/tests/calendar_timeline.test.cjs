const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

const source = fs.readFileSync(path.join(__dirname, '../apps/calendar/EventTimeline.js'), 'utf8');
const timeline = vm.runInThisContext(`(() => {
    ${source.replace(/^\.pragma library/, '')}
    return { drag, eventKey, occurrenceKey, project };
})()`);
const start = new Date(2026, 11, 6);
const at = (day, hour, minute = 0) => new Date(2026, 11, 6 + day, hour, minute);
const event = (uid, from, to, extra = {}) => ({
    uid, calendar: 'local', startDate: from, endDate: to, content: uid, ...extra,
});

test('projects an overnight event into two editable fragments with a single identity', () => {
    const overnight = event('night', at(0, 23), at(1, 1));
    const [first, second] = timeline.project([overnight], start, 2, {});
    const [a] = first.timed;
    const [b] = second.timed;
    assert.deepEqual([a.start, a.end, a.startsHere, a.endsHere], [1380, 1440, true, false]);
    assert.deepEqual([b.start, b.end, b.startsHere, b.endsHere], [0, 60, false, true]);
    assert.equal(a.key, b.key);
    assert.equal(b.event.startDate, overnight.startDate);
    assert.equal(b.editable, true);
});

test('all-day ranges are exclusive and timed midnight is still timed', () => {
    const days = timeline.project([
        event('holiday', at(0, 0), at(2, 0), { allDay: true }),
        event('midnight', at(0, 0), at(1, 0), { allDay: false }),
    ], start, 3, {});
    assert.deepEqual(days.map(day => day.allDay.length), [1, 1, 0]);
    assert.deepEqual(days.map(day => day.timed.length), [1, 0, 0]);
});

test('adjacent events reuse lanes and disconnected overlap groups reclaim their width', () => {
    const [day] = timeline.project([
        event('a', at(0, 9), at(0, 11)),
        event('b', at(0, 9, 30), at(0, 10)),
        event('c', at(0, 10), at(0, 11)),
        event('d', at(0, 11), at(0, 12)),
    ], start, 1, {});
    assert.deepEqual(day.timed.map(block => [block.left, block.width]), [[0, .5], [.5, .5], [.5, .5], [0, 1]]);
});

test('pending changes are scoped by calendar and occurrence', () => {
    const first = event('shared', at(0, 9), at(0, 10), { recurrenceId: 'first' });
    const second = event('shared', at(1, 9), at(1, 10), { recurrenceId: 'second' });
    const external = { ...first, calendar: 'google', readOnly: true };
    const pending = {
        [timeline.eventKey(first)]: { key: timeline.occurrenceKey(first), remove: true },
    };
    const days = timeline.project([first, second, external], start, 2, pending);
    assert.deepEqual(days.map(day => day.timed.map(block => block.event.calendar)), [['google'], ['local']]);
    assert.ok(days[1].timed.every(block => !block.editable));
});

test('move preserves duration and off-grid times, resize retains the opposite edge', () => {
    assert.deepEqual(timeline.drag({ kind: 'move', first: 607, last: 667, anchor: 618 }, 2058, 15),
        { start: 2047, end: 2107 });
    assert.deepEqual(timeline.drag({ kind: 'resizeEnd', first: 1380, last: 1440, anchor: 1439 }, 1469, 15),
        { start: 1380, end: 1470 });
    assert.deepEqual(timeline.drag({ kind: 'resizeStart', first: 600, last: 660, anchor: 603 }, 680, 15),
        { start: 645, end: 660 });
});

test('creation snaps in both directions and can finish at midnight', () => {
    assert.deepEqual(timeline.drag({ kind: 'create', day: 1, anchor: 1409 }, 1460, 15),
        { start: 2850, end: 2880 });
    assert.deepEqual(timeline.drag({ kind: 'create', day: 0, anchor: 625 }, 574, 15),
        { start: 570, end: 630 });
});
