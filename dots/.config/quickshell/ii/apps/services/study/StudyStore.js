.pragma library

// QML hands nested arrays of `var` properties over as sequence wrappers, for
// which Array.isArray is false. Accept both.
function isList(value) {
    return Array.isArray(value) || (value !== null && typeof value === "object" && typeof value.length === "number" && typeof value !== "string");
}

function asList(value) {
    return Array.isArray(value) ? value : isList(value) ? Array.from(value) : [];
}

// Pure rules of study.json: defaults, migration, ids and the link graph.
// StudyService wraps these with a FileView; tests/calendarDashboard/tst_StudyStore.qml
// exercises them directly.

const VERSION = 1;
const LINK_TYPES = ["event", "task", "note", "file", "folder", "email", "reminder", "habit", "space", "focus"];
const STATUSES = ["todo", "doing", "review", "done"];
const DEFAULT_COLUMNS = [
    { id: "todo", name: "" },
    { id: "doing", name: "" },
    { id: "review", name: "" },
    { id: "done", name: "" }
];

function defaults() {
    return {
        version: VERSION,
        ui: { tasksView: "board", boardId: "", habitsFilter: "all", spaceLayout: {} },
        boards: [],
        taskMeta: {},
        spaces: [],
        habits: [],
        links: [],
        // Display names for items the app cannot resolve offline (emails):
        // "type:id" → label.
        labels: {},
        eventSettings: {},
        focusSessions: []
    };
}

function isObject(value) {
    return value !== null && typeof value === "object" && !isList(value);
}

function newId(prefix, now, random) {
    const time = Math.floor(Number(now ?? Date.now())).toString(36);
    let tail = "";
    const source = typeof random === "function" ? random : Math.random;
    for (let i = 0; i < 4; i++)
        tail += Math.floor(source() * 36).toString(36);
    return String(prefix) + "_" + time + tail;
}

function normalizeRef(ref) {
    if (!ref || typeof ref !== "object")
        return null;
    const type = String(ref.type ?? "");
    const id = String(ref.id ?? "");
    if (LINK_TYPES.indexOf(type) < 0 || id.length === 0)
        return null;
    return { type: type, id: id };
}

function keyOf(ref) {
    return ref ? ref.type + ":" + ref.id : "";
}

function refFromKey(key) {
    const text = String(key ?? "");
    const colon = text.indexOf(":");
    return colon > 0 ? normalizeRef({ type: text.slice(0, colon), id: text.slice(colon + 1) }) : null;
}

// Undirected edge identity: a→b and b→a are the same link.
function edgeKey(a, b) {
    const ka = keyOf(a);
    const kb = keyOf(b);
    return ka < kb ? ka + "|" + kb : kb + "|" + ka;
}

function dedupeLinks(links) {
    const seen = {};
    const out = [];
    for (const link of asList(links)) {
        const a = normalizeRef(link?.a);
        const b = normalizeRef(link?.b);
        if (!a || !b || keyOf(a) === keyOf(b))
            continue;
        const edge = edgeKey(a, b);
        if (seen[edge])
            continue;
        seen[edge] = true;
        out.push({ id: String(link.id || ""), a: a, b: b, createdAt: String(link.createdAt || "") });
    }
    return out;
}

// { "<type>:<id>": [ref, …] } built once per load.
function buildIndex(links) {
    const index = {};
    for (const link of links ?? []) {
        const ka = keyOf(link.a);
        const kb = keyOf(link.b);
        if (!index[ka])
            index[ka] = [];
        if (!index[kb])
            index[kb] = [];
        index[ka].push(link.b);
        index[kb].push(link.a);
    }
    return index;
}

function linksOf(index, ref) {
    const key = keyOf(normalizeRef(ref));
    return key && index[key] ? index[key].slice() : [];
}

