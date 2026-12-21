pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common
import qs.modules.common.functions
import qs.services
import "../modules/common/functions/SpaceLogic.js" as Logic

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
    readonly property var graph: Logic.index(root.study)
    readonly property bool hasFocus: Object.keys(root.graph.focus).length > 0
    readonly property bool hasModes: (root.study.spaces ?? []).some(s => !s.archived && s.modeIds?.length)
        || Object.values(root.study.eventSettings ?? {}).some(e => e?.modeIds?.length)
    readonly property bool modesEnabled: root.enabled && Config.options.modes.enable
    readonly property var events: root.active ? CalendarService.events : []
    onEventsChanged: refresh.restart()
    onStudyChanged: refresh.restart()
    onModesEnabledChanged: refresh.restart()
    readonly property string modeSource: Persistent.ready ? Persistent.states.modes.activeSource : ""
    onModeSourceChanged: if (root.hasModes || root.modeSource === "calendar-space") refresh.restart()
    onHasModesChanged: refresh.restart()
    Connections {
        target: Config.options.modes
        function onModesChanged() { if (root.hasModes) refresh.restart(); }
    }

    Timer {
        id: refresh
        interval: 500
        onTriggered: root.tick()
    }

    readonly property bool hasReminders: root.habits.some(habit => Number(habit.automations?.reminderMin) > 0 && habit.schedule?.time)
    readonly property bool active: root.enabled && (root.hasFocus || root.hasReminders || (root.hasModes && root.modesEnabled))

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

    function checkFocus(now) {
        if (!root.hasFocus || !CalendarService.eventsAvailable)
            return;
        const minute = Math.floor(now.getTime() / 60000);
        const key = Qt.formatDate(now, "yyyy-MM-dd");
        const fired = Array.from(Persistent.states.cheatsheet.studyFocusFired ?? []);
        for (const event of (CalendarService.eventsByDay[key] ?? [])) {
            if (!event.startDate || Math.floor(event.startDate.getTime() / 60000) !== minute)
                continue;
            const plan = Logic.focusPlan(root.graph, event, Math.round(TimerService.focusTime / 60), Math.round(TimerService.breakTime / 60));
            if (!plan || plan.skipped) continue;
            const firedKey = event.uid + "|" + event.startDate.getTime();
            if (fired.includes(firedKey))
                continue;
            fired.push(firedKey);
            const label = String(event.content || event.summary || Translation.tr("Focus"));
            const notify = plan.notifyOnly || TimerService.pomodoroRunning || TimerService.focusSessionActive;
            if (!notify)
                TimerService.startFocusSession(label, plan.focusMin * 60, plan.breakMin * 60, plan.cycles, plan.owner);
            Notifications.publishInternalNotification({
                appName: "Timetable",
                appIcon: "x-office-calendar",
                summary: (notify ? Translation.tr("Focus ready · %1") : Translation.tr("Focus started · %1")).arg(label),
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

    property bool trackingModes: false

    function tick() {
        const now = new Date();
        if ((root.modesEnabled && root.hasModes) || root.modeSource === "calendar-space" || root.trackingModes) {
            root.trackingModes = root.modesEnabled && root.hasModes;
            if (root.modesEnabled && root.modeSource === "calendar-space" && CalendarService.loading && !root.events.length) {
                refresh.restart();
                return;
            }
            if (Modes.ready)
                Modes.syncCalendarModes(root.modesEnabled ? Logic.runningModes(root.graph, root.events, now) : []);
            else if (root.modesEnabled)
                refresh.restart();
        }
        if (!root.enabled) return;
        root.checkFocus(now);
        const day = Qt.formatDate(now, "yyyy-MM-dd");
        if (root._renewedOn !== day) {
            root._renewedOn = day;
            root.renewHabitReminders(now);
        }
    }

    onHasRemindersChanged: root._renewedOn = ""

    // Re-arm on wall-clock minute changes, including the first tick after resume.
    readonly property int minute: root.active ? Math.floor(DateTime.clock.date.getTime() / 60000) : -1
    onMinuteChanged: refresh.restart()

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
