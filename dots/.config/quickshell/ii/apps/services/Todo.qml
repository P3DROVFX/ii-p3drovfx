pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

/**
 * Slim Todo stand-in for standalone apps.
 *
 * Local provider: watches the shell's todo.json directly and writes it (atomic).
 * Remote providers (TickTick, Google Tasks): the shell owns the sync, so the app
 * reads the snapshot the shell keeps in `Directories.todoRemoteCachePath` and
 * sends every write to the shell's `todo` IPC target. Neither path boots
 * GoogleTasksService, TickTickService or Notifications in the app.
 *
 * Every task has a stable `id`. Local items written without one (older app
 * builds) get an id derived from createdAt + content, written back once.
 */
Singleton {
    id: root

    readonly property string provider: {
        const configured = String(Config.options?.todo?.provider ?? "local");
        return configured === "ticktick" || configured === "googleTasks" ? configured : "local";
    }
    readonly property bool remote: root.provider !== "local"
    readonly property string providerName: root.provider === "ticktick" ? "TickTick"
        : root.provider === "googleTasks" ? "Google Tasks" : Translation.tr("Local")

    property var list: []
    property var tasksByDay: ({})
    // The remote snapshot failed to load or is older than the provider's refresh.
    property bool remoteStale: false
    property string lastError: ""

    signal idRemapped(string oldId, string newId)
    signal writeFailed(string message)

    // ── Dates ───────────────────────────────────────────────────────────
    function _rawDue(item) {
        if (!item)
            return null;
        if (item.dueDate)
            return item.dueDate;
        if (item.hasDate === false)
            return null;
        return item.date ?? null;
    }

    function _dateKey(dateValue) {
        if (!dateValue)
            return "";
        if (dateValue instanceof Date)
            return isNaN(dateValue.getTime()) ? "" : Qt.formatDate(dateValue, "yyyy-MM-dd");
        const s = String(dateValue).trim();
        if (/^\d{4}-\d{2}-\d{2}$/.test(s))
            return s;
        // A full ISO timestamp is a moment: take its local day, not the UTC prefix.
        if (/^\d{4}-\d{2}-\d{2}T/.test(s)) {
            const parsed = new Date(s);
            if (!isNaN(parsed.getTime()) && /Z|[+-]\d{2}:?\d{2}$/.test(s))
                return Qt.formatDate(parsed, "yyyy-MM-dd");
            return s.slice(0, 10);
        }
        return "";
    }

    // Due moment as a local Date (midnight for date-only), or null.
    function dueOf(item) {
        const raw = root._rawDue(item);
        if (!raw)
            return null;
        if (raw instanceof Date)
            return isNaN(raw.getTime()) ? null : raw;
        const s = String(raw).trim();
        const m = /^(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}):(\d{2}))?/.exec(s);
        if (!m)
            return null;
        if (/T/.test(s) && /Z|[+-]\d{2}:?\d{2}$/.test(s)) {
            const parsed = new Date(s);
            return isNaN(parsed.getTime()) ? null : parsed;
        }
        return new Date(Number(m[1]), Number(m[2]) - 1, Number(m[3]), Number(m[4] ?? 0), Number(m[5] ?? 0));
    }

    // True when the due carries a time of day (not midnight, not date-only).
    function hasDueTime(item) {
        const raw = root._rawDue(item);
        const s = raw instanceof Date ? "" : String(raw ?? "");
        if (raw instanceof Date)
            return raw.getHours() !== 0 || raw.getMinutes() !== 0;
        const due = root.dueOf(item);
        return /T\d{2}:\d{2}/.test(s) && !!due && (due.getHours() !== 0 || due.getMinutes() !== 0);
    }

    // ── Index ───────────────────────────────────────────────────────────
    function _rebuildIndex() {
        const map = {};
        for (let i = 0; i < root.list.length; i++) {
            const item = root.list[i];
            if (!item)
                continue;
            const entry = Object.assign({ originalIndex: i }, item);
            const key = root._dateKey(root._rawDue(item));
            if (!key)
                continue;
            if (!map[key])
                map[key] = [];
            map[key].push(entry);
        }
        root.tasksByDay = map;
    }

    function getTasksByDate(date) {
        const key = root._dateKey(date);
        return key ? (root.tasksByDay[key] ?? []) : [];
    }

    function getOverdueTasks(referenceDate = new Date()) {
        const refKey = root._dateKey(referenceDate);
        if (!refKey)
            return [];
        const out = [];
        for (let i = 0; i < root.list.length; i++) {
            const item = root.list[i];
            if (!item || item.done)
                continue;
            const key = root._dateKey(root._rawDue(item));
            if (key && key < refKey)
                out.push(Object.assign({ originalIndex: i }, item));
        }
        return out;
    }

    function getUndatedTasks() {
        const out = [];
        for (let i = 0; i < root.list.length; i++) {
            const item = root.list[i];
            if (!item || item.done)
                continue;
            if (!root._dateKey(root._rawDue(item)))
                out.push(Object.assign({ originalIndex: i }, item));
        }
        return out;
    }

    function itemById(id) {
        const wanted = String(id ?? "");
        return wanted ? (root.list.find(item => String(item?.id ?? "") === wanted) ?? null) : null;
    }

    function _indexOf(taskOrIdOrIndex) {
        if (typeof taskOrIdOrIndex === "number")
            return taskOrIdOrIndex >= 0 && taskOrIdOrIndex < root.list.length ? taskOrIdOrIndex : -1;
        const id = typeof taskOrIdOrIndex === "string" ? taskOrIdOrIndex : String(taskOrIdOrIndex?.id ?? "");
        if (id)
            return root.list.findIndex(item => String(item?.id ?? "") === id);
        const index = Number(taskOrIdOrIndex?.originalIndex);
        return Number.isInteger(index) && index >= 0 && index < root.list.length ? index : -1;
    }

    // ── Ids ─────────────────────────────────────────────────────────────
    function newLocalId() {
        return "local-" + Date.now().toString(36) + "-" + Math.random().toString(36).slice(2, 8);
    }

    function _hash(text) {
        let h = 5381;
        for (let i = 0; i < text.length; i++)
            h = ((h * 33) ^ text.charCodeAt(i)) >>> 0;
        return h.toString(36);
    }

    function _withStableIds(items) {
        let changed = false;
        const seen = {};
        const out = items.map(item => {
            if (!item || typeof item !== "object")
                return item;
            let id = String(item.id ?? "");
            if (!id || seen[id]) {
                let base = "local-" + root._hash(String(item.createdAt ?? "") + "|" + String(item.content ?? ""));
                id = base;
                for (let n = 2; seen[id]; n++)
                    id = base + "-" + n;
                changed = true;
                seen[id] = true;
                return Object.assign({}, item, { id: id });
            }
            seen[id] = true;
            return item;
        });
        return { items: out, changed: changed };
    }

    // ── Serialisation (same schema the shell's normalizeTask reads) ─────
    function _dueFields(dueDate) {
        if (dueDate === undefined)
            return {};
        if (!dueDate)
            return { date: null, hasDate: false, dueDate: null };
        let text = "";
        if (dueDate instanceof Date)
            text = (dueDate.getHours() || dueDate.getMinutes())
                ? Qt.formatDateTime(dueDate, "yyyy-MM-ddTHH:mm")
                : Qt.formatDate(dueDate, "yyyy-MM-dd");
        else
            text = String(dueDate).trim();
        return /^\d{4}-\d{2}-\d{2}/.test(text) ? { date: text, hasDate: true, dueDate: text } : {};
    }

    function _save() {
        if (root.remote)
            return;
        todoFile.setText(JSON.stringify(root.list));
    }

    function _shell(method, args) {
        Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "todo", "callJson",
            JSON.stringify({ m: String(method), a: args ?? [] })]);
    }

    function _commit(next) {
        root.list = next;
        root._rebuildIndex();
        root._save();
    }

    // ── Writes ──────────────────────────────────────────────────────────
    property var _pendingRemote: []
    // Remote tasks completed in this session, by id (see setDone).
    property var _doneHere: ({})

    // Accepts the legacy (content, dueDate, priority) or a task object. Returns the id.
    function addItem(content, dueDate = null, priority = 0) {
        if (content && typeof content === "object")
            return root.addItemFull(content);
        return root.addItemFull({ content: content, dueDate: dueDate, priority: priority });
    }

    function addItemFull(fields) {
        const text = String(fields?.content ?? fields?.title ?? "").trim();
        if (!text)
            return "";
        const id = root.newLocalId();
        const item = Object.assign({
            id: id,
            content: text,
            done: fields?.done === true,
            notes: String(fields?.notes ?? ""),
            priority: Number(fields?.priority) || 0,
            tags: Array.isArray(fields?.tags) ? fields.tags : [],
            createdAt: new Date().toISOString()
        }, root._dueFields(fields?.dueDate ?? fields?.date ?? null));
        const next = Array.from(root.list);
        next.push(item);
        root._commit(next);
        if (root.remote) {
            root._pendingRemote = root._pendingRemote.concat([{ id: id, content: text }]);
            root._shell("addItem", [{ content: text, dueDate: item.dueDate, notes: item.notes, priority: item.priority }]);
        }
        return id;
    }

    function _pendingOf(id) {
        return root._pendingRemote.find(pending => pending.id === String(id)) ?? null;
    }

    function updateItem(id, patch) {
        const index = root._indexOf(id);
        if (index < 0 || !patch)
            return false;
        const changes = Object.assign({}, patch);
        const dueChange = "dueDate" in changes ? root._dueFields(changes.dueDate) : {};
        delete changes.dueDate;
        const next = Array.from(root.list);
        next[index] = Object.assign({}, next[index], changes, dueChange);
        root._commit(next);
        const pendingEdit = root.remote ? root._pendingOf(next[index].id) : null;
        if (pendingEdit) {
            // Not on the provider yet: replay once it answers with the real id.
            pendingEdit.patch = Object.assign({}, pendingEdit.patch ?? {}, changes, "dueDate" in dueChange ? { dueDate: dueChange.dueDate } : {});
        } else if (root.remote) {
            const remoteChanges = {};
            if ("content" in changes)
                remoteChanges.content = changes.content;
            if ("notes" in changes)
                remoteChanges.notes = changes.notes;
            if ("priority" in changes)
                remoteChanges.priority = changes.priority;
            if ("dueDate" in dueChange)
                remoteChanges.dueDate = dueChange.dueDate;
            if (Object.keys(remoteChanges).length > 0)
                root._shell("updateItem", [String(next[index].id), remoteChanges]);
        }
        return true;
    }

    function setDone(id, done) {
        const index = root._indexOf(id);
        if (index < 0)
            return false;
        const next = Array.from(root.list);
        const value = done === true;
        const patch = { done: value };
        if (value)
            patch.completedAt = new Date().toISOString();
        next[index] = Object.assign({}, next[index], patch);
        if (!value)
            delete next[index].completedAt;
        root._commit(next);
        if (root.remote) {
            const key = String(next[index].id);
            // A provider drops completed tasks from its list: keep them here,
            // done, for the rest of the session so they can be seen and undone.
            const kept = Object.assign({}, root._doneHere);
            if (value)
                kept[key] = next[index];
            else
                delete kept[key];
            root._doneHere = kept;
            const pendingDone = root._pendingOf(key);
            if (pendingDone)
                pendingDone.done = value;
            else
                root._shell(value ? "markDone" : "markUnfinished", [key]);
        }
        return true;
    }

    function markDone(taskOrIndex) {
        const index = root._indexOf(taskOrIndex);
        if (index < 0)
            return false;
        const id = root.list[index]?.id;
        return id ? root.setDone(String(id), true) : false;
    }

    function markUnfinished(taskOrIndex) {
        const index = root._indexOf(taskOrIndex);
        if (index < 0)
            return false;
        const id = root.list[index]?.id;
        return id ? root.setDone(String(id), false) : false;
    }

    function deleteItem(id) {
        const index = root._indexOf(id);
        if (index < 0)
            return false;
        const removed = root.list[index];
        const next = Array.from(root.list);
        next.splice(index, 1);
        root._commit(next);
        if (root.remote)
            root._shell("deleteItem", [String(removed?.id ?? "")]);
        return true;
    }

    // ── Loading ─────────────────────────────────────────────────────────
    function _adoptLocal(text) {
        let parsed = [];
        try {
            parsed = JSON.parse(text);
        } catch (e) {
            parsed = [];
        }
        const stable = root._withStableIds(Array.isArray(parsed) ? parsed : []);
        root.list = stable.items;
        root._rebuildIndex();
        if (stable.changed)
            root._save();
    }

    function _adoptRemote(text) {
        let parsed = null;
        try {
            parsed = JSON.parse(text);
        } catch (e) {
            root.remoteStale = true;
            return;
        }
        const tasks = Array.isArray(parsed?.tasks) ? parsed.tasks : (Array.isArray(parsed) ? parsed : []);
        if (parsed?.provider && parsed.provider !== root.provider) {
            root.remoteStale = true;
            return;
        }
        const before = new Set(root.list.map(item => String(item?.id ?? "")));
        // Items created here still carry their temporary id until the provider
        // answers; match them by content and hand the real id over.
        const still = [];
        for (const pending of root._pendingRemote) {
            const match = tasks.find(task => String(task?.content ?? "") === pending.content && !before.has(String(task?.id ?? "")));
            if (match && match.id) {
                const realId = String(match.id);
                if (pending.patch && Object.keys(pending.patch).length > 0)
                    root._shell("updateItem", [realId, pending.patch]);
                if (pending.done === true)
                    root._shell("markDone", [realId]);
                if (pending.done === true || pending.patch)
                    Object.assign(match, pending.patch ?? {}, root._dueFields(pending.patch?.dueDate), pending.done === true ? { done: true } : {});
                if (root._doneHere[pending.id]) {
                    const kept = Object.assign({}, root._doneHere);
                    kept[realId] = Object.assign({}, kept[pending.id], { id: realId });
                    delete kept[pending.id];
                    root._doneHere = kept;
                }
                root.idRemapped(pending.id, realId);
            } else
                still.push(pending);
        }
        root._pendingRemote = still;
        const kept = root.list.filter(item => still.some(pending => pending.id === item?.id));
        const live = tasks.filter(task => task && task.id);
        const liveIds = new Set(live.map(task => String(task.id)));
        // Done here and gone from the provider's open list: still shown, done.
        const done = Object.keys(root._doneHere).filter(id => !liveIds.has(id) && !kept.some(item => item?.id === id))
            .map(id => Object.assign({}, root._doneHere[id], { done: true }));
        // Reopened elsewhere (back in the open list): forget the local copy.
        if (Object.keys(root._doneHere).some(id => liveIds.has(id) && live.find(task => String(task.id) === id)?.done !== true)) {
            const keep = Object.assign({}, root._doneHere);
            for (const id of Object.keys(keep))
                if (liveIds.has(id)) delete keep[id];
            root._doneHere = keep;
        }
        root.list = live.concat(kept).concat(done);
        root.remoteStale = false;
        root._rebuildIndex();
    }

    FileView {
        id: todoFile
        path: root.remote ? "" : Qt.resolvedUrl(Directories.todoPath)
        watchChanges: true
        atomicWrites: true
        onFileChanged: reload()
        onLoaded: root._adoptLocal(todoFile.text())
        onLoadFailed: {
            root.list = [];
            root._rebuildIndex();
        }
    }

    FileView {
        id: remoteFile
        path: root.remote ? Directories.todoRemoteCachePath : ""
        watchChanges: true
        __printErrors: false
        onFileChanged: reload()
        onLoaded: root._adoptRemote(remoteFile.text())
        onLoadFailed: {
            root.remoteStale = true;
            // Ask the shell to write the snapshot; it does on every list change too.
            root._shell("writeCache", []);
        }
    }
}
