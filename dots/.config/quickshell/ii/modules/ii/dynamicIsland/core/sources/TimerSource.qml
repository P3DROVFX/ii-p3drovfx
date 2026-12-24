pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.ii.dynamicIsland.core
import qs.modules.ii.bar.widgets.timer

/**
 * A pomodoro, a stopwatch or a countdown is going, or an alarm is coming up.
 *
 * On hold counts as well while bubbles are on: pausing one took its bubble away, and with
 * it the only button that could resume it. In the island's own centre it still steps
 * aside, where it would stand over the clock for as long as it is left paused.
 */
ContinuousSource {
    id: source

    activityId: "timer"

    /** A countdown still ticking. */
    readonly property bool countdownRunning: Array.from(TimerService.countdowns ?? [])
        .some(countdown => countdown && !countdown.notified && !countdown.paused)

    /** The next alarm within the "show the next alarm" window (this PC's or the phone's). */
    readonly property TimerBarState barState: TimerBarState {}
    readonly property bool alarmSoon: source.barState.hasUpcomingAlarm

    readonly property bool onHold: IslandPolicy.auxiliaryBubble
        && (source.barState.hasPomodoro || source.barState.hasCountdown || source.barState.hasStopwatch)

    condition: TimerService.pomodoroRunning || TimerService.stopwatchRunning || source.countdownRunning || source.alarmSoon
        || source.onHold || (IslandPolicy.auxiliaryBubble && IslandPolicy.timerAtHand) || IslandPolicy.timerCardOpen
    readonly property string kind: source.barState.leadKind
    payload: source.kind

    // Switching between them while one is running is a different thing to show.
    onKindChanged: if (source.active) source.revision += 1
}