function normalizeBoard(board) {
    if (!isObject(board) || !board.id)
        return null;
    const columns = DEFAULT_COLUMNS.map(column => {
        const found = asList(board.columns).find(item => item?.id === column.id);
        return { id: column.id, name: String(found?.name ?? "") };
    });
    const order = {};
    for (const status of STATUSES) {
        const list = isObject(board.order) && asList(board.order[status]);
        order[status] = list.map(String);
    }
    return {
        id: String(board.id),
        name: String(board.name ?? ""),
        spaceId: board.spaceId ? String(board.spaceId) : null,
        columns: columns,
        order: order,
        createdAt: String(board.createdAt ?? "")
    };
}

function normalizeTaskMeta(meta) {
    if (!isObject(meta))
        return null;
    const out = Object.assign({}, meta);
    out.status = STATUSES.indexOf(meta.status) >= 0 ? meta.status : "todo";
    out.boardId = meta.boardId ? String(meta.boardId) : null;
    out.spaceId = meta.spaceId ? String(meta.spaceId) : null;
    out.label = String(meta.label ?? "");
    out.subtasks = asList(meta.subtasks)
        .filter(item => isObject(item) && String(item.text ?? "").length > 0)
        .map(item => ({ id: String(item.id || ""), text: String(item.text), done: item.done === true }));
    if (meta.focus !== undefined && !isObject(meta.focus))
        delete out.focus;
    return out;
}

function normalizeSpace(space) {
    if (!isObject(space) || !space.id)
        return null;
    const milestone = isObject(space.milestone) ? space.milestone : {};
    const kinds = ["exam", "seminar", "deadline", "custom", "none"];
    return Object.assign({}, space, {
        id: String(space.id),
        name: String(space.name ?? ""),
        icon: String(space.icon || "auto_stories"),
        color: ["primary", "secondary", "tertiary"].indexOf(space.color) >= 0 ? space.color : "primary",
        milestone: {
            kind: kinds.indexOf(milestone.kind) >= 0 ? milestone.kind : "none",
            title: String(milestone.title ?? ""),
            at: milestone.at ? String(milestone.at) : "",
            location: String(milestone.location ?? ""),
            durationMin: Number(milestone.durationMin) > 0 ? Number(milestone.durationMin) : 120,
            eventKey: milestone.eventKey ? String(milestone.eventKey) : null
        },
        steps: asList(space.steps).filter(isObject).map(step => ({
            id: String(step.id || ""),
            title: String(step.title ?? ""),
            taskId: step.taskId ? String(step.taskId) : "",
            eventKey: step.eventKey ? String(step.eventKey) : null,
            due: step.due ? String(step.due) : ""
        })),
        folder: String(space.folder ?? ""),
        pinnedFiles: asList(space.pinnedFiles).map(String),
        emailRule: {
            senders: (isList(space.emailRule?.senders) ? space.emailRule.senders : []).map(String),
            subjectContains: (isList(space.emailRule?.subjectContains) ? space.emailRule.subjectContains : []).map(String)
        },
        hoursGoal: Number(space.hoursGoal) > 0 ? Number(space.hoursGoal) : 0,
        reviewsInCalendar: space.reviewsInCalendar === true,
        archived: space.archived === true,
        createdAt: String(space.createdAt ?? "")
    });
}

