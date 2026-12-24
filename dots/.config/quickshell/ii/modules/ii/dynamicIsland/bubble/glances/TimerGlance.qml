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

    readonly property string kind: timerState.leadKind
    readonly property bool idle: timer.kind === "idle"
    readonly property string value: timer.kind === "alarm" ? timerState.upcomingAlarmText
        : timer.kind === "pomodoro" ? timerState.pomodoroText
        : (timer.kind === "countdown" ? timerState.countdownText
            // Whole seconds: centiseconds in a glance are only flicker.
            : timerState.formatClock(Math.floor(TimerService.stopwatchTime / 100)))
    readonly property bool running: timer.kind === "alarm" ? true
        : timer.kind === "pomodoro" ? timerState.pomodoroRunning
        : (timer.kind === "countdown" ? !timerState.countdownPaused : timerState.stopwatchRunning)
    readonly property real markerSize: host.diameter - 10
    // With nothing to count, the marker alone.
    readonly property real preferredWidth: !timer.idle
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
                if (timer.idle)
                    return "timer";
                if (!timer.running)
                    return "pause";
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
            opacity: timer.idle ? 0 : timer.running ? 1 : 0.6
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
