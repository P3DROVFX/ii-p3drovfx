pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

/**
 * Read-only Persistent state watcher for standalone apps.
 * Reads the shell's states.json and stays in sync via FileView.
 */
Singleton {
    id: root

    property bool ready: false
    property var states: ({
        timer: {
            countdowns: [],
            stopwatch: { running: false, start: 0, laps: [] },
            pomodoro: { running: false, isBreak: false, start: 0, cycle: 0, todayDate: "", todayCount: 0 }
        },
        cheatsheet: root.calendarDefaults(),
        alarms: [],
        alarmState: { missed: [], lastCheck: 0 },
        bedtime: { nights: [], intrusiveMark: "", snoozeCount: 0, snoozedUntil: 0 },
        clockApp: { width: 1040, height: 760, tab: "alarms", railExpanded: true },
        vitalsApp: { page: "today", railExpanded: true },
        notes: {
            width: 1500,
            height: 940,
            noteId: "",
            scope: "all",
            railWidth: 300,
            listWidth: 360,
            railExpanded: true,
            linkPreviews: true,
            aiCustomStyles: [],
            driveBackup: false,
            lockDigest: "",
            lockSalt: "",
            viewMode: "comfortable"
        }
    })

    function calendarDefaults() {
        return {
            timetableView: "week",
            timetableShowUpcoming: true,
            timetableMonthDensity: "compact",
            timetableCollapseRecurring: true,
            timetableCollapsedUpcomingGroups: []
        };
    }

    property string calendarView: ""
    property int calendarSlotHeight: 96
    // Keep shell defaults until the standalone app overrides each option.
    property var calendarMonth: ({})
    function updateCalendarMonth(changes): void {
        root.calendarMonth = Object.assign({}, root.calendarMonth, changes);
        root.saveCalendarPreferences();
    }

    // The calendar app's section.
    readonly property var calendarSections: ["calendar", "dashboard", "life"]
    property string calendarSection: ""
    property bool calendarPreferencesActive: false

    function activateCalendarPreferences(): void {
        root.calendarPreferencesActive = true;
        try {
            const preferences = JSON.parse(calendarPreferences.text());
            root.calendarView = String(preferences.view ?? "");
            root.calendarMonth = preferences.month ?? {};
            const height = Number(preferences.slotHeight);
            if ([64, 80, 96, 120, 144, 168, 192].includes(height))
                root.calendarSlotHeight = height;
            const section = String(preferences.section ?? "");
            root.calendarSection = root.calendarSections.includes(section) ? section : "calendar";
        } catch (error) {
            // A new installation starts with the calendar defaults.
        }
    }

    function saveCalendarPreferences(): void {
        calendarPreferences.setText(JSON.stringify({
            view: root.calendarView,
            slotHeight: root.calendarSlotHeight,
            month: root.calendarMonth,
            section: root.calendarSection || "calendar"
        }));
    }

    function setCalendarView(view: string): void {
        root.calendarView = view;
        root.saveCalendarPreferences();
    }

    function setCalendarSection(section: string): void {
        root.calendarSection = root.calendarSections.includes(section) ? section : "calendar";
        root.saveCalendarPreferences();
    }

    function setCalendarSlotHeight(height: int): void {
        root.calendarSlotHeight = height;
        root.saveCalendarPreferences();
    }

    FileView {
        id: calendarPreferences
        path: root.calendarPreferencesActive ? Directories.appsState + "/calendar.json" : ""
        atomicWrites: true
        blockAllReads: true
        __printErrors: false
    }

    function _defaultNotesState() {
        return {
            width: 1500,
            height: 940,
            noteId: "",
            scope: "all",
            railWidth: 300,
            listWidth: 360,
            railExpanded: true,
            linkPreviews: true,
            aiCustomStyles: [],
            driveBackup: false,
            lockDigest: "",
            lockSalt: "",
            viewMode: "comfortable"
        };
    }

    property var _pendingNotesState: ({})

    function setNotesState(key: string, value): void {
        const clean = String(key ?? "").trim();
        if (!clean)
            return;
        const nextStates = Object.assign({}, root.states);
        const nextNotes = Object.assign({}, root._defaultNotesState(), nextStates.notes || {});
        nextNotes[clean] = value;
        nextStates.notes = nextNotes;
        root.states = nextStates;

        if (clean === "railWidth" || clean === "listWidth" || clean === "width" || clean === "height") {
            const pending = Object.assign({}, root._pendingNotesState);
            pending[clean] = value;
            root._pendingNotesState = pending;
            notesStateDebounce.restart();
            return;
        }
        Quickshell.execDetached([
            "qs", "-c", "ii", "ipc", "call", "notes", "setState",
            clean, JSON.stringify(value)
        ]);
    }

    function flushNotesState(): void {
        notesStateDebounce.stop();
        const pending = root._pendingNotesState;
        root._pendingNotesState = ({});
        for (const key in pending) {
            if (Object.prototype.hasOwnProperty.call(pending, key)) {
                Quickshell.execDetached([
                    "qs", "-c", "ii", "ipc", "call", "notes", "setState",
                    key, JSON.stringify(pending[key])
                ]);
            }
        }
    }

    Timer {
        id: notesStateDebounce
        interval: 250
        repeat: false
        onTriggered: root.flushNotesState()
    }

    function setVitalsState(key: string, value): void {
        const clean = String(key ?? "").trim();
        if (!clean)
            return;
        const nextStates = Object.assign({}, root.states);
        const nextVitals = Object.assign({ page: "today", railExpanded: true }, nextStates.vitalsApp || {});
        nextVitals[clean] = value;
        nextStates.vitalsApp = nextVitals;
        root.states = nextStates;
        Quickshell.execDetached([
            "qs", "-c", "ii", "ipc", "call", "vitals", "setState",
            clean, JSON.stringify(value)
        ]);
    }

    function load(content: string): void {
        if (!content || !content.trim())
            return;
        try {
            const parsed = JSON.parse(content);
            if (parsed && typeof parsed === "object") {
                const next = Object.assign({}, root.states, parsed);
                next.cheatsheet = Object.assign({}, root.calendarDefaults(), parsed.cheatsheet ?? {});
                if (!next.timer) next.timer = root.states.timer;
                if (!next.timer.countdowns) next.timer.countdowns = [];
                if (!next.timer.stopwatch) next.timer.stopwatch = { running: false, start: 0, laps: [] };
                if (!next.timer.pomodoro) next.timer.pomodoro = { running: false, isBreak: false, start: 0, cycle: 0, todayDate: "", todayCount: 0 };
                if (!next.alarms) next.alarms = [];
                if (!next.alarmState) next.alarmState = { missed: [], lastCheck: 0 };
                if (!next.bedtime) next.bedtime = { nights: [], intrusiveMark: "", snoozeCount: 0, snoozedUntil: 0 };
                if (!next.clockApp) next.clockApp = { width: 1040, height: 760, tab: "alarms", railExpanded: true };
                next.vitalsApp = Object.assign({ page: "today", railExpanded: true }, next.vitalsApp || {});
                next.notes = Object.assign({}, root._defaultNotesState(), next.notes || {});
                root.states = next;
                root.ready = true;
            }
        } catch (e) {
            // Shell is mid-write; wait for next file change.
        }
    }

    function scheduleReload(): void {
        reloadTimer.restart();
    }

    Timer {
        id: reloadTimer
        interval: 250
        repeat: false
        onTriggered: statesFile.reload()
    }

    FileView {
        id: statesFile
        path: Directories.persistentStatesPath
        watchChanges: true
        blockAllReads: true
        onFileChanged: reload()
        onLoaded: root.load(text())
    }

    Component.onCompleted: root.load(statesFile.text())
}
