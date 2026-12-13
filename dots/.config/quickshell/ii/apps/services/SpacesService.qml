pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import "../modules/common/functions/SpaceLogic.js" as Logic

// Application-facing projection. StudyService owns the single persisted link graph.
Singleton {
    id: root
    readonly property var spaces: StudyService.activeSpaces
    readonly property var graph: Logic.index(StudyService.data)
    readonly property var modes: (Config.options?.modes?.modes ?? []).map(m => ({ id: m.id, name: m.name, icon: m.icon || "tune" }))
    readonly property bool modesEnabled: !!Config.options?.modes?.enable && (Config.options?.calendar?.dashboard?.automations ?? true)
    Component.onCompleted: StudyService.activate()

    readonly property var session: Persistent.states?.timer?.spaceSession ?? null
    property string pendingSummary: ""
    readonly property bool sessionBusy: request.running || !!root.pendingSummary
    property string sessionError: ""
    signal sessionAccepted(string action)

    // Keep the finished session recoverable until its log has reached disk.
    function saveSummary(spaceId, entry): void {
        if (root.sessionBusy || root.session?.id !== entry.id || !root.session?.end) return;
        root.sessionError = "";
        root.pendingSummary = entry.id;
        StudyService.update(next => {
            const space = next.spaces.find(s => s.id === spaceId);
            if (space)
                space.sessionHistory = [entry].concat((space.sessionHistory ?? []).filter(h => h.id !== entry.id));
        });
    }

    Connections {
        target: StudyService
        function onWriteFinished(success) {
            const id = root.pendingSummary;
            if (!id) return;
            root.pendingSummary = "";
            if (success && StudyService.spaceById(root.session?.spaceId ?? "")?.sessionHistory?.some(h => h.id === id))
                root.sessionCommand("acknowledge", id);
            else
                root.sessionError = Translation.tr("Could not save the session summary.");
        }
    }

    function sessionCommand(action, payload): void {
        if (request.running) return;
        root.sessionError = "";
        request.action = action;
        request.command = ["qs", "-c", "ii", "ipc", "call", "spaceSession", action, payload];
        request.running = true;
    }

    Process {
        id: request
        property string action
        stdout: StdioCollector {}
        onExited: code => {
            const reply = stdout.text.trim();
            if (code === 0 && reply === "ok")
                root.sessionAccepted(action);
            else
                root.sessionError = reply === "timer" ? Translation.tr("A Pomodoro is already active.")
                    : Translation.tr("Could not update the session. Check the shell and try again.");
            Persistent.scheduleReload();
        }
    }

    function inheritedModes(uid): var {
        const ids = new Set();
        for (const space of root.spacesFor({ type: "event", id: "uid:" + uid }))
            for (const id of space.modeIds ?? []) ids.add(id);
        return Array.from(ids);
    }

    function eventModes(uid: string): var {
        return Logic.modeIds(root.graph, uid);
    }

    function focusPlan(event): var {
        return Logic.focusPlan(root.graph, event, Math.round(TimerService.focusTime / 60), Math.round(TimerService.breakTime / 60));
    }

    function spacesFor(ref): var {
        if (!ref) return [];
        if (ref.type === "space") return root.spaces.filter(s => s.id === ref.id);
        if (ref.type === "event" || ref.type === "task") {
            const set = ref.type === "event" ? root.graph.events[Logic.uid(ref.id)] : root.graph.members[ref.id];
            return root.spaces.filter(s => set?.has(s.id));
        }
        const ids = StudyService.linksOfType(ref, "space").map(s => s.id);
        return root.spaces.filter(s => ids.includes(s.id));
    }

    function noteIds(space): var {
        const ids = new Set();
        const addNotes = ref => StudyService.linksOfType(ref, "note").forEach(n => ids.add(n.id));
        addNotes({ type: "space", id: space.id });
        for (const id in root.graph.members)
            if (root.graph.members[id].has(space.id)) addNotes({ type: "task", id });
        for (const key in root.graph.events)
            if (root.graph.events[key].has(space.id)) addNotes({ type: "event", id: "uid:" + key });
        return ids;
    }

    function notesFor(space): var {
        if (!space) return [];
        const ids = root.noteIds(space);
        return NotesService.notes.filter(note => ids.has(note.id) || (space.notebookId && note.notebookId === space.notebookId))
            .sort((a,b) => Number(!!b.pinned) - Number(!!a.pinned) || b.modified - a.modified);
    }

    function tasksFor(space): var {
        return space ? Todo.list.filter(task => root.graph.members[task.id]?.has(space.id)) : [];
    }

    function noteOptions(space, section): var {
        if (!space) return {};
        const book = NotesService.notebooks.find(b => b.id === space.notebookId);
        if (!book) return {};
        return { notebookId: book.id, sectionId: book.sections.find(s => s.id === section)?.id ?? book.sections[0]?.id ?? "" };
    }

    function createNote(space, fields, section): string {
        const id = NotesService.createNote(Object.assign({}, root.noteOptions(space, section), fields));
        if (id && space)
            StudyService.link({ type: "space", id: space.id }, { type: "note", id });
        return id;
    }

    function choices(forFocus): var {
        const result = [];
        if (forFocus)
            for (const space of root.spaces)
                result.push({ ref: { type: "space", id: space.id }, title: space.name, icon: space.icon });
        const steps = {};
        for (const space of root.spaces)
            for (const step of space.steps)
                if (step.taskId) steps[step.taskId] = space.name;
        const tasks = Todo.list.filter(t => !t.done).map(t => ({
            ref: { type: "task", id: t.id }, title: steps[t.id] ? steps[t.id] + " · " + t.content : t.content,
            icon: steps[t.id] ? "route" : "task_alt"
        }));
        const items = forFocus ? NotesService.notes.filter(n => !n.locked).map(n => ({
            ref: { type: "note", id: n.id }, title: n.title || Translation.tr("Untitled note"), icon: "description"
        })) : CalendarService.visibleEvents.filter(e => e.uid && e.endDate >= new Date()).map(e => ({
            ref: { type: "event", id: StudyService.eventIdOf(e) }, title: Qt.formatDateTime(e.startDate, "dd MMM hh:mm") + " · " + (e.content || e.summary), icon: "event"
        }));
        for (let i = 0; i < Math.max(tasks.length, items.length); ++i) {
            if (tasks[i]) result.push(tasks[i]);
            if (items[i]) result.push(items[i]);
        }
        return result;
    }

    function describe(ref): var {
        if (ref.type === "space") return { icon: "workspaces", title: StudyService.spaceById(ref.id)?.name || Translation.tr("Space") };
        if (ref.type === "task") return { icon: "task_alt", title: Todo.itemById(ref.id)?.content || Translation.tr("Task") };
        if (ref.type === "event") {
            const event = CalendarService.visibleEvents.find(e => e.uid === Logic.uid(ref.id));
            return { icon: "event", title: event?.content || event?.summary || Translation.tr("Event"), event };
        }
        if (ref.type === "habit") return { icon: "repeat", title: StudyService.habitById(ref.id)?.name || Translation.tr("Habit") };
        if (ref.type === "note") return { icon: "description", title: NotesService.notes.find(n => n.id === ref.id)?.title || Translation.tr("Note") };
        return { icon: "folder", title: ref.id.split("/").pop() };
    }

    function openItem(ref): void {
        const ipc = ["qs", "-c", "ii", "ipc", "call"];
        if (ref.type === "space") root.openSpace(ref.id);
        else if (ref.type === "task") Quickshell.execDetached(ipc.concat(["calendar", "openTask", ref.id]));
        else if (ref.type === "note") Quickshell.execDetached(ipc.concat(["notes", "openNote", ref.id]));
        else if (ref.type === "event") {
            const event = root.describe(ref).event;
            if (event) Quickshell.execDetached(ipc.concat(["calendar", "openDate", Qt.formatDate(event.startDate, "yyyy-MM-dd")]));
        } else if (ref.type === "file" || ref.type === "folder") Qt.openUrlExternally("file://" + ref.id);
    }

    function openSpace(id: string): void {
        Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "calendar", "openSpace", id]);
    }
}
