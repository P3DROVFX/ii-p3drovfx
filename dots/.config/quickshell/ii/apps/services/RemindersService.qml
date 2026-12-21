pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import "./reminders/RemindersLogic.js" as Logic

/**
 * Slim RemindersService bridge for standalone apps (Calendar + Clock):
 * reads the shell's reminders.json directly and forwards all mutations via IPC
 * to the running shell's RemindersService.
 */
Singleton {
    id: root

    readonly property var settings: Config.options?.clockApp?.reminders ?? ({})
    readonly property string defaultAlert: String(settings.defaultAlert ?? "light")
    readonly property string allDayTime: String(settings.allDayTime ?? "09:00")
    readonly property int snoozeMinutes: Number(settings.snoozeMinutes ?? 5)
    readonly property int autoSilenceMinutes: Number(settings.autoSilenceMinutes ?? 1)
    readonly property int catchUpMinutes: Number(settings.catchUpMinutes ?? 10)
    readonly property int autoDeleteCompletedDays: Number(settings.autoDeleteCompletedDays ?? 0)
    readonly property int trashDays: Number(settings.trashDays ?? 30)

    property var reminders: []
    property var categories: []
    property var recent: []
    property var _items: reminders

    readonly property var liveReminders: root.reminders.filter(item => item && !item.trashedAt)
    readonly property var trashed: root.reminders.filter(item => item && Boolean(item.trashedAt))
    readonly property int activeCount: root.liveReminders.filter(item => !item.completed).length
    readonly property var nextAlert: null

    function _call(method, args) {
        Quickshell.execDetached([
            "qs", "-c", "ii", "ipc", "call", "reminders", "callJson",
            JSON.stringify({ m: String(method), a: args ?? [] })
        ]);
        remindersReloadTimer.restart();
    }

    Timer {
        id: remindersReloadTimer
        interval: 250
        repeat: false
        onTriggered: remindersFile.reload()
    }

    function reminder(id) {
        const key = String(id ?? "");
        return root.reminders.find(item => item && String(item.id ?? "") === key) ?? null;
    }

    function category(id) {
        const key = String(id ?? "");
        return root.categories.find(c => c && String(c.id ?? "") === key) ?? null;
    }

    function categoryName(id) {
        const c = root.category(id);
        return c ? String(c.name ?? id) : Translation.tr("Uncategorised");
    }

    function categoryOrder(id) {
        const idx = root.categories.findIndex(c => c && String(c.id ?? "") === String(id ?? ""));
        return idx >= 0 ? idx : 9999;
    }

    function levelOf(item) {
        const lvl = String(item?.alert ?? "default");
        return lvl === "default" ? root.defaultAlert : lvl;
    }

    function isOverdue(item, now) {
        if (!item || item.completed || !item.schedule?.date)
            return false;
        const ref = now instanceof Date ? now : new Date();
        if (typeof Logic.isOverdue === "function")
            return Logic.isOverdue(item, ref, root.allDayTime);
        return false;
    }

    function whenText(item, now) {
        if (!item)
            return "";
        const ref = now instanceof Date ? now : new Date();
        if (typeof Logic.whenText === "function")
            return Logic.whenText(item, ref, root.allDayTime);
        return String(item.schedule?.date ?? "");
    }

    function repeatText(item) {
        if (!item)
            return "";
        if (typeof Logic.repeatText === "function")
            return Logic.repeatText(item);
        return "";
    }

    // Calendar timetable projection API
    function timetableItems(fromDate, toDate) {
        if (!(fromDate instanceof Date) || !(toDate instanceof Date))
            return [];
        const fromMs = fromDate.getTime();
        const toMs = toDate.getTime();
        const out = [];
        for (const item of root.liveReminders) {
            if (!item || item.completed || item.archived)
                continue;
            const dueRaw = item.dueAt ?? item.nextTriggerAt ?? item.scheduledAt ?? item.dueDate;
            if (!dueRaw)
                continue;
            const dt = new Date(dueRaw);
            if (isNaN(dt.getTime()))
                continue;
            const ms = dt.getTime();
            if (ms < fromMs || ms >= toMs)
                continue;
            out.push({
                id: String(item.id ?? ""),
                title: String(item.title ?? item.content ?? ""),
                content: String(item.title ?? item.content ?? ""),
                notes: String(item.notes ?? item.description ?? ""),
                date: dt,
                startDate: dt,
                allDay: Boolean(item.allDay),
                priority: Number(item.priority ?? 0),
                reminderItem: true
            });
        }
        return out;
    }

    function completeTask(id) {
        const cleanId = String(id ?? "").trim();
        if (!cleanId)
            return;
        Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "reminders", "complete", cleanId]);
    }

    // Clock Reminders tab IPC forwards
    function create(data) { _call("create", [data]); return ""; }
    function update(id, patch) { _call("update", [id, patch]); }
    function toggleComplete(id) { _call("toggleComplete", [id]); }
    function completeMany(ids, done) { _call("completeMany", [ids, done]); }
    function trash(ids) { _call("trash", [ids]); }
    function restoreFromTrash(ids) { _call("restoreFromTrash", [ids]); }
    function deleteForever(ids) { _call("deleteForever", [ids]); }
    function emptyTrash() { _call("emptyTrash", []); }
    function clearCompleted() { _call("clearCompleted", []); }
    function duplicate(id) { _call("duplicate", [id]); }
    function setImportant(ids, value) { _call("setImportant", [ids, value]); }
    function move(ids, categoryId) { _call("move", [ids, categoryId]); }
    function toggleChecklistItem(id, index) { _call("toggleChecklistItem", [id, index]); }
    function addCategory(name, color, icon) { _call("addCategory", [name, color, icon]); return ""; }
    function updateCategory(id, patch) { _call("updateCategory", [id, patch]); }
    function deleteCategory(id) { _call("deleteCategory", [id]); }
    function moveCategory(id, delta) { _call("moveCategory", [id, delta]); }
    function importImage(path, callback) { if (typeof callback === "function") callback(path); }

    FileView {
        id: remindersFile
        path: Qt.resolvedUrl(Directories.remindersPath)
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const parsed = JSON.parse(remindersFile.text());
                if (Array.isArray(parsed)) {
                    root.reminders = parsed;
                    root.categories = [];
                    root.recent = [];
                } else if (parsed && typeof parsed === "object") {
                    root.reminders = Array.isArray(parsed.reminders) ? parsed.reminders
                        : (Array.isArray(parsed.items) ? parsed.items : []);
                    root.categories = Array.isArray(parsed.categories) ? parsed.categories : [];
                    root.recent = Array.isArray(parsed.recent) ? parsed.recent : [];
                }
            } catch (e) {
                root.reminders = [];
            }
        }
        onLoadFailed: root.reminders = []
    }
}
