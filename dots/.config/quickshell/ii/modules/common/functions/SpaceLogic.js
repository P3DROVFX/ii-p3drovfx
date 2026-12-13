.pragma library

// Calendar, Clock and the background service interpret the same local graph.
function uid(key) {
    return String(key || "").replace(/^uid:/, "").replace(/@\d{4}-?\d{2}-?\d{2}(?:T.*)?$/, "");
}

function index(data) {
    const members = Object.create(null), events = Object.create(null), focus = Object.create(null), spaces = Object.create(null);
    const add = (map, key, value) => {
        if (key && value)
            (map[key] ?? (map[key] = new Set())).add(value);
    };
    for (const space of data.spaces ?? []) {
        if (space.archived) continue;
        spaces[space.id] = space;
        add(events, uid(space.milestone?.eventKey), space.id);
        for (const step of space.steps ?? []) {
            add(members, step.taskId, space.id);
            add(events, uid(step.eventKey), space.id);
        }
    }
    const boards = Object.create(null);
    for (const b of data.boards ?? []) boards[b.id] = b.spaceId;
    for (const id in data.taskMeta ?? {}) {
        const meta = data.taskMeta[id];
        add(members, id, meta.spaceId || boards[meta.boardId]);
        if (meta.focus?.enabled && meta.focus.eventKey) {
            const key = uid(meta.focus.eventKey);
            add(events, key, meta.spaceId || boards[meta.boardId]);
            focus[key] = { owner: { type: "task", id } };
        }
    }
    for (const edge of data.links ?? []) {
        const a = edge?.a, b = edge?.b;
        if (a?.type === "space" && b?.type === "task") add(members, b.id, a.id);
        if (b?.type === "space" && a?.type === "task") add(members, a.id, b.id);
    }
    for (const edge of data.links ?? []) {
        const event = edge?.a?.type === "event" ? edge.a : edge?.b;
        const other = event === edge?.a ? edge?.b : edge?.a;
        if (event?.type !== "event" || !other) continue;
        const key = uid(event.id);
        if (other.type === "space") add(events, key, other.id);
        if (other.type === "task")
            for (const id of Array.from(members[other.id] ?? [])) add(events, key, id);
        if (other.type === "focus") {
            const owner = /^(space|task|note):/.test(other.id)
                ? { type: other.id.split(":")[0], id: other.id.slice(other.id.indexOf(":") + 1) } : event;
            if (owner.type === "space") add(events, key, owner.id);
            if (owner.type === "task")
                for (const id of Array.from(members[owner.id] ?? [])) add(events, key, id);
            focus[key] = { owner };
        }
    }
    for (const h of data.habits ?? []) {
        if (h.archived || !h.eventKey) continue;
        add(events, uid(h.eventKey), h.spaceId);
        if (h.automations?.pomodoro)
            focus[uid(h.eventKey)] = { owner: { type: "habit", id: h.id } };
    }
    return { members, events, spaces, focus, settings: data.eventSettings ?? {} };
}

function modeIds(graph, key) {
    const inherited = [];
    for (const id of Array.from(graph.events[key] ?? []))
        inherited.push(...(graph.spaces[id]?.modeIds ?? []));
    return Array.from(new Set(inherited.concat(graph.settings["uid:" + key]?.modeIds ?? [])));
}

function runningModes(graph, events, now) {
    const ids = new Set(), direct = new Set();
    for (const event of events ?? []) {
        if (!event?.uid || event.status === "CANCELLED" || !(event.startDate <= now && now < event.endDate)) continue;
        for (const id of modeIds(graph, event.uid)) ids.add(id);
        for (const id of graph.settings["uid:" + event.uid]?.modeIds ?? []) direct.add(id);
    }
    // Local choices take precedence even when a second space overlaps.
    return Array.from(ids).filter(id => !direct.has(id)).concat(Array.from(direct));
}

function focusPlan(graph, event, defaultFocus, defaultBreak) {
    const spec = graph.focus[event.uid];
    const options = graph.settings["uid:" + event.uid]?.focus ?? {};
    if (!spec || options.disabled || event.allDay || event.status === "CANCELLED") return null;
    const length = Math.max(1, Math.round((event.endDate - event.startDate) / 60000));
    const focusMin = Math.max(1, Math.min(length, options.focusMin || defaultFocus));
    const breakMin = Math.max(1, options.breakMin || defaultBreak);
    const cycles = Math.max(1, Math.floor((length + breakMin) / (focusMin + breakMin)));
    return { focusMin, breakMin, cycles: Math.min(cycles, options.cycles || cycles), owner: spec.owner,
        notifyOnly: !!options.notifyOnly, managed: !!options.managed,
        skipped: options.skipAt === event.startDate.getTime(), length };
}
