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
        alarms: [],
        alarmState: { missed: [], lastCheck: 0 },
        bedtime: { nights: [], intrusiveMark: "", snoozeCount: 0, snoozedUntil: 0 },
        clockApp: { width: 1040, height: 760, tab: "alarms", railExpanded: true }
    })

    function load(content: string): void {
        if (!content || !content.trim())
            return;
        try {
            const parsed = JSON.parse(content);
            if (parsed && typeof parsed === "object") {
                const next = Object.assign({}, root.states, parsed);
                if (!next.timer) next.timer = root.states.timer;
                if (!next.timer.countdowns) next.timer.countdowns = [];
                if (!next.timer.stopwatch) next.timer.stopwatch = { running: false, start: 0, laps: [] };
                if (!next.timer.pomodoro) next.timer.pomodoro = { running: false, isBreak: false, start: 0, cycle: 0, todayDate: "", todayCount: 0 };
                if (!next.alarms) next.alarms = [];
                if (!next.alarmState) next.alarmState = { missed: [], lastCheck: 0 };
                if (!next.bedtime) next.bedtime = { nights: [], intrusiveMark: "", snoozeCount: 0, snoozedUntil: 0 };
                if (!next.clockApp) next.clockApp = { width: 1040, height: 760, tab: "alarms", railExpanded: true };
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
