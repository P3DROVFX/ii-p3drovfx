pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets

NeuralTimeTile {
    id: root

    readonly property var session: TimerService.focusSessionActive ? TimerService.focusSession : null
    readonly property int cycles: Math.max(1, session?.cycles ?? TimerService.cyclesBeforeLongBreak)
    readonly property int cycle: session ? Math.max(1, (session.done ?? 0) + (resting ? 0 : 1)) : TimerService.pomodoroCycle + 1
    readonly property bool resting: TimerService.pomodoroBreak
    readonly property string phase: TimerService.pomodoroLongBreak ? Translation.tr("Long break")
        : resting ? Translation.tr("Break") : Translation.tr("Focus")
    badge: "filter_vintage"
    progress: TimerService.pomodoroProgress
    readonly property color accent: resting ? Appearance.colors.colTertiary : Appearance.colors.colPrimary

    card.lights: Qt.vector4d(0.36, 1.00, 1.00, 0.02)
    tooltipText: Translation.tr("Neural Pomodoro")
    tab: "pomodoro"
    caption: phase + (roomWidth >= 140 && !showCycleBelow ? "  ·  " + cycle + "/" + cycles : "")
    reading: TimerService.formatCountdownDuration(TimerService.pomodoroSecondsLeft)
    running: TimerService.pomodoroRunning
    primaryLabel: running ? Translation.tr("Pause") : progress > 0 ? Translation.tr("Resume") : Translation.tr("Start")
    secondaryIcon: "skip_next"
    secondaryLabel: Translation.tr("Skip phase")
    onToggle: TimerService.togglePomodoro()
    onSecondary: TimerService.skipPomodoroPhase()

    // The petals open in quarters during focus, then take on the break tint.
    // Their position is a reply to the pointer, never an idle rotation.
    instrument: Item {
        id: flower
        property real bloom: root.lifted ? 1 : 0
        Behavior on bloom {
            enabled: root.responding
            NumberAnimation {
                duration: Appearance.animation.elementMoveEnter.duration
                easing.type: Easing.OutBack
            }
        }
        Repeater {
            model: 12
            delegate: Item {
                required property int index
                anchors.fill: parent
                rotation: index * 30 + flower.bloom * 15

                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: parent.height * (0.046 - flower.bloom * 0.038)
                    width: parent.width * 0.165
                    height: parent.height * (0.255 + flower.bloom * 0.04)
                    radius: width / 2
                    color: root.accent
                    opacity: parent.index < root.progress * 12 ? 1 : parent.index % 3 === 0 ? 0.57 : 0.32
                }
            }
        }
        NeuralInset {
            anchors.centerIn: parent
            width: parent.width * 0.57
            height: width
            light: root.accent
            highlighted: root.lifted
            MaterialSymbol {
                anchors.centerIn: parent
                text: root.resting ? "local_cafe" : "center_focus_strong"
                iconSize: Math.round(parent.height * 0.62)
                fill: 1
                color: parent.ink
            }
        }
        GaugeArc {
            anchors.centerIn: parent
            width: parent.width * 0.63
            height: width
            tint: root.accent
            fraction: root.progress
        }
    }

    readonly property bool showCycleBelow: detailRows >= (session ? 3 : 2) || roomWidth < 140
    readonly property string today: Translation.tr("Today") + " · " + TimerService.pomodoroFocusToday
    readonly property string cycleText: roomWidth >= 115
        ? Translation.tr("Cycle %1 of %2").arg(cycle).arg(cycles) : cycle + "/" + cycles
    detailCount: session ? 3 : 2
    details: Column {
        id: facts
        spacing: 4
        NeuralPill {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(parent.width, implicitWidth)
            icon: parent.width >= 115 ? "filter_vintage" : ""
            label: root.session?.label || (root.showCycleBelow ? root.cycleText : root.today)
            accented: true
        }
        TileLabel {
            visible: root.detailRows >= 2
            height: 28
            width: facts.width
            horizontalAlignment: Text.AlignHCenter
            fontSizeMode: Text.HorizontalFit
            text: root.today
        }
        TileLabel {
            visible: root.detailRows >= 3
            height: 28
            width: facts.width
            horizontalAlignment: Text.AlignHCenter
            fontSizeMode: Text.HorizontalFit
            text: root.cycleText
        }
    }
}
