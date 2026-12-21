pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import "study/StudyStore.js" as Store

/**
 * The calendar dashboard's store: study.json (spaces, habits, boards, task
 * metadata, links and focus sessions). Rules live in study/StudyStore.js.
 *
 * Dormant until activate(): other apps share apps/services and must not read
 * the file. The shell also writes study.json (focus sessions), so writes are
 * mutations, not snapshots: a mutation still waiting for the 300 ms debounce
 * is replayed on top of whatever the file holds when it changes under us.
 */
Singleton {
    id: root

    property bool active: false
    property bool loaded: false
    property string error: ""
    property var data: Store.defaults()
    property var linkIndex: ({})
    // Bumped once per adopted state; views key cheap caches on it.
    property int revision: 0

    readonly property var ui: root.data.ui
    readonly property var boards: root.data.boards
    readonly property var taskMeta: root.data.taskMeta
    readonly property var spaces: root.data.spaces
    readonly property var habits: root.data.habits
    readonly property var links: root.data.links
    readonly property var focusSessions: root.data.focusSessions
    readonly property var activeSpaces: root.spaces.filter(space => !space.archived)
    readonly property var activeHabits: root.habits.filter(habit => !habit.archived)

    property var _pending: []
    signal writeFinished(bool success)

    function activate(): void {
        if (root.active)
            return;
        root.active = true;
    }

    function newId(prefix: string): string {
        return Store.newId(prefix);
    }

    function keyOf(ref): string {
        return Store.keyOf(Store.normalizeRef(ref));
    }

    // ── Core ────────────────────────────────────────────────────────────
    function _adopt(next): void {
        root.data = next;
        root.linkIndex = Store.buildIndex(next.links);
        root.revision++;
    }

    function update(mutator): void {
        if (typeof mutator !== "function")
            return;
        const next = JSON.parse(JSON.stringify(root.data));
        mutator(next);
        root._pending = root._pending.concat([mutator]);
        root._adopt(Store.migrate(next));
        writeTimer.restart();
    }

    function _load(text: string): void {
        const parsed = Store.parse(text);
        if (parsed.corrupt) {
            const backup = Directories.studyPath + ".bak-" + Date.now();
            console.warn("[StudyService] study.json is not valid JSON; copied to", backup, "and starting from defaults");
            Quickshell.execDetached(["cp", "--", Directories.studyPath, backup]);
            root.error = Translation.tr("Your study data could not be read. A backup was kept.");
        } else {
            root.error = "";
        }
        let next = parsed.data;
        for (const mutator of root._pending) {
            const copy = JSON.parse(JSON.stringify(next));
            mutator(copy);
            next = Store.migrate(copy);
        }
        root._adopt(next);
        root.loaded = true;
    }

    function retry(): void {
        studyFile.reload();
    }

    Timer {
        id: writeTimer
        interval: 300
        onTriggered: {
            root._pending = [];
            studyFile.setText(JSON.stringify(root.data, null, 1));
        }
    }

    FileView {
        id: studyFile
        path: root.active ? Directories.studyPath : ""
        watchChanges: true
        atomicWrites: true
        blockAllReads: false
        __printErrors: false
        onFileChanged: reload()
        onSaved: if (!root._pending.length) root.writeFinished(true)
        onSaveFailed: error => root.writeFinished(false)
        onLoaded: root._load(studyFile.text())
        onLoadFailed: error => {
            // A missing file is a first run, not an error.
            root._load("");
        }
    }

    // ── UI state ────────────────────────────────────────────────────────
    function setUi(key: string, value): void {
        if (JSON.stringify(root.ui[key]) === JSON.stringify(value))
            return;
        root.update(next => {
            next.ui[key] = value;
        });
    }

    // ── Task metadata and boards ────────────────────────────────────────
    function taskMetaOf(taskId: string, done: bool): var {
        const meta = root.taskMeta[String(taskId)];
        if (meta) {
            if (done && meta.status !== "done")
                return Object.assign({}, meta, { status: "done" });
            if (!done && meta.status === "done")
                return Object.assign({}, meta, { status: meta.prevStatus || "todo" });
            return meta;
        }
        return { status: done ? "done" : "todo", boardId: null, spaceId: null, label: "", subtasks: [] };
    }

    function setTaskMeta(taskId: string, patch): void {
        const id = String(taskId ?? "");
        if (!id || !patch)
            return;
        root.update(next => {
            const current = next.taskMeta[id] ?? { status: "todo", boardId: null, spaceId: null, label: "", subtasks: [] };
            next.taskMeta[id] = Object.assign({}, current, patch);
        });
    }

    // Done ↔ status, keeping the column a task came from for "Reopen".
    function syncDone(taskId: string, done: bool): void {
        root.update(next => {
            const current = next.taskMeta[taskId] ?? { status: "todo", boardId: null, spaceId: null, label: "", subtasks: [] };
            if (done && current.status !== "done")
                next.taskMeta[taskId] = Object.assign({}, current, { status: "done", prevStatus: current.status });
            else if (!done && current.status === "done")
                next.taskMeta[taskId] = Object.assign({}, current, { status: current.prevStatus || "todo" });
        });
    }

    function boardById(id: string): var {
        return root.boards.find(board => board.id === id) ?? null;
    }

    function createBoard(name: string, spaceId: string): string {
        const id = Store.newId("bd");
        root.update(next => {
            next.boards.push({
                id: id,
                name: String(name ?? "").trim() || Translation.tr("Board"),
                spaceId: spaceId || null,
                columns: [],
                order: {},
                createdAt: new Date().toISOString()
            });
            if (!next.ui.boardId)
                next.ui.boardId = id;
        });
        return id;
    }

    function updateBoard(id: string, patch): void {
        root.update(next => {
            const board = next.boards.find(item => item.id === id);
            if (!board)
                return;
            if (patch.name !== undefined)
                board.name = String(patch.name);
            if (Store.isList(patch.columnNames))
                board.columns = board.columns.map((column, i) => ({ id: column.id, name: String(patch.columnNames[i] ?? column.name ?? "") }));
            if (patch.spaceId !== undefined)
                board.spaceId = patch.spaceId || null;
        });
    }

    function deleteBoard(id: string): void {
        root.update(next => {
            next.boards = next.boards.filter(board => board.id !== id);
            for (const taskId in next.taskMeta) {
                if (next.taskMeta[taskId].boardId === id)
                    next.taskMeta[taskId].boardId = null;
            }
            if (next.ui.boardId === id)
                next.ui.boardId = next.boards[0]?.id ?? "";
        });
    }

    // Put a task in a column at a position (-1 = end). Same column = reorder.
    function placeTask(taskId: string, boardId: string, status: string, index: int): void {
        root.update(next => {
            const meta = next.taskMeta[taskId] ?? { status: "todo", boardId: null, spaceId: null, label: "", subtasks: [] };
            const fromStatus = meta.status;
            meta.status = status;
            meta.boardId = boardId || meta.boardId;
            if (status === "done" && fromStatus !== "done")
                meta.prevStatus = fromStatus;
            next.taskMeta[taskId] = meta;
            for (const board of next.boards) {
                for (const key in board.order)
                    board.order[key] = board.order[key].filter(id => id !== taskId);
            }
            const board = next.boards.find(item => item.id === meta.boardId);
            if (!board)
                return;
            const list = board.order[status] ?? [];
            const at = index < 0 || index > list.length ? list.length : index;
            list.splice(at, 0, taskId);
            board.order[status] = list;
        });
    }

    function forgetTask(taskId: string): void {
        const ref = { type: "task", id: String(taskId) };
        root.update(next => {
            delete next.taskMeta[taskId];
            for (const board of next.boards) {
                for (const key in board.order)
                    board.order[key] = board.order[key].filter(id => id !== taskId);
            }
            next.links = next.links.filter(link => Store.keyOf(link.a) !== Store.keyOf(ref) && Store.keyOf(link.b) !== Store.keyOf(ref));
            for (const space of next.spaces)
                space.steps = space.steps.map(step => step.taskId === taskId ? Object.assign({}, step, { taskId: "" }) : step);
        });
    }

    // A remote provider replaced a temporary id with its own.
    function remapTask(oldId: string, newId: string): void {
        if (!oldId || !newId || oldId === newId)
            return;
        root.update(next => {
            if (next.taskMeta[oldId]) {
                next.taskMeta[newId] = next.taskMeta[oldId];
                delete next.taskMeta[oldId];
            }
            for (const board of next.boards) {
                for (const key in board.order)
                    board.order[key] = board.order[key].map(id => id === oldId ? newId : id);
            }
            for (const link of next.links) {
                if (link.a.type === "task" && link.a.id === oldId)
                    link.a.id = newId;
                if (link.b.type === "task" && link.b.id === oldId)
                    link.b.id = newId;
                for (const ref of [link.a, link.b])
                    if (ref.type === "focus" && ref.id === "task:" + oldId)
                        ref.id = "task:" + newId;
            }
            for (const session of next.focusSessions) {
                if (session.link?.type === "task" && session.link.id === oldId)
                    session.link.id = newId;
            }
            for (const space of next.spaces) {
                for (const step of space.steps) {
                    if (step.taskId === oldId)
                        step.taskId = newId;
                }
            }
        });
    }

    function updateEvent(key: string, patch): void {
        if (!key.startsWith("uid:") || key.length <= 4)
            return;
        root.update(next => {
            next.eventSettings[key] = Object.assign({}, next.eventSettings[key] ?? {}, patch);
        });
    }

    // ── Spaces ──────────────────────────────────────────────────────────
    function spaceById(id: string): var {
        return root.spaces.find(space => space.id === id) ?? null;
    }

    function createSpace(fields): string {
        const id = fields?.id || Store.newId("sp");
        root.update(next => {
            next.spaces.push(Object.assign({}, fields, { id: id, archived: false, createdAt: new Date().toISOString() }));
        });
        return id;
    }

    function updateSpace(id: string, patch): void {
        root.update(next => {
            const index = next.spaces.findIndex(space => space.id === id);
            if (index >= 0)
                next.spaces[index] = Object.assign({}, next.spaces[index], patch);
        });
    }

    function deleteSpace(id: string): void {
        const ref = { type: "space", id: id };
        root.update(next => {
            next.spaces = next.spaces.filter(space => space.id !== id);
            next.links = next.links.filter(link => Store.keyOf(link.a) !== Store.keyOf(ref) && Store.keyOf(link.b) !== Store.keyOf(ref));
            for (const taskId in next.taskMeta) {
                if (next.taskMeta[taskId].spaceId === id)
                    next.taskMeta[taskId].spaceId = null;
            }
        });
    }

    // ── Habits ──────────────────────────────────────────────────────────
    function habitById(id: string): var {
        return root.habits.find(habit => habit.id === id) ?? null;
    }

    function createHabit(fields): string {
        const id = fields?.id || Store.newId("hb");
        root.update(next => {
            next.habits.push(Object.assign({}, fields, { id: id, log: {}, archived: false, createdAt: new Date().toISOString() }));
        });
        return id;
    }

    function updateHabit(id: string, patch): void {
        root.update(next => {
            const index = next.habits.findIndex(habit => habit.id === id);
            if (index >= 0)
                next.habits[index] = Object.assign({}, next.habits[index], patch);
        });
    }

    function setCheckIn(id: string, dayKey: string, done: bool): void {
        root.update(next => {
            const habit = next.habits.find(item => item.id === id);
            if (!habit)
                return;
            if (done)
                habit.log[dayKey] = "done";
            else
                delete habit.log[dayKey];
        });
    }

    function deleteHabit(id: string): void {
        const ref = { type: "habit", id: id };
        root.update(next => {
            next.habits = next.habits.filter(habit => habit.id !== id);
            next.links = next.links.filter(link => Store.keyOf(link.a) !== Store.keyOf(ref) && Store.keyOf(link.b) !== Store.keyOf(ref));
        });
    }

    // ── Links ───────────────────────────────────────────────────────────
    function linksOf(ref): var {
        return Store.linksOf(root.linkIndex, ref);
    }

    function linksOfType(ref, type: string): var {
        return root.linksOf(ref).filter(other => other.type === type);
    }

    function hasLink(a, b): bool {
        const kb = root.keyOf(b);
        return root.linksOf(a).some(other => Store.keyOf(other) === kb);
    }

    function linkLabel(ref): string {
        const key = Store.keyOf(Store.normalizeRef(ref));
        return key ? String(root.data.labels?.[key] ?? "") : "";
    }

    function setLinkLabel(ref, label: string): void {
        const key = Store.keyOf(Store.normalizeRef(ref));
        if (!key || root.linkLabel(ref) === String(label ?? ""))
            return;
        root.update(next => {
            next.labels = next.labels ?? {};
            if (String(label ?? "").length > 0)
                next.labels[key] = String(label);
            else
                delete next.labels[key];
        });
    }

    function link(a, b): bool {
        const ra = Store.normalizeRef(a);
        const rb = Store.normalizeRef(b);
        if (!ra || !rb || Store.keyOf(ra) === Store.keyOf(rb) || root.hasLink(ra, rb))
            return false;
        root.update(next => {
            next.links.push({ id: Store.newId("ln"), a: ra, b: rb, createdAt: new Date().toISOString() });
        });
        if (ra.type === "event")
            root._mirror(ra, rb, true);
        if (rb.type === "event")
            root._mirror(rb, ra, true);
        return true;
    }

    function unlink(a, b): void {
        const ra = Store.normalizeRef(a);
        const rb = Store.normalizeRef(b);
        if (!ra || !rb)
            return;
        const edge = Store.edgeKey(ra, rb);
        root.update(next => {
            next.links = next.links.filter(link => Store.edgeKey(link.a, link.b) !== edge);
        });
        if (ra.type === "event")
            root._mirror(ra, rb, false);
        if (rb.type === "event")
            root._mirror(rb, ra, false);
    }

    // Links read from an event's X-II-RELATED-ITEMS join the store (the other
    // direction of the mirror). Returns how many were new.
    function mergeEventLinks(eventId: string, eventLinks): int {
        const self = { type: "event", id: String(eventId) };
        const missing = Store.asList(eventLinks)
            .map(Store.normalizeRef)
            .filter(ref => ref && !root.hasLink(self, ref) && Store.keyOf(ref) !== Store.keyOf(self));
        if (missing.length === 0)
            return 0;
        root.update(next => {
            for (const ref of missing)
                next.links.push({ id: Store.newId("ln"), a: self, b: ref, createdAt: new Date().toISOString() });
        });
        return missing.length;
    }

    // Reads an event's X-II-RELATED-ITEMS once per calendar snapshot and
    // merges what the store lacks (links made from the EventSidebar).
    property var _syncedEvents: ({})
    property int _syncedRevision: -1

    function syncEventLinks(event): void {
        if (!event?.uid || typeof CalendarService === "undefined" || event.source === "phone")
            return;
        if (root._syncedRevision !== CalendarService.snapshotRevision) {
            root._syncedRevision = CalendarService.snapshotRevision;
            root._syncedEvents = ({});
        }
        const uid = String(event.uid);
        if (root._syncedEvents[uid])
            return;
        root._syncedEvents[uid] = true;
        CalendarService.readEvent(uid, reply => {
            if (reply?.ok && reply.event)
                root.mergeEventLinks("uid:" + uid, reply.event.links);
        }, event.calendar ?? "");
    }

    // "uid:<uid>" or "uid:<uid>@<recurrenceId>" → { uid, recurrenceId }.
    function parseEventId(id: string): var {
        return Store.parseEventId(id);
    }

    function eventIdOf(event): string {
        if (!event?.uid)
            return "";
        return "uid:" + event.uid;
    }

    // Write the link into the event's own links (series level), so the
    // EventSidebar shows it. Read-only and provider calendars keep the store only.
    function _mirror(eventRef, other, add: bool): void {
        const parsed = root.parseEventId(eventRef.id);
        if (!parsed || typeof CalendarService === "undefined" || !CalendarService.active)
            return;
        const event = (CalendarService.visibleEvents ?? []).find(item => String(item?.uid ?? "") === parsed.uid);
        if (!event || event.readOnly === true || event.source === "phone")
            return;
        CalendarService.readEvent(parsed.uid, reply => {
            if (!reply?.ok || !reply.event)
                return;
            const current = Store.asList(reply.event.links);
            const key = Store.keyOf(other);
            const filtered = current.filter(ref => Store.keyOf(Store.normalizeRef(ref)) !== key);
            const nextLinks = add ? filtered.concat([{ type: other.type, id: other.id }]) : filtered;
            if (JSON.stringify(nextLinks) === JSON.stringify(current))
                return;
            CalendarService.saveEventFields(event, { links: nextLinks }, "all", () => CalendarService.notifyShellReload());
        }, event.calendar ?? "");
    }

    // ── Focus sessions ──────────────────────────────────────────────────
    function focusSessionsFor(ref): var {
        const key = root.keyOf(ref);
        return root.focusSessions.filter(session => session.link && Store.keyOf(session.link) === key);
    }
}
