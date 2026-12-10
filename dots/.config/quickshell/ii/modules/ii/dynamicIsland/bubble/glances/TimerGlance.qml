pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.bar.widgets.timer

Item {
    required property var host
    id: timer

    // Pomodoro first, then the countdown that ends soonest, then the stopwatch:
    // the order the bar's timer widget lays its capsules out in, cut to one.
    // A paused countdown or stopwatch steps aside for an alarm that is about to ring.
    readonly property string kind: timerState.hasPomodoro ? "pomodoro"
        : (timerState.hasCountdown && !timerState.countdownPaused) ? "countdown"
        : timerState.stopwatchRunning ? "stopwatch"
        : timerState.hasUpcomingAlarm ? "alarm"
        : (timerState.hasCountdown ? "countdown" : "stopwatch")
    readonly property string value: timer.kind === "alarm" ? timerState.upcomingAlarmText
        : timer.kind === "pomodoro" ? timerState.pomodoroText
        : (timer.kind === "countdown" ? timerState.countdownText
            // Whole seconds: centiseconds in a glance are only flicker.
            : timerState.formatClock(Math.floor(TimerService.stopwatchTime / 100)))
    readonly property bool running: timer.kind === "alarm" ? true
        : timer.kind === "pomodoro" ? timerState.pomodoroRunning
        : (timer.kind === "countdown" ? !timerState.countdownPaused : timerState.stopwatchRunning)
    readonly property real markerSize: host.diameter - 10
    // Paused, the pill folds to the marker alone: nothing is counting.
    readonly property real preferredWidth: timer.running
        ? (host.diameter - timer.markerSize) / 2 + row.implicitWidth + host.endPadding
        : host.diameter
    readonly property var heroItems: [timerMarker, timerText]

    TimerBarState {
        id: timerState
    }

    Row {
        id: row
        x: (host.diameter - timer.markerSize) / 2
        anchors.verticalCenter: parent.verticalCenter
        spacing: 6

        MaterialShapeWrappedMaterialSymbol {
            id: timerMarker
            anchors.verticalCenter: parent.verticalCenter
            shape: timer.kind === "alarm" ? MaterialShape.Shape.Cookie7Sided
                : timer.kind === "pomodoro" ? MaterialShape.Shape.Cookie9Sided
                : (timer.kind === "countdown" ? MaterialShape.Shape.Arch : MaterialShape.Shape.Circle)
            implicitSize: timer.markerSize
            iconSize: Appearance.font.pixelSize.normal
            padding: 3
            text: {
                if (timer.kind === "alarm")
                    return timerState.upcomingAlarm?.phone ? "phone_android" : "alarm";
                if (!timer.running)
                    return "pause_circle";
                if (timer.kind === "pomodoro")
                    return "search_activity";
                return timer.kind === "countdown" ? "hourglass_top" : "timer";
            }
            color: Appearance.colors.colPrimary
            colSymbol: Appearance.colors.colOnPrimary
        }

        StyledText {
            id: timerText
            anchors.verticalCenter: parent.verticalCenter
            opacity: timer.running ? 1 : 0
            Behavior on opacity {
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(timerText)
            }
            text: timer.value
            font.family: Appearance.font.family.title
            font.pixelSize: Appearance.font.pixelSize.small
            font.weight: Font.DemiBold
            font.features: ({ "tnum": 1 })
            color: host.colText
        }
    }
}
