pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.bar.widgets.indicators
import qs.modules.ii.bar.widgets.timer

/**
 * Whatever is counting, as a pill: what is left of it round the rim, its marker and the
 * time, dimmed on hold. Behind another bubble, or with nothing to count, the marker alone.
 */
Item {
    id: timer
    required property var host

    readonly property string kind: state.leadKind
    readonly property bool idle: timer.kind === "idle"
    readonly property string value: timer.kind === "alarm" ? state.upcomingAlarmText
        : timer.kind === "pomodoro" ? state.pomodoroText
        : timer.kind === "countdown" ? state.countdownText
        : state.formatClock(Math.floor(TimerService.stopwatchTime / 100))
    readonly property bool running: timer.kind === "alarm" ? true
        : timer.kind === "pomodoro" ? state.pomodoroRunning
        : (timer.kind === "countdown" ? !state.countdownPaused : state.stopwatchRunning)
    /** What is left, as a share; -1 for what counts up or towards a time of day. */
    readonly property real remaining: {
        if (timer.kind === "pomodoro")
            return TimerService.pomodoroSecondsLeft / Math.max(1, TimerService.pomodoroLapDuration);
        if (timer.kind === "countdown")
            return state.countdownSecondsLeft / Math.max(1, Number(state.primaryCountdown?.durationSeconds ?? 1));
        return -1;
    }
    readonly property bool wide: !timer.idle && !timer.host.compact
    readonly property real markerInset: rim.inset + 2
    readonly property real markerSize: timer.host.diameter - 2 * timer.markerInset
    readonly property real preferredWidth: !timer.idle
        ? Math.max(Math.round(timer.host.diameter * 2.3),
            timer.markerInset + timer.markerSize + 6 + time.implicitWidth + timer.host.endPadding + 2)
        : timer.host.diameter
    readonly property var heroItems: [marker, time]

    TimerBarState {
        id: state
    }

    PillRim {
        id: rim
        x: timer.host.toRight ? 0 : timer.width - rim.width
        width: Math.max(timer.host.diameter, timer.host.handOff > 0
            ? Math.min(timer.host.width, timer.host.revealedWidth) : timer.host.revealedWidth / timer.host.swell)
        height: timer.host.diameter
        progress: timer.host.news ? 1 : timer.remaining
        chromeOpacity: (timer.running || timer.host.news ? 1 : 0.5) * (1 - Math.min(1, timer.host.handOff / 0.35))
    }

    MaterialShapeWrappedMaterialSymbol {
        id: marker
        x: timer.markerInset
        anchors.verticalCenter: parent.verticalCenter
        shape: timer.kind === "alarm" ? MaterialShape.Shape.Cookie7Sided
            : timer.kind === "pomodoro" ? MaterialShape.Shape.Cookie9Sided
            : (timer.kind === "countdown" ? MaterialShape.Shape.Arch : MaterialShape.Shape.Circle)
        implicitSize: timer.markerSize
        iconSize: Math.round(timer.markerSize * 0.68)
        padding: 2
        text: {
            if (timer.host.news?.icon)
                return timer.host.news.icon;
            if (timer.kind === "alarm")
                return state.upcomingAlarm?.phone ? "phone_android" : "alarm";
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

    RecordTimerText {
        id: time
        anchors.verticalCenter: parent.verticalCenter
        // Centred in what the marker leaves of the pill.
        readonly property real from: timer.markerInset + timer.markerSize
        x: time.from + (timer.preferredWidth - time.from - timer.markerInset - time.implicitWidth) / 2
        value: timer.value
        pixelSize: Appearance.font.pixelSize.small
        colText: timer.host.colText
        animate: !Appearance.reducedMotion && timer.wide
        opacity: timer.wide ? (timer.running ? 1 : 0.6) : 0
        visible: opacity > 0
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(time)
        }
    }
}
