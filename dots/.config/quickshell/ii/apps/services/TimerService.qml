pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.modules.common

/**
 * Standalone TimerService bridge: reads live state from the shell's Persistent
 * (states.json) with 100% field parity with services/TimerService.qml, and
 * forwards all mutations to the running shell via IPC.
 */
Singleton {
    id: root

    readonly property int focusTime: Config.options?.time?.pomodoro?.focus ?? 1500
    readonly property int breakTime: Config.options?.time?.pomodoro?.breakTime ?? 300
    readonly property int longBreakTime: Config.options?.time?.pomodoro?.longBreak ?? 900
    readonly property int cyclesBeforeLongBreak: Config.options?.time?.pomodoro?.cyclesBeforeLongBreak ?? 4

    readonly property var _timerState: Persistent.states?.timer ?? ({})
    readonly property var _pomo: _timerState?.pomodoro ?? ({})
    readonly property var _sw: _timerState?.stopwatch ?? ({})

    readonly property var focusSession: _pomo.session ?? null
    readonly property bool focusSessionActive: (focusSession?.cycles ?? 0) > 0
    readonly property bool pomodoroRunning: Boolean(_pomo.running)
    readonly property bool pomodoroBreak: Boolean(_pomo.isBreak)
    readonly property int pomodoroCycle: Number(_pomo.cycle ?? 0)
    readonly property bool pomodoroLongBreak: !focusSessionActive && pomodoroBreak && (pomodoroCycle + 1 === cyclesBeforeLongBreak)
    readonly property int pomodoroLapDuration: focusSessionActive ? (pomodoroBreak ? focusSession.break : focusSession.focus) : pomodoroLongBreak ? longBreakTime : (pomodoroBreak ? breakTime : focusTime)
    property int pomodoroSecondsLeft: pomodoroLapDuration
    readonly property real pomodoroProgress: pomodoroLapDuration > 0
        ? Math.max(0, Math.min(1, 1 - (pomodoroSecondsLeft / pomodoroLapDuration)))
        : 0

    function todayKey() {
        const d = new Date();
        return d.getFullYear() + "-" + (d.getMonth() + 1) + "-" + d.getDate();
    }

    readonly property int pomodoroFocusToday: String(_pomo.todayDate ?? "") === root.todayKey()
        ? Number(_pomo.todayCount ?? 0) : 0

    readonly property bool stopwatchRunning: Boolean(_sw.running)
    readonly property int stopwatchStart: Number(_sw.start ?? 0)
    readonly property var stopwatchLaps: Array.from(_sw.laps ?? [])
    property int stopwatchTime: 0

    readonly property var countdowns: Array.from(_timerState?.countdowns ?? [])
    property int countdownTick: 0

    function getCurrentTimeInSeconds() {
        return Math.floor(Date.now() / 1000);
    }

    // Match QML 32-bit signed int truncation used by services/TimerService.qml
    function getCurrentTimeIn10ms() {
        return Math.floor(Date.now() / 10) | 0;
    }

    function _call(method, args) {
        Quickshell.execDetached([
            "qs", "-c", "ii", "ipc", "call", "timerService", "callJson",
            JSON.stringify({ m: String(method), a: args ?? [] })
        ]);
        Persistent.scheduleReload();
    }

    function _syncLiveCounters() {
        const nowSec = getCurrentTimeInSeconds();
        const pomoStart = Number(_pomo.start ?? 0);
        if (pomodoroRunning) {
            pomodoroSecondsLeft = Math.max(0, pomodoroLapDuration - (nowSec - pomoStart));
        } else if (pomoStart > 0) {
            const left = pomodoroLapDuration - (nowSec - pomoStart);
            pomodoroSecondsLeft = (left > 0 && left <= pomodoroLapDuration) ? left : pomodoroLapDuration;
        } else {
            pomodoroSecondsLeft = pomodoroLapDuration;
        }

        if (stopwatchRunning) {
            stopwatchTime = Math.max(0, (getCurrentTimeIn10ms() - stopwatchStart) | 0);
        } else if (stopwatchLaps.length === 0 && stopwatchTime > 0 && stopwatchStart === 0) {
            stopwatchTime = 0;
        }
        countdownTick += 1;
    }

    Connections {
        target: Persistent
        function onStatesChanged() {
            root._syncLiveCounters();
        }
    }

    Component.onCompleted: root._syncLiveCounters()

    Timer {
        interval: 1000
        running: root.countdowns.some(c => c && !c.paused && !c.notified)
        repeat: true
        onTriggered: root.countdownTick += 1
    }

    Timer {
        interval: 200
        running: root.pomodoroRunning
        repeat: true
        onTriggered: root._syncLiveCounters()
    }

    Timer {
        interval: 33
        running: root.stopwatchRunning
        repeat: true
        onTriggered: root.stopwatchTime = Math.max(0, (root.getCurrentTimeIn10ms() - root.stopwatchStart) | 0)
    }

    // ── Countdown helpers (exact match with services/TimerService.qml) ───
    function countdownSecondsLeft(countdown) {
        void root.countdownTick;
        if (!countdown)
            return 0;
        if (countdown.notified)
            return 0;
        if (countdown.paused)
            return Math.max(0, Math.ceil(Number(countdown.remaining ?? 0) / 1000));
        return Math.max(0, Math.ceil((Number(countdown.endsAt ?? 0) - Date.now()) / 1000));
    }

    function countdownProgress(countdown) {
        const total = Math.max(1, Number(countdown?.durationSeconds ?? 1));
        return Math.max(0, Math.min(1, 1 - root.countdownSecondsLeft(countdown) / total));
    }

    function addCountdown(minutes, label) {
        const durationMinutes = Math.max(1, Number(minutes) || 1);
        _call("addCountdownSeconds", [durationMinutes * 60, String(label ?? "")]);
        return true;
    }

    function addCountdownSeconds(seconds, label) {
        _call("addCountdownSeconds", [Math.max(1, Math.round(Number(seconds) || 0)), String(label ?? "")]);
    }

    // A focus session with its own label, lengths and cycles (shell override of
    // the pomodoro, cleared after `cycles` focus phases or on reset).
    function startFocusSession(label, focusSec, breakSec, cycles, link) {
        _call("startFocusSession", [String(label ?? ""), Math.max(60, Math.round(Number(focusSec) || 1500)),
            Math.max(0, Math.round(Number(breakSec) || 300)), Math.max(1, Math.round(Number(cycles) || 1)),
            link ? JSON.stringify(link) : ""]);
    }

    function toggleCountdown(id) { _call("toggleCountdown", [id]); }
    function pauseCountdown(id) { _call("pauseCountdown", [id]); }
    function resumeCountdown(id) { _call("resumeCountdown", [id]); }
    function restartCountdown(id) { _call("restartCountdown", [id]); }
    function extendCountdown(id, seconds) { _call("extendCountdown", [id, Number(seconds) || 60]); }
    function removeCountdown(id) { _call("removeCountdown", [id]); }
    function renameCountdown(id, label) { _call("renameCountdown", [id, String(label ?? "")]); }
    function clearFinishedCountdowns() { _call("clearFinishedCountdowns", []); }

    // ── Pomodoro IPC forwards ────────────────────────────────────────────
    function togglePomodoro() { _call("togglePomodoro", []); }
    function resetPomodoro() { _call("resetPomodoro", []); }
    function skipPomodoroPhase() { _call("skipPomodoroPhase", []); }

    // ── Stopwatch IPC forwards ───────────────────────────────────────────
    function toggleStopwatch() { _call("toggleStopwatch", []); }
    function stopwatchReset() {
        stopwatchTime = 0;
        _call("stopwatchReset", []);
    }
    function stopwatchRecordLap() { _call("stopwatchRecordLap", []); }
}
