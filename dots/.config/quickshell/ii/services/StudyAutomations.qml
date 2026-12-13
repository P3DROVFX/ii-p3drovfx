pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions
import qs.services

/**
 * The calendar dashboard's automations while the Calendar app is closed:
 *  - focus: at the minute a linked event starts (a task with focus on, a
 *    habit with the pomodoro automation, or an event linked to "focus"),
 *    start a labelled focus session and say so;
 *  - habits: once a day, keep the "N min before" reminders of the next two
 *    weeks in RemindersService.
 * Reads study.json (written by the app) through a watched FileView and
 * idles, with no timer, when nothing in it asks for an automation.
 */
Singleton {
    id: root

    readonly property bool enabled: Config.ready && Persistent.ready && (Config.options?.calendar?.dashboard?.automations ?? true)
    property var study: ({})

    readonly property var habits: (root.study.habits ?? []).filter(habit => habit && !habit.archived)
    readonly property var focusTasks: {
        const meta = root.study.taskMeta ?? {};
        return Object.keys(meta).filter(id => meta[id]?.focus?.enabled && meta[id].focus.eventKey)
            .map(id => ({ id: id, focus: meta[id].focus, label: meta[id].label ?? "" }));
    }
    readonly property var focusEventKeys: (root.study.links ?? []).filter(link => link?.a?.type === "event" && link?.b?.type === "focus"
            || link?.b?.type === "event" && link?.a?.type === "focus")
        .map(link => link.a.type === "event" ? link.a.id : link.b.id)
    readonly property bool hasFocus: root.focusTasks.length > 0 || root.focusEventKeys.length > 0
        || root.habits.some(habit => habit.automations?.pomodoro && habit.eventKey)
    readonly property bool hasReminders: root.habits.some(habit => Number(habit.automations?.reminderMin) > 0 && habit.schedule?.time)
    readonly property bool active: root.enabled && (root.hasFocus || root.hasReminders)

    FileView {
        id: studyFile
        path: root.enabled ? Directories.studyPath : ""
        watchChanges: true
        printErrors: false
        onFileChanged: studyFile.reload()
        onLoaded: {
            try {
                root.study = JSON.parse(studyFile.text()) ?? {};
            } catch (e) {
                // A half-written file: the next change reloads it.
            }
        }
        onLoadFailed: root.study = ({})
    }

    function _uidOf(eventKey) {
        const text = String(eventKey ?? "");
        if (!text.startsWith("uid:"))
            return "";
        const at = text.indexOf("@");
        return at >= 0 ? text.slice(4, at) : text.slice(4);
    }

    // uid → {label, minutes, link} for every event with a focus automation.
    function _focusByUid() {
        const out = {};
        const focusMin = Math.round((Config.options.time.pomodoro.focus ?? 1500) / 60);
        for (const key of root.focusEventKeys)
            out[root._uidOf(key)] = { minutes: 0, link: { type: "event", id: key } };
        for (const task of root.focusTasks)
            out[root._uidOf(task.focus.eventKey)] = { minutes: Number(task.focus.durationMin) || focusMin, link: { type: "task", id: task.id } };
        for (const habit of root.habits) {
            if (habit.automations?.pomodoro && habit.eventKey)
                out[root._uidOf(habit.eventKey)] = { label: habit.name, minutes: Number(habit.schedule?.durationMin) || focusMin, link: { type: "habit", id: habit.id } };
        }
        delete out[""];
        return out;
    }

    // The focus plan of DashboardLogic.focusPlan: whole focus blocks of the
    // configured length (or the duration itself when shorter).
    function _plan(minutes) {
        const focusMin = Math.max(1, Math.round((Config.options.time.pomodoro.focus ?? 1500) / 60));
        const breakMin = Math.max(1, Math.round((Config.options.time.pomodoro.breakTime ?? 300) / 60));
        if (minutes <= 0)
            return { focusMin: focusMin, breakMin: breakMin, cycles: 1 };
        if (minutes <= focusMin)
            return { focusMin: minutes, breakMin: breakMin, cycles: 1 };
        return { focusMin: focusMin, breakMin: breakMin, cycles: Math.max(1, Math.floor((minutes + breakMin) / (focusMin + breakMin))) };
    }

    function checkFocus(now) {
        if (!root.hasFocus || !CalendarService.eventsAvailable)
            return;
        const byUid = root._focusByUid();
        const minute = Math.floor(now.getTime() / 60000);
        const key = Qt.formatDate(now, "yyyy-MM-dd");
        const fired = Array.from(Persistent.states.cheatsheet.studyFocusFired ?? []);
        for (const event of (CalendarService.eventsByDay[key] ?? [])) {
            const auto = byUid[event.uid ?? ""];
            if (!auto || event.allDay || !event.startDate || Math.floor(event.startDate.getTime() / 60000) !== minute)
                continue;
            const firedKey = event.uid + "|" + event.startDate.getTime();
            if (fired.includes(firedKey))
                continue;
            fired.push(firedKey);
            const label = auto.label || String(event.content ?? "") || Translation.tr("Focus");
            const length = auto.minutes || Math.round((event.endDate - event.startDate) / 60000) || 0;
            const plan = root._plan(length);
            TimerService.startFocusSession(label, plan.focusMin * 60, plan.breakMin * 60, plan.cycles, auto.link);
            Notifications.publishInternalNotification({
                appName: "Timetable",
                appIcon: "x-office-calendar",
                summary: Translation.tr("Focus started · %1").arg(label),
                body: Translation.tr("%1 × %2 min").arg(plan.cycles).arg(plan.focusMin),
                actions: [{ identifier: "__qs_study_open_clock", text: Translation.tr("Open Clock") }],
                actionPayload: {}
            });
        }
        // Keep two days of keys.
        const cutoff = now.getTime() - 2 * 86400000;
        Persistent.states.cheatsheet.studyFocusFired = fired.filter(item => Number(item.split("|")[1]) >= cutoff);
    }

    // Once a day: a reminder `reminderMin` before each occurrence of the
    // next 14 days, created once per habit and day.
    function renewHabitReminders(now) {
        if (!root.hasReminders || !RemindersService.loaded)
            return;
        const codes = ["SU", "MO", "TU", "WE", "TH", "FR", "SA"];
        const made = Array.from(Persistent.states.cheatsheet.studyHabitReminders ?? []);
        const today = Qt.formatDate(now, "yyyy-MM-dd");
        let changed = false;
        for (const habit of root.habits) {
            const before = Number(habit.automations?.reminderMin) || 0;
            const time = String(habit.schedule?.time ?? "");
            if (before <= 0 || !/^\d\d:\d\d$/.test(time))
                continue;
            for (let i = 0; i < 14; i++) {
                const day = new Date(now.getFullYear(), now.getMonth(), now.getDate() + i, Number(time.slice(0, 2)), Number(time.slice(3, 5)));
                if ((habit.schedule.byDay ?? []).indexOf(codes[day.getDay()]) < 0)
                    continue;
                const at = new Date(day.getTime() - before * 60000);
                const dayKey = Qt.formatDate(day, "yyyy-MM-dd");
                const madeKey = habit.id + "|" + dayKey;
                if (at < now || made.includes(madeKey))
                    continue;
                RemindersService.create({
                    title: habit.name,
                    notes: Translation.tr("Habit at %1").arg(time),
                    schedule: { date: Qt.formatDate(at, "yyyy-MM-dd"), time: Qt.formatTime(at, "hh:mm") }
                });
                made.push(madeKey);
                changed = true;
            }
        }
        const kept = made.filter(item => item.slice(item.lastIndexOf("|") + 1) >= today);
        if (changed || kept.length !== made.length)
            Persistent.states.cheatsheet.studyHabitReminders = kept;
    }

    property string _renewedOn: ""

    function tick() {
        const now = new Date();
        root.checkFocus(now);
        const day = Qt.formatDate(now, "yyyy-MM-dd");
        if (root._renewedOn !== day) {
            root._renewedOn = day;
            root.renewHabitReminders(now);
        }
    }

    onHasRemindersChanged: root._renewedOn = ""

    // Aligned to the start of each minute, so a 08:00 event starts at 08:00:0x.
    Timer {
        id: minuteTimer
        running: root.active
        repeat: false
        interval: 1000
        onTriggered: {
            root.tick();
            minuteTimer.interval = 60000 - (Date.now() % 60000) + 500;
            minuteTimer.restart();
        }
        onRunningChanged: if (running) minuteTimer.interval = 60000 - (Date.now() % 60000) + 500
    }

    Connections {
        target: Notifications
        function onInternalActionInvoked(identifier, notificationId, payload) {
            if (identifier !== "__qs_study_open_clock")
                return;
            GlobalStates.openClockApp("pomodoro");
            Notifications.discardNotification(notificationId);
        }
    }
}
