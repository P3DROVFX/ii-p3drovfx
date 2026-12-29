pragma Singleton
import QtQuick
QtObject {
    property int stopwatchTime: 14632
    property bool stopwatchRunning: true
    property var stopwatchLaps: [1434, 3556, 12465]
    function stopwatchRecordLap() { stopwatchLaps = stopwatchLaps.concat(stopwatchTime) }
    function toggleStopwatch() { stopwatchRunning = !stopwatchRunning }
    function stopwatchReset() { stopwatchTime = 0; stopwatchLaps = [] }

    property bool focusSessionActive: false
    property var focusSession: null
    property int cyclesBeforeLongBreak: 4
    property int pomodoroCycle: 1
    property bool pomodoroRunning: true
    property bool pomodoroBreak: false
    property bool pomodoroLongBreak: false
    property int pomodoroSecondsLeft: 830
    property real pomodoroProgress: 0.45
    property int pomodoroFocusToday: 3
    function togglePomodoro() { pomodoroRunning = !pomodoroRunning }
    function skipPomodoroPhase() { pomodoroBreak = !pomodoroBreak }

    property int countdownTick: 0
    property int draft: 300
    property var countdowns: [
        { id: "a", label: "Bolo de limão", durationSeconds: 900, left: 530, paused: false },
        { id: "b", label: "Chá", durationSeconds: 240, left: 183, paused: true }
    ]
    property string lastAction: ""
    function draftCountdownSeconds() { return draft }
    function countdownSecondsLeft(timer) { return timer.left - countdownTick }
    function startDraftCountdown() { lastAction = "draft" }
    function addCountdown(minutes) { lastAction = "add" + minutes }
    function toggleCountdown(id) { lastAction = "toggle" + id }
    function extendCountdown(id, amount) { lastAction = id + "+" + amount }
    function formatCountdownDuration(seconds) {
        const mm = String(Math.floor(seconds / 60) % 60).padStart(2, "0")
        const ss = String(seconds % 60).padStart(2, "0")
        return (seconds >= 3600 ? Math.floor(seconds / 3600) + ":" : "") + mm + ":" + ss
    }
}