function normalizeHabit(habit) {
    if (!isObject(habit) || !habit.id)
        return null;
    const schedule = isObject(habit.schedule) ? habit.schedule : {};
    const codes = ["MO", "TU", "WE", "TH", "FR", "SA", "SU"];
    const log = {};
    if (isObject(habit.log)) {
        for (const key in habit.log) {
            if (/^\d{4}-\d{2}-\d{2}$/.test(key) && habit.log[key] === "done")
                log[key] = "done";
        }
    }
    return Object.assign({}, habit, {
        id: String(habit.id),
        name: String(habit.name ?? ""),
        icon: String(habit.icon || "local_fire_department"),
        category: String(habit.category ?? "").trim() || "other",
        schedule: {
            byDay: asList(schedule.byDay).filter(code => codes.indexOf(code) >= 0),
            time: /^\d{2}:\d{2}$/.test(String(schedule.time ?? "")) ? String(schedule.time) : null,
            durationMin: Math.max(15, Math.min(180, Number(schedule.durationMin) || 30)),
            everyHours: Number(schedule.everyHours) > 0 ? Number(schedule.everyHours) : null
        },
        spaceId: habit.spaceId ? String(habit.spaceId) : null,
        automations: {
            calendar: habit.automations?.calendar === true,
            pomodoro: habit.automations?.pomodoro === true,
            reminderMin: Number(habit.automations?.reminderMin) > 0 ? Number(habit.automations.reminderMin) : null
        },
        eventKey: habit.eventKey ? String(habit.eventKey) : null,
        log: log,
        archived: habit.archived === true,
        createdAt: String(habit.createdAt ?? "")
    });
}

// Anything parsed from disk → a valid current-version document. Unknown keys of
// known records survive (a newer app may have written them); broken records drop.
function migrate(input) {
    const base = defaults();
    if (!isObject(input))
        return base;
    const out = base;
    if (isObject(input.ui))
        out.ui = Object.assign({}, base.ui, input.ui);
    if (out.ui.tasksView === "byDate")
        out.ui.tasksView = "date";
    if (["list", "board", "date"].indexOf(out.ui.tasksView) < 0)
        out.ui.tasksView = "board";
    out.boards = asList(input.boards).map(normalizeBoard).filter(Boolean);
    if (isObject(input.taskMeta)) {
        for (const id in input.taskMeta) {
            const meta = normalizeTaskMeta(input.taskMeta[id]);
            if (meta)
                out.taskMeta[id] = meta;
        }
    }
    out.spaces = asList(input.spaces).map(normalizeSpace).filter(Boolean);
    out.habits = asList(input.habits).map(normalizeHabit).filter(Boolean);
    if (isObject(input.eventSettings)) {
        for (const key in input.eventSettings)
            if (key.startsWith("uid:") && isObject(input.eventSettings[key]))
                out.eventSettings[key] = input.eventSettings[key];
    }
    out.links = dedupeLinks(input.links);
    out.labels = {};
    if (isObject(input.labels)) {
        for (const key in input.labels) {
            if (typeof input.labels[key] === "string" && refFromKey(key))
                out.labels[key] = input.labels[key].slice(0, 200);
        }
    }
    out.focusSessions = asList(input.focusSessions)
        .filter(session => isObject(session) && session.at && (Number(session.minutes) > 0 || ["skipped", "interrupted"].includes(session.status)))
        .map(session => ({
            at: String(session.at),
            minutes: Number(session.minutes) || 0,
            status: session.status || "completed",
            planned: Number(session.planned ?? session.minutes) || 0,
            label: String(session.label ?? ""),
            link: normalizeRef(session.link)
        }));
    out.version = VERSION;
    return out;
}

// Parse text from disk. { data, corrupt } — corrupt when the text is not JSON at all.
function parse(text) {
    const source = String(text ?? "").trim();
    if (source.length === 0)
        return { data: defaults(), corrupt: false };
    try {
        return { data: migrate(JSON.parse(source)), corrupt: false };
    } catch (error) {
        return { data: defaults(), corrupt: true };
    }
}

// An iCalendar UID often contains @domain. Only a date suffix denotes an occurrence.
function parseEventId(id) {
    const text = String(id ?? "");
    if (!text.startsWith("uid:"))
        return null;
    const body = text.slice(4);
    const at = body.search(/@\d{4}-?\d{2}-?\d{2}(?:T.*)?$/);
    return at < 0 ? { uid: body, recurrenceId: "" } : { uid: body.slice(0, at), recurrenceId: body.slice(at + 1) };
}
