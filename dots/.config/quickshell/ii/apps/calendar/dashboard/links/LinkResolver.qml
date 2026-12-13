pragma Singleton

import QtQuick
import Quickshell
import qs.services
import qs.calendar.dashboard
import "LinkTypes.js" as Types

/**
 * {type, id} → {title, subtitle, icon, exists}. Reads only what the app has in
 * memory (no network, no blocking file reads). `revision` moves when any
 * source changes, so bindings that read it re-resolve.
 */
Singleton {
    id: root

    readonly property int revision: StudyService.revision + (Todo.list?.length ?? 0) * 7
        + CalendarService.snapshotRevision * 13 + (NotesService.notes?.length ?? 0) * 17
        + (RemindersService.liveReminders?.length ?? 0) * 19

    function typeLabel(type: string): string {
        return Translation.tr(Types.info(type).label);
    }

    function eventFor(id: string): var {
        const parsed = StudyService.parseEventId(id);
        if (!parsed)
            return null;
        const events = CalendarService.visibleEvents ?? [];
        const now = Date.now();
        const series = events.filter(event => event?.uid === parsed.uid);
        if (parsed.recurrenceId) {
            const exact = series.find(event => String(event.recurrenceId ?? "") === parsed.recurrenceId);
            if (exact)
                return exact;
        }
        series.sort((a, b) => a.startDate.getTime() - b.startDate.getTime());
        return series.find(event => event.endDate.getTime() >= now) ?? series[series.length - 1] ?? null;
    }

    // The app that opens a type, for "<detail> · <App>" and "Open in <App>".
    function appName(type: string): string {
        switch (type) {
        case "event": return Translation.tr("Calendar");
        case "task": return Translation.tr("Tasks");
        case "note": return Translation.tr("Notes");
        case "file": return Translation.tr("Files");
        case "folder": return Translation.tr("Files");
        case "email": return Translation.tr("Email");
        case "reminder": return Translation.tr("Reminders");
        case "habit": return Translation.tr("Habits");
        case "space": return Translation.tr("Dashboard");
        case "focus": return Translation.tr("Clock");
        }
        return "";
    }

    function resolve(ref): var {
        void root.revision;
        const type = String(ref?.type ?? "");
        const id = String(ref?.id ?? "");
        const base = { type: type, id: id, icon: Types.icon(type), title: "", subtitle: root.typeLabel(type), exists: true };
        switch (type) {
        case "event": {
            const event = root.eventFor(id);
            if (!event)
                return Object.assign(base, { title: Translation.tr("Event"), exists: false });
            return Object.assign(base, {
                title: event.content || event.summary || Translation.tr("Untitled event"),
                subtitle: DashboardFormat.relativeDayTime(event.startDate, new Date()),
                detail: DashboardFormat.capitalize(DashboardFormat.weekdayShort(event.startDate)) + ", " + DashboardFormat.dayMonth(event.startDate)
                    + " · " + DashboardFormat.timeRange(event.startDate, event.endDate),
                event: event
            });
        }
        case "task": {
            const item = Todo.itemById(id);
            if (!item)
                return Object.assign(base, { title: Translation.tr("Task"), exists: false });
            const meta = StudyService.taskMetaOf(id, item.done === true);
            const subtasks = meta.subtasks ?? [];
            const progress = subtasks.length > 0 ? " · " + subtasks.filter(step => step.done).length + "/" + subtasks.length : "";
            return Object.assign(base, {
                title: String(item.content ?? ""),
                chipTitle: String(item.content ?? "") + progress,
                subtitle: item.done ? Translation.tr("Done") : root.typeLabel("task"),
                detail: item.done ? Translation.tr("Done") : (item.dueDate ? DashboardFormat.capitalize(DashboardFormat.relativeDay(new Date(String(item.dueDate).slice(0, 10) + "T12:00:00"), new Date())) : Translation.tr("No date")),
                done: item.done === true
            });
        }
        case "note": {
            const note = NotesService.noteById(id);
            if (!note)
                return Object.assign(base, { title: Translation.tr("Note"), exists: NotesService.notes === undefined });
            return Object.assign(base, { title: note.title || Translation.tr("Untitled note") });
        }
        case "file":
            return Object.assign(base, { title: Types.baseName(id), subtitle: id, detail: Types.shortFolder(id.slice(0, id.lastIndexOf("/"))) });
        case "folder":
            return Object.assign(base, { title: Types.shortFolder(id), subtitle: id, detail: id });
        case "email": {
            const label = StudyService.linkLabel(ref);
            return Object.assign(base, { title: label || Translation.tr("Email") });
        }
        case "reminder": {
            const reminder = (RemindersService.liveReminders ?? []).find(item => String(item.id) === id);
            if (!reminder)
                return Object.assign(base, { title: Translation.tr("Reminder"), exists: false });
            return Object.assign(base, { title: reminder.title || reminder.content || Translation.tr("Reminder") });
        }
        case "habit": {
            const habit = StudyService.habitById(id);
            return habit ? Object.assign(base, { title: habit.name, icon: habit.icon || base.icon })
                : Object.assign(base, { title: Translation.tr("Habit"), exists: false });
        }
        case "space": {
            const space = StudyService.spaceById(id);
            return space ? Object.assign(base, { title: space.name, icon: space.icon || base.icon })
                : Object.assign(base, { title: Translation.tr("Space"), exists: false });
        }
        case "focus":
            return Object.assign(base, { title: Translation.tr("Pomodoro") });
        }
        return Object.assign(base, { title: id, exists: false });
    }
}
