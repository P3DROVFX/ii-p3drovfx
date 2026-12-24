import QtQuick
import QtQuick.Layouts
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.modules.ii.bar.widgets.timer

/**
 * What is counting, while the island's own centre shows it. Its card is
 * activities/timer/TimerExpanded.qml.
 */
Item {
    id: root
    anchors.fill: parent

    readonly property bool pomodoroActive: TimerService.pomodoroRunning
    readonly property bool stopwatchActive: TimerService.stopwatchRunning

    /**
     * A countdown on its own: nothing else running, one still ticking. The timer
     * activity counts it (see TimerSource), so this face has to be able to show it.
     */
    TimerBarState {
        id: countdownState
    }
    /** A countdown still ticking; a paused one steps aside for an alarm about to ring. */
    readonly property bool countdownTicking: countdownState.hasCountdown && !countdownState.countdownPaused
    readonly property bool isCountdown: !pomodoroActive && !stopwatchActive && countdownState.hasCountdown
        && (root.countdownTicking || !countdownState.hasUpcomingAlarm)
    readonly property var countdown: countdownState.primaryCountdown

    readonly property bool isPomodoro: !isCountdown && (pomodoroActive || (TimerService.pomodoroSecondsLeft < TimerService.focusTime && TimerService.pomodoroSecondsLeft > 0))

    /**
     * Nothing counting, but an alarm (this PC's or the phone's) rings within the window
     * the clock settings give: the activity shows when, and offers to skip it.
     */
    readonly property bool isAlarm: !root.isCountdown && !root.isPomodoro && !root.stopwatchActive
        && countdownState.hasUpcomingAlarm
    readonly property bool alarmOnPhone: countdownState.upcomingAlarm?.phone ?? false

    /** Whatever is on show is running (not paused). */
    readonly property bool timerRunning: root.isCountdown ? !countdownState.countdownPaused
        : (root.isPomodoro ? TimerService.pomodoroRunning : TimerService.stopwatchRunning)

    // Format Pomodoro Time (HH:MM:SS or MM:SS)
    readonly property string pomodoroText: {
        const totalSecs = TimerService.pomodoroSecondsLeft;
        const hours = Math.floor(totalSecs / 3600);
        const mins = Math.floor((totalSecs % 3600) / 60);
        const secs = totalSecs % 60;
        if (hours > 0) {
            return String(hours).padStart(2, '0') + ":" + String(mins).padStart(2, '0') + ":" + String(secs).padStart(2, '0');
        }
        return String(mins).padStart(2, '0') + ":" + String(secs).padStart(2, '0');
    }

    // Format Stopwatch Time (HH:MM:SS.CC or MM:SS.CC)
    readonly property string stopwatchText: {
        const totalCentis = TimerService.stopwatchTime;
        const totalSecs = Math.floor(totalCentis / 100);
        const hours = Math.floor(totalSecs / 3600);
        const mins = Math.floor((totalSecs % 3600) / 60);
        const secs = totalSecs % 60;
        const centis = totalCentis % 100;
        if (hours > 0) {
            return String(hours).padStart(2, '0') + ":" + String(mins).padStart(2, '0') + ":" + String(secs).padStart(2, '0');
        }
        return String(mins).padStart(2, '0') + ":" + String(secs).padStart(2, '0') + "." + String(centis).padStart(2, '0');
    }

    readonly property string timerLabel: {
        if (root.isAlarm)
            return Translation.tr("in %1 min").arg(countdownState.upcomingAlarmMinutes);
        if (root.isCountdown)
            return countdownState.countdownLabel;
        if (root.isPomodoro) {
            return TimerService.pomodoroLongBreak ? Translation.tr("Long break") : TimerService.pomodoroBreak ? Translation.tr("Break") : Translation.tr("Focus");
        }
        return Translation.tr("Stopwatch");
    }

    RowLayout {
        id: contractedLayout
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        spacing: 8

        // Left side: Rounded Pill with the Timer
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: root.height - 8
            Layout.alignment: Qt.AlignVCenter
            radius: height / 2
            color: root.isPomodoro
                ? (TimerService.pomodoroBreak ? Appearance.colors.colPrimaryContainer : Appearance.colors.colErrorContainer)
                : Appearance.colors.colSecondaryContainer

            RowLayout {
                anchors.centerIn: parent
                spacing: 6

                MaterialSymbol {
                    text: root.isAlarm ? (root.alarmOnPhone ? "phone_android" : "alarm")
                        : root.isCountdown ? "hourglass_top" : (root.isPomodoro ? "timer" : "schedule")
                    iconSize: 14
                    color: root.isPomodoro
                        ? (TimerService.pomodoroBreak ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnErrorContainer)
                        : Appearance.colors.colOnSecondaryContainer
                }

                StyledText {
                    text: root.isAlarm ? countdownState.upcomingAlarmText
                        : root.isCountdown ? countdownState.countdownText : (root.isPomodoro ? root.pomodoroText : root.stopwatchText)
                    font.family: Appearance.font.family.title
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    font.weight: Font.Bold
                    color: root.isPomodoro
                        ? (TimerService.pomodoroBreak ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnErrorContainer)
                        : Appearance.colors.colOnSecondaryContainer
                }
            }
        }

        // Right side: Active state label
        StyledText {
            text: root.timerLabel
            font.pixelSize: Appearance.font.pixelSize.smallest
            font.weight: Font.Black
            color: Appearance.colors.colOnSurfaceVariant
            Layout.alignment: Qt.AlignVCenter
            Layout.maximumWidth: 60
            elide: Text.ElideRight
        }
    }
}
