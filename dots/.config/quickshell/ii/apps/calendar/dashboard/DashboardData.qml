import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.calendar.dashboard
import qs.calendar.dashboard.links
import "DashboardLogic.js" as Logic

/**
 * Everything the Dashboard shows, derived once per change of its sources
 * (Todo, StudyService, CalendarService, the minute clock) instead of per
 * delegate. Also the one place that writes tasks: Todo for content/done/due,
 * study.json for status, board, space and the rest of the metadata.
 */
QtObject {
    id: root

    property date now: new Date()
    readonly property date today: new Date(root.now.getFullYear(), root.now.getMonth(), root.now.getDate())
    readonly property string todayKey: Logic.dateKey(root.today)
    // One of the sections' models is enough to merge the events' links.
    property bool syncsLinks: true
    readonly property int firstDay: DashboardFormat.firstDayJs

    // ── People & dates ──────────────────────────────────────────────────
    // [{ entry, date, days, years }] soonest first; holidays come as entries of
    // kind "holiday", which only the Life section knows.
    readonly property var dates: SpecialDates.upcoming(root.today)
    readonly property var holidays: {
        if (!(Config.options?.calendar?.holidays?.enable ?? false))
            return [];
        const last = Logic.dateKey(Logic.addDays(root.today, 365));
        return Object.keys(Holidays.byDayKey).filter(key => key >= root.todayKey && key <= last).sort().map(key => {
            const holiday = Holidays.byDayKey[key][0];
            const parts = key.split("-").map(Number);
            const date = new Date(parts[0], parts[1] - 1, parts[2]);
            return { entry: { id: "holiday:" + key, kind: "holiday", title: holiday.localName || holiday.name || "", contactId: "" },
                     date: date, days: Logic.dayDiff(root.today, date), years: -1 };
        });
    }

    function dateIcon(kind: string): string {
        return kind === "holiday" ? "flag" : SpecialDates.iconFor(kind);
    }

    function dateKindName(kind: string): string {
        return kind === "holiday" ? Translation.tr("Holiday") : SpecialDates.kindName(kind);
    }

    function dateLabel(item): string {
        return item.entry.kind === "holiday" ? item.entry.title : SpecialDates.label(item.entry, item.years);
    }

    // "Today", "Tomorrow", "12 days".
    function daysAway(days: int): string {
        return days === 0 ? Translation.tr("Today") : days === 1 ? Translation.tr("Tomorrow") : DashboardFormat.daysText(days);
    }

    // ── Events ──────────────────────────────────────────────────────────
    function isExcludedEvent(event): bool {
        const source = String(event?.source ?? "");
        return source === "birthday" || source === "sports" || event?.allDay === true;
    }

    readonly property var todayEvents: {
        void CalendarService.snapshotRevision;
        return (CalendarService.eventsForDay(root.today) ?? []).filter(event => event && !root.isExcludedEvent(event));
    }
    readonly property var nextToday: Logic.nextUp(root.todayEvents, root.now, root.isExcludedEvent)
    // Nothing left today: the hero shows the first event of the next 7 days
    // (counting down in days) instead of an empty "free day".
    readonly property var next: {
        if (root.nextToday.event)
            return root.nextToday;
        void CalendarService.snapshotRevision;
        const upcoming = root.eventsBetween(Logic.addDays(root.today, 1), Logic.addDays(root.today, 7))
            .filter(event => event.startDate instanceof Date && event.startDate > root.now)
            .sort((a, b) => a.startDate - b.startDate);
        return upcoming.length > 0 ? { event: upcoming[0], ongoing: false, later: [], upcoming: true } : root.nextToday;
    }
    // Today's events carry links made in the EventSidebar; merge them in.
    onTodayEventsChanged: if (root.syncsLinks) root._linkSync.restart()
    property Timer _linkSync: Timer {
        interval: 400
        onTriggered: root.todayEvents.slice(0, 12).forEach(event => StudyService.syncEventLinks(event))
    }
    readonly property bool calendarError: CalendarService.lastCalendarSyncError.length > 0 && !CalendarService.khalAvailable

    function eventsBetween(from, to): var {
        const out = [];
        for (let day = from; Logic.dayDiff(day, to) >= 0; day = Logic.addDays(day, 1))
            out.push(...(CalendarService.eventsForDay(day) ?? []).filter(event => event && !root.isExcludedEvent(event)));
        return out;
    }

    function eventById(eventId: string): var {
        const parsed = StudyService.parseEventId(eventId);
        if (!parsed)
            return null;
        const events = CalendarService.visibleEvents ?? [];
        if (parsed.recurrenceId) {
            const exact = events.find(event => event?.uid === parsed.uid && String(event.recurrenceId ?? "") === parsed.recurrenceId);
            if (exact)
                return exact;
        }
        // The series: its next occurrence from today, else the latest one.
        const series = events.filter(event => event?.uid === parsed.uid)
            .sort((a, b) => a.startDate.getTime() - b.startDate.getTime());
        return series.find(event => event.endDate.getTime() >= root.now.getTime()) ?? series[series.length - 1] ?? null;
    }

    // Links of an event: the series key plus, for a recurring one, its occurrence key.
    function eventRefs(event): var {
        void StudyService.revision;
        if (!event?.uid)
            return [];
        const keys = [StudyService.eventIdOf(event)];
        if (event.recurrenceId)
            keys.push(keys[0] + "@" + event.recurrenceId);
        const seen = {};
        const out = [];
        for (const id of keys) {
            for (const ref of StudyService.linksOf({ type: "event", id: id })) {
                const key = ref.type + ":" + ref.id;
                if (!seen[key]) {
                    seen[key] = true;
                    out.push(ref);
                }
            }
        }
        return out;
    }

    function eventSpace(event): var {
        const ref = root.eventRefs(event).find(item => item.type === "space");
        return ref ? StudyService.spaceById(ref.id) : SpacesService.spacesFor({ type: "event", id: StudyService.eventIdOf(event) })[0] ?? null;
    }

    function eventHabit(event): var {
        const ref = root.eventRefs(event).find(item => item.type === "habit");
        return ref ? StudyService.habitById(ref.id) : null;
    }

    function eventIcon(event): string {
        return root.eventSpace(event)?.icon || root.eventHabit(event)?.icon || "event";
    }

    // Focus automation of an event: a focus link, a linked task with focus on,
    // or a linked habit with its pomodoro automation.
    function eventHasFocus(event): bool {
        const local = StudyService.data.eventSettings["uid:" + event.uid]?.focus;
        if (local?.disabled || local?.skipAt === event.startDate?.getTime()) return false;
        const refs = root.eventRefs(event);
        if (refs.some(ref => ref.type === "focus"))
            return true;
        if (refs.some(ref => ref.type === "task" && StudyService.taskMeta[ref.id]?.focus?.enabled === true && StudyService.parseEventId(StudyService.taskMeta[ref.id].focus.eventKey)?.uid === event.uid))
            return true;
        const habit = root.eventHabit(event);
        return habit?.automations?.pomodoro === true;
    }

    function eventTitle(event): string {
        return String(event?.content || event?.summary || Translation.tr("Untitled event"));
    }

    // "Aula · 14:00–15:30 · Sala B12"
    function eventMeta(event): string {
        const parts = [];
        const cats = event?.categories;
        const category = cats && typeof cats === "object" ? String(cats[0] ?? "") : String(cats ?? "").split(",")[0];
        if (category.trim().length > 0)
            parts.push(category.trim());
        parts.push(DashboardFormat.timeRange(event.startDate, event.endDate));
        if (String(event?.location ?? "").length > 0)
            parts.push(event.location);
        return parts.join(" · ");
    }

    // The line under a later event: where, and what hangs on it.
    function laterMeta(event): string {
        const habit = root.eventHabit(event);
        if (habit) {
            const week = root.habitWeek(habit);
            return Translation.tr("Habit · %1 of %2 this week").arg(week.done).arg(week.total);
        }
        const parts = [];
        if (String(event?.location ?? "").length > 0)
            parts.push(event.location);
        const tasks = root.eventRefs(event).filter(ref => ref.type === "task").length;
        if (tasks > 0)
            parts.push(DashboardFormat.plural(tasks, "%1 linked task", "%1 linked tasks"));
        return parts.join(" · ");
    }

    // ── Tasks ───────────────────────────────────────────────────────────
    readonly property var stepSpaces: {
        const byTask = {};
        for (const space of StudyService.activeSpaces)
            for (const step of space.steps)
                if (step.taskId)
                    byTask[step.taskId] = space.id;
        return byTask;
    }

    function normalize(item): var {
        const id = String(item?.id ?? "");
        const done = item?.done === true;
        const meta = StudyService.taskMetaOf(id, done);
        const due = Todo.dueOf(item);
        return {
            id: id,
            content: String(item?.content ?? ""),
            done: done,
            due: due,
            dueKey: due ? Logic.dateKey(due) : "",
            hasTime: Todo.hasDueTime(item),
            priority: Number(item?.priority ?? 0),
            notes: String(item?.notes ?? ""),
            completedAt: item?.completedAt ?? "",
            status: meta.status,
            boardId: meta.boardId ?? null,
            spaceId: meta.spaceId || root.stepSpaces[id] || StudyService.linksOfType({ type: "task", id: id }, "space")[0]?.id || null,
            label: meta.label ?? "",
            subtasks: meta.subtasks ?? [],
            focus: meta.focus ?? null,
            overdue: !done && due !== null && Logic.dayDiff(root.today, due) < 0
        };
    }

    readonly property var tasks: {
        void StudyService.revision;
        return (Todo.list ?? []).filter(item => item && item.id).map(item => root.normalize(item));
    }
    readonly property var tasksById: {
        const map = {};
        for (const task of root.tasks)
            map[task.id] = task;
        return map;
    }
    readonly property var taskGroups: Logic.groupTasks(root.tasks, root.today, root.firstDay)
    readonly property int openCount: root.tasks.filter(task => !task.done).length
    readonly property int todayOpenCount: root.taskGroups.today.filter(task => !task.done).length
    readonly property int overdueCount: root.taskGroups.overdue.length
    // The overview card: today's open tasks, then overdue, then done today; four at most.
    // A light day fills the rest with this week's and then undated open tasks.
    readonly property var overviewTasks: root.taskGroups.today.filter(task => !task.done)
        .concat(root.taskGroups.overdue)
        .concat(root.taskGroups.today.filter(task => task.done))
        .concat((root.taskGroups.week ?? []).filter(task => !task.done))
        .concat((root.taskGroups.undated ?? []).filter(task => !task.done))
        .slice(0, 4)

    function task(id: string): var {
        return root.tasksById[String(id)] ?? null;
    }

    function linkCount(task, type: string): int {
        return StudyService.linksOfType({ type: "task", id: task.id }, type).length;
    }

    // The metadata line of a task row: at most `limit` items, most useful first.
    // [{ icon, text, error }]
    function taskMetaItems(task, limit): var {
        const items = [];
        if (task.done) {
            if (task.completedAt && Logic.dayDiff(root.today, new Date(task.completedAt)) === 0)
                items.push({ icon: "check", text: Translation.tr("Done today") });
        } else if (task.overdue) {
            items.push({ icon: "error", text: Translation.tr("Overdue"), error: true });
        } else if (task.due) {
            const day = DashboardFormat.relativeDay(task.due, root.now);
            items.push({ icon: task.hasTime ? "event" : "schedule", text: task.hasTime ? day + " " + DashboardFormat.time(task.due) : day });
        }
        const refs = StudyService.linksOf({ type: "task", id: task.id });
        const pomodoros = task.focus?.enabled ? Math.max(1, Number(task.focus.cycles ?? 1)) : 0;
        if (pomodoros > 0)
            items.push({ icon: "timer", text: DashboardFormat.plural(pomodoros, "%1 pomodoro", "%1 pomodoros") });
        const subtasks = task.subtasks ?? [];
        if (subtasks.length > 0)
            items.push({ icon: "checklist", text: subtasks.filter(step => step.done).length + "/" + subtasks.length });
        const email = refs.find(ref => ref.type === "email");
        if (email)
            items.push({ icon: "mail", text: LinkResolver.resolve(email).title });
        const notes = refs.filter(ref => ref.type === "note").length;
        if (notes > 0)
            items.push({ icon: "description", text: notes === 1 ? Translation.tr("Linked note") : DashboardFormat.plural(notes, "%1 note", "%1 notes") });
        const folder = refs.find(ref => ref.type === "folder");
        if (folder)
            items.push({ icon: "folder", text: LinkResolver.resolve(folder).title + "/" });
        if (task.overdue && task.due)
            items.splice(1, 0, { icon: "schedule", text: DashboardFormat.relativeDay(task.due, root.now) });
        return items.slice(0, limit ?? 2);
    }

    // Kanban card: { labels, progress (0–1), meta: [{icon, text, error}] }.
    // `full` is the board card: richer metadata, as in Tasks.png.
    function cardInfo(task, full): var {
        const subtasks = task.subtasks ?? [];
        const progress = task.status === "done" ? 1 : subtasks.length > 0 ? subtasks.filter(step => step.done).length / subtasks.length : 0;
        const refs = StudyService.linksOf({ type: "task", id: task.id });
        const ofType = type => refs.filter(ref => ref.type === type);
        const labels = [];
        if (String(task.label ?? "").length > 0)
            labels.push(task.label);
        if (full && task.priority >= 3)
            labels.push(Translation.tr("Priority"));
        const meta = [];
        if (task.status === "done" && task.completedAt)
            meta.push({ icon: "check_circle", text: DashboardFormat.dayMonth(new Date(task.completedAt)) });
        const events = ofType("event");
        if (full && events.length > 0) {
            const info = LinkResolver.resolve(events[0]);
            const event = info.event;
            meta.push({ icon: "event", text: event ? info.title + " " + DashboardFormat.relativeDayTime(event.startDate, root.now) : info.title });
        } else if (events.length > 0) {
            meta.push({ icon: "event", text: String(events.length) });
        }
        const emails = ofType("email");
        if (emails.length > 0)
            meta.push({ icon: "mail", text: full && emails.length === 1 ? LinkResolver.resolve(emails[0]).title : String(emails.length) });
        const notes = ofType("note");
        if (notes.length > 0)
            meta.push({ icon: "description", text: full ? (notes.length === 1 ? LinkResolver.resolve(notes[0]).title : DashboardFormat.plural(notes.length, "%1 note", "%1 notes")) : String(notes.length) });
        const folders = ofType("folder");
        if (folders.length > 0)
            meta.push({ icon: "folder", text: full ? LinkResolver.resolve(folders[0]).title : String(folders.length) });
        const files = ofType("file");
        if (full && files.length > 0)
            meta.push({ icon: "attach_file", text: String(files.length) });
        if (full && task.focus?.enabled) {
            const plan = Logic.focusPlan(task.focus.durationMin ?? 50, 1500, 300);
            meta.push({ icon: "timer", text: plan.cycles + "×" + plan.focusMin });
        }
        if (task.due && task.status !== "done")
            meta.push({ icon: task.overdue ? "error" : "schedule", text: task.overdue ? Translation.tr("Overdue") : DashboardFormat.dayMonth(task.due), error: task.overdue });
        return { labels: labels, label: labels[0] ?? "", progress: progress, meta: meta.slice(0, full ? 4 : 3) };
    }

    function toggleSubtask(taskId: string, index: int): void {
        const current = root.task(taskId);
        if (!current)
            return;
        const subtasks = (current.subtasks ?? []).map(step => Object.assign({}, step));
        if (index < 0 || index >= subtasks.length)
            return;
        subtasks[index].done = !subtasks[index].done;
        StudyService.setTaskMeta(taskId, { subtasks: subtasks });
    }

    // ── Task writes ─────────────────────────────────────────────────────
    function setDone(id: string, done: bool): void {
        Todo.setDone(id, done);
        StudyService.syncDone(id, done);
        const meta = StudyService.taskMeta[id];
        if (meta?.boardId) {
            const status = done ? "done" : (meta.prevStatus || "todo");
            StudyService.placeTask(id, meta.boardId, status, -1);
        }
    }

    function toggleDone(id: string): void {
        const current = root.task(id);
        if (current)
            root.setDone(id, !current.done);
    }

    // fields: { content, due (Date|"YYYY-MM-DD"|null), status, boardId, spaceId, label, notes }
    function createTask(fields): string {
        const id = Todo.addItemFull({ content: fields.content, dueDate: fields.due ?? null, notes: fields.notes ?? "", done: fields.status === "done" });
        if (!id)
            return "";
        const meta = {};
        if (fields.status)
            meta.status = fields.status;
        if (fields.boardId)
            meta.boardId = fields.boardId;
        if (fields.spaceId)
            meta.spaceId = fields.spaceId;
        if (fields.label)
            meta.label = fields.label;
        if (Object.keys(meta).length > 0)
            StudyService.setTaskMeta(id, meta);
        if (fields.boardId)
            StudyService.placeTask(id, fields.boardId, fields.status || "todo", fields.index ?? -1);
        if (fields.spaceId)
            StudyService.link({ type: "task", id: id }, { type: "space", id: fields.spaceId });
        return id;
    }

    function updateTask(id: string, patch): void {
        const todoPatch = {};
        if (patch.content !== undefined)
            todoPatch.content = patch.content;
        if (patch.due !== undefined)
            todoPatch.dueDate = patch.due;
        if (Object.keys(todoPatch).length > 0)
            Todo.updateItem(id, todoPatch);
        const metaPatch = {};
        for (const key of ["label", "subtasks", "focus", "spaceId", "boardId"]) {
            if (patch[key] !== undefined)
                metaPatch[key] = patch[key];
        }
        if (Object.keys(metaPatch).length > 0)
            StudyService.setTaskMeta(id, metaPatch);
        if (patch.status !== undefined)
            root.moveTask(id, patch.status, -1);
    }

    // A status change is a column change: done follows it both ways.
    function moveTask(id: string, status: string, index: int): void {
        const current = root.task(id);
        if (!current)
            return;
        const wasDone = current.done;
        StudyService.placeTask(id, current.boardId ?? "", status, index);
        if (status === "done" && !wasDone)
            Todo.setDone(id, true);
        else if (status !== "done" && wasDone)
            Todo.setDone(id, false);
    }

    function deleteTask(id: string): void {
        Todo.deleteItem(id);
        StudyService.forgetTask(id);
    }

    // ── Boards ──────────────────────────────────────────────────────────
    readonly property var boards: StudyService.boards
    readonly property string boardId: {
        const wanted = String(StudyService.ui.boardId ?? "");
        if (wanted === "none")
            return "none";
        return root.boards.some(board => board.id === wanted) ? wanted : (root.boards[0]?.id ?? (root.tasks.length ? "none" : ""));
    }
    readonly property var board: root.boards.find(item => item.id === root.boardId) ?? null
    readonly property var statuses: ["todo", "doing", "review", "done"]

    function columnName(board, status: string): string {
        const column = (board?.columns ?? []).find(item => item.id === status);
        return column?.name || DashboardFormat.statusName(status);
    }

    // { todo: [task…], doing: […], review: […], done: […] } in the board's order.
    function columnsFor(boardId: string): var {
        const board = root.boards.find(item => item.id === boardId) ?? null;
        const out = { todo: [], doing: [], review: [], done: [] };
        const members = root.tasks.filter(task => boardId === "none" ? !task.boardId : task.boardId === boardId);
        for (const status of root.statuses) {
            const order = board?.order?.[status] ?? [];
            const inColumn = members.filter(task => task.status === status);
            inColumn.sort((a, b) => {
                const ia = order.indexOf(a.id);
                const ib = order.indexOf(b.id);
                if (ia >= 0 && ib >= 0)
                    return ia - ib;
                if (ia >= 0 || ib >= 0)
                    return ia >= 0 ? -1 : 1;
                const da = a.due ? a.due.getTime() : Infinity;
                const db = b.due ? b.due.getTime() : Infinity;
                return da - db;
            });
            out[status] = inColumn;
        }
        return out;
    }

    readonly property var columns: root.columnsFor(root.boardId)
    readonly property int boardCount: root.statuses.reduce((sum, status) => sum + root.columns[status].length, 0)

    function boardTaskCount(boardId: string): int {
        return root.tasks.filter(task => task.boardId === boardId).length;
    }

    // ── Spaces ──────────────────────────────────────────────────────────
    readonly property var spaces: StudyService.activeSpaces

    function spaceRef(id: string): var {
        return { type: "space", id: String(id) };
    }

    function spaceTasks(spaceId: string): var {
        const linked = new Set(StudyService.linksOfType(root.spaceRef(spaceId), "task").map(ref => ref.id));
        for (const step of StudyService.spaceById(spaceId)?.steps ?? [])
            if (step.taskId)
                linked.add(step.taskId);
        const boards = new Set(root.boards.filter(board => board.spaceId === spaceId).map(board => board.id));
        return root.tasks.filter(task => task.spaceId === spaceId || linked.has(task.id) || (!task.spaceId && boards.has(task.boardId)));
    }

    function spaceProgress(space): real {
        return Logic.spaceProgress(space, id => root.task(id)?.done ?? null, root.spaceTasks(space.id));
    }

    function milestoneDate(space): var {
        const at = space?.milestone?.at ? new Date(space.milestone.at) : null;
        return at && !isNaN(at.getTime()) ? at : null;
    }

    function spaceDaysLeft(space): var {
        const at = root.milestoneDate(space);
        return at ? Logic.daysLeft(at, root.now) : null;
    }

    function spaceCounts(space): var {
        const ref = root.spaceRef(space.id);
        const links = StudyService.linksOf(ref);
        const count = type => links.filter(item => item.type === type).length;
        return {
            events: count("event"),
            tasks: root.spaceTasks(space.id).length,
            notes: count("note"),
            files: count("file") + count("folder") + (space.folder ? 1 : 0),
            emails: count("email")
        };
    }

    // Event uids that belong to a space: linked events, step events and the
    // milestone event.
    function spaceEventUids(space): var {
        const events = SpacesService.graph.events;
        const uids = {};
        for (const uid in events)
            if (events[uid].has(space.id)) uids[uid] = true;
        return uids;
    }

    function spaceEvents(space, from, to): var {
        const uids = root.spaceEventUids(space);
        return CalendarService.visibleEvents.filter(event => event?.uid && uids[event.uid] && event.startDate >= from && event.startDate < Logic.addDays(to, 1))
            .sort((a, b) => a.startDate.getTime() - b.startDate.getTime());
    }

    // Upcoming events in the loaded calendar snapshot.
    function spaceUpcoming(space): var {
        void CalendarService.snapshotRevision;
        const now = root.now.getTime();
        return root.spaceEvents(space, root.today, Logic.addDays(root.today, 365)).filter(event => event.endDate.getTime() > now);
    }

    // Minutes of the space's events that already ended (event hours).
    function spaceEventMinutes(space): int {
        void CalendarService.snapshotRevision;
        const created = space.createdAt ? new Date(space.createdAt) : null;
        let from = Logic.addDays(root.today, -120);
        if (created && !isNaN(created.getTime()) && created > from)
            from = Logic.startOfDay(created);
        const now = root.now.getTime();
        return root.spaceEvents(space, from, root.today)
            .filter(event => !event.allDay && event.endDate.getTime() <= now && event.uid !== StudyService.parseEventId(String(space.milestone?.eventKey ?? ""))?.uid)
            .reduce((sum, event) => sum + Math.round((event.endDate - event.startDate) / 60000), 0);
    }

    // The plan: each step with its task, state (done|current|future), due day
    // and the event that hangs on it.
    function spaceSteps(space): var {
        let current = false;
        return (space.steps ?? []).map(step => {
            const task = step.taskId ? root.task(step.taskId) : null;
            const done = task?.done === true;
            let state = "future";
            if (done) {
                state = "done";
            } else if (!current) {
                state = "current";
                current = true;
            }
            const dueText = task ? task.dueKey : step.due || "";
            const due = dueText ? Logic.parseDateKey(String(dueText).slice(0, 10)) : null;
            const eventKey = task ? StudyService.linksOfType({ type: "task", id: task.id }, "event")[0]?.id : null;
            const event = LinkResolver.eventFor(eventKey || step.eventKey || "");
            return { step: step, task: task, state: state, due: due, event: event };
        });
    }

    function spaceNotes(space): var {
        void StudyService.revision;
        void LinkResolver.revision;
        const notes = SpacesService.notesFor(space);
        const cites = {};
        for (const note of notes) {
            const event = StudyService.linksOfType({ type: "note", id: note.id }, "event")[0];
            if (event) cites[note.id] = event;
        }
        return { notes, cites };
    }

    function spaceReminders(space): var {
        void StudyService.revision;
        const ids = {};
        StudyService.linksOfType(root.spaceRef(space.id), "reminder").forEach(ref => ids[ref.id] = true);
        return (RemindersService.liveReminders ?? []).filter(item => ids[String(item.id)] && !item.completed);
    }

    function spaceEmails(space): var {
        void StudyService.revision;
        return StudyService.linksOfType(root.spaceRef(space.id), "email");
    }

    // A 50-min review event at 18:00 on the first day from `day` whose
    // 18:00–18:50 is free (within a week), linked to the space and the task.
    function scheduleReview(space, title: string, taskId: string, day, callback): string {
        let start = null;
        for (let i = 0; i < 7 && !start; i++) {
            const candidate = Logic.addDays(day, i);
            candidate.setHours(18, 0, 0, 0);
            const end = candidate.getTime() + 50 * 60000;
            const busy = (CalendarService.eventsForDay(candidate) ?? []).some(event => !event.allDay && event.startDate.getTime() < end && event.endDate.getTime() > candidate.getTime());
            if (!busy && candidate.getTime() > Date.now())
                start = candidate;
        }
        if (!start) {
            start = Logic.addDays(day, 0);
            start.setHours(18, 0, 0, 0);
        }
        const uid = CalendarService.newEventUid();
        const links = [{ type: "space", id: space.id }];
        if (taskId)
            links.push({ type: "task", id: taskId });
        const ok = CalendarService.createEventFields(CalendarService.defaultCalendar, {
            uid: uid,
            summary: title,
            start: CalendarService.localIso(start, Qt.formatTime(start, "hh:mm")),
            end: CalendarService.localIso(new Date(start.getTime() + 50 * 60000), Qt.formatTime(new Date(start.getTime() + 50 * 60000), "hh:mm")),
            allDay: false,
            links: links
        }, reply => {
            if (reply?.ok)
                CalendarService.notifyShellReload();
            if (callback)
                callback(reply, start);
        });
        if (!ok)
            return "";
        const key = "uid:" + uid;
        StudyService.link({ type: "event", id: key }, root.spaceRef(space.id));
        if (taskId)
            StudyService.link({ type: "event", id: key }, { type: "task", id: taskId });
        return key;
    }

    // Spaces sorted by the nearest upcoming milestone.
    readonly property var spacesByMilestone: root.spaces.slice().sort((a, b) => {
        const da = root.spaceDaysLeft(a);
        const db = root.spaceDaysLeft(b);
        const va = da === null || da < 0 ? Infinity : da;
        const vb = db === null || db < 0 ? Infinity : db;
        return va - vb;
    })

    // ── Habits ──────────────────────────────────────────────────────────
    readonly property var habits: StudyService.activeHabits
    readonly property var habitsToday: root.habits.filter(habit => Logic.isScheduled(habit, root.today))
    readonly property int habitsDoneToday: root.habitsToday.filter(habit => Logic.isDone(habit, root.today)).length
    readonly property int bestCurrentStreak: root.habits.reduce((best, habit) => Math.max(best, Logic.streak(habit, root.today)), 0)

    // "07:30 · event + focus", "Any time", "2 × 25 min · pomodoro"
    function habitMeta(habit): string {
        const time = String(habit?.schedule?.time ?? "");
        const auto = habit?.automations ?? {};
        const what = [];
        if (auto.calendar)
            what.push(Translation.tr("event"));
        if (auto.pomodoro)
            what.push(Translation.tr("focus"));
        if (auto.reminderMin)
            what.push(Translation.tr("reminder"));
        if (!time && auto.pomodoro) {
            const plan = Logic.focusPlan(habit.schedule?.durationMin ?? 25, 1500, 300);
            return plan.cycles + " × " + plan.focusMin + " min · " + Translation.tr("pomodoro");
        }
        const head = time.length > 0 ? time : Translation.tr("Any time");
        return what.length > 0 ? head + " · " + what.join(" + ") : head;
    }

    function habitAutomated(habit): bool {
        const auto = habit?.automations ?? {};
        return auto.calendar === true || auto.pomodoro === true || Number(auto.reminderMin) > 0;
    }

    function habitWeek(habit): var {
        const start = Logic.weekStart(root.today, root.firstDay);
        const week = Logic.weekCheckins([habit], start, root.today);
        return { done: week.done, total: week.total };
    }

    function habitDays(count: int): var {
        const days = [];
        for (let i = count - 1; i >= 0; i--)
            days.push(Logic.addDays(root.today, -i));
        return days;
    }

    function dotState(habit, day): string {
        return Logic.dotState(habit, day, root.today);
    }

    function streak(habit): int {
        return Logic.streak(habit, root.today);
    }

    // "Mon–Fri · 07:30", "Mon, Wed, Fri", "Every day", "Every 2 h".
    function habitSchedule(habit): string {
        const sched = habit?.schedule ?? {};
        if (sched.everyHours)
            return Translation.tr("Every %1 h").arg(sched.everyHours);
        const codes = ["MO", "TU", "WE", "TH", "FR", "SA", "SU"];
        const days = codes.map((code, i) => (sched.byDay ?? []).indexOf(code) >= 0 ? i : -1).filter(i => i >= 0);
        // Monday of some week, to name days.
        const monday = Logic.addDays(root.today, -((root.today.getDay() + 6) % 7));
        const name = i => DashboardFormat.capitalize(DashboardFormat.weekdayShort(Logic.addDays(monday, i))).replace(".", "");
        let text = "";
        if (days.length === 7)
            text = Translation.tr("Every day");
        else if (days.length >= 3 && days[days.length - 1] - days[0] === days.length - 1)
            text = name(days[0]) + "–" + name(days[days.length - 1]);
        else
            text = days.map(name).join(", ");
        return sched.time ? [text, sched.time].filter(part => part).join(" · ") : text;
    }

    function habitCategory(habit): string {
        return habit?.category || "other";
    }

    readonly property var categories: {
        const list = [
            { id: "study", label: Translation.tr("Studies"), icon: "school" },
            { id: "health", label: Translation.tr("Health"), icon: "favorite" },
            { id: "other", label: Translation.tr("Other"), icon: "category" }
        ];
        for (const habit of root.habits) {
            const id = root.habitCategory(habit);
            if (!list.some(item => item.id === id))
                list.push({ id: id, label: id, icon: "label" });
        }
        return list;
    }

    readonly property var featuredHabit: root.habits.slice().sort((a, b) => Logic.streak(b, root.today) - Logic.streak(a, root.today))[0] ?? null

    function toggleCheckIn(habitId: string, day): void {
        const habit = StudyService.habitById(habitId);
        if (!habit)
            return;
        const key = Logic.dateKey(day ?? root.today);
        StudyService.setCheckIn(habitId, key, habit.log[key] !== "done");
    }

    readonly property Connections _remap: Connections {
        target: Todo
        function onIdRemapped(oldId, newId) {
            StudyService.remapTask(oldId, newId);
        }
    }
}
