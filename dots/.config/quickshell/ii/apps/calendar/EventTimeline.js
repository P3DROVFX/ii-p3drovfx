.pragma library

const dayMinutes = 1440;

function calendarKey(event) {
    return JSON.stringify([event.source || "ics", event.calendar]);
}

function eventKey(event) {
    return JSON.stringify([calendarKey(event), event.uid]);
}

function occurrenceKey(event) {
    return JSON.stringify([eventKey(event), event.recurrenceId || event.phoneBegin || event.startDate.getTime()]);
}

function midnight(date, offset = 0) {
    return new Date(date.getFullYear(), date.getMonth(), date.getDate() + offset);
}

// The ruler measures civil minutes. A day always occupies 24 grid hours.
function gridMinute(date, firstDay) {
    const serial = value => Date.UTC(value.getFullYear(), value.getMonth(), value.getDate()) / 60000;
    return serial(date) - serial(firstDay) + date.getHours() * 60 + date.getMinutes() + date.getSeconds() / 60;
}

function gridDate(firstDay, minutes) {
    const date = midnight(firstDay);
    date.setSeconds(Math.round(minutes * 60));
    return date;
}

function fragments(start, end, count) {
    const segments = [];
    for (let day = 0; day < count; day++) {
        const base = day * dayMinutes;
        const first = Math.max(start, base);
        const last = Math.min(end, base + dayMinutes);
        if (last > first)
            segments.push({ day: day, start: first - base, end: last - base,
                startsHere: start === first, endsHere: end === last });
    }
    return segments;
}

function project(events, firstDay, count, pending) {
    const days = Array.from({ length: count }, () => ({ timed: [], allDay: [] }));
    const seen = new Set();
    for (const original of events) {
        const event = original.spanStart ? Object.assign({}, original, {
            startDate: original.spanStart, endDate: original.spanEnd
        }) : original;
        const key = occurrenceKey(event);
        if (seen.has(key))
            continue;
        seen.add(key);
        const change = pending[eventKey(event)];
        const applies = change?.key === key;
        if (applies && change.remove)
            continue;
        const shown = applies && change.start ? Object.assign({}, event, {
            startDate: change.start, endDate: change.end
        }) : event;
        const start = gridMinute(shown.startDate, firstDay);
        const end = gridMinute(shown.endDate, firstDay);
        if (shown.allDay && end <= start)
            continue;
        for (const segment of fragments(start, Math.max(start + 1, end), count)) {
            const day = days[segment.day];
            if (shown.allDay) {
                day.allDay.push(shown);
            } else {
                day.timed.push(Object.assign(segment, {
                    key: key, event: shown, absoluteStart: start, absoluteEnd: Math.max(start + 1, end),
                    editable: !!event.uid && !event.readOnly && !event.optimistic && !change
                }));
            }
        }
    }
    for (const day of days) {
        day.timed = layout(day.timed);
        day.allDay.sort((a, b) => a.startDate - b.startDate || a.content.localeCompare(b.content));
    }
    return days;
}

// Partition each connected overlap group into lanes. Extend into unused
// lanes to the right. Adjacent intervals share a lane.
function layout(segments) {
    const sorted = segments.slice().sort((a, b) => a.start - b.start || b.end - a.end || a.key.localeCompare(b.key));
    let lanes = [];
    let groupEnd = -Infinity;
    const finish = () => {
        for (let index = 0; index < lanes.length; index++) {
            for (const block of lanes[index]) {
                let span = 1;
                while (index + span < lanes.length && !lanes[index + span].some(
                    other => other.start < block.end && other.end > block.start))
                    span++;
                block.left = index / lanes.length;
                block.width = span / lanes.length;
            }
        }
    };
    for (const block of sorted) {
        if (block.start >= groupEnd) {
            finish();
            lanes = [];
            groupEnd = -Infinity;
        }
        let lane = lanes.find(items => items[items.length - 1].end <= block.start);
        if (!lane) {
            lane = [];
            lanes.push(lane);
        }
        lane.push(block);
        groupEnd = Math.max(groupEnd, block.end);
    }
    finish();
    return sorted;
}

function snap(value, step) {
    return Math.round(value / step) * step;
}

function clamp(value, low, high) {
    return Math.max(low, Math.min(high, value));
}

function drag(intent, minute, step) {
    const { kind, first, last, anchor } = intent;
    if (kind === "create") {
        const start = clamp(snap(anchor, step), 0, dayMinutes - step);
        const end = clamp(snap(minute, step), 0, dayMinutes);
        const day = intent.day * dayMinutes;
        return { start: day + Math.min(start, end), end: day + Math.max(start + (start === end ? step : 0), end) };
    }
    if (kind === "move" || kind === "draftMove") {
        // Snap the delta so moving horizontally or returning to the original
        // position preserves off-grid times and seconds.
        const delta = snap(minute - anchor, step);
        if (kind === "draftMove") {
            const day = Math.floor(minute / dayMinutes) * dayMinutes;
            const start = clamp(first + delta, day, day + dayMinutes - (last - first));
            return { start: start, end: start + last - first };
        }
        return { start: first + delta, end: last + delta };
    }
    const delta = snap(minute - anchor, step);
    const minimum = Math.min(step, last - first);
    const start = kind.endsWith("Start") ? Math.min(first + delta, last - minimum) : first;
    const end = kind.endsWith("End") ? Math.max(last + delta, first + minimum) : last;
    if (kind.startsWith("draft")) {
        const day = Math.floor(first / dayMinutes) * dayMinutes;
        return { start: Math.max(day, start), end: Math.min(day + dayMinutes, end) };
    }
    return { start: start, end: end };
}
