pragma ComponentBehavior: Bound

import QtQuick
import qs.services

NeuralTimeTile {
    id: root

    // Keep the selection by id. Pausing, extending and reordering replace
    // records in the store. An expired timer hands its place to the next one.
    property string selectedId: ""
    readonly property var timers: Array.from(TimerService.countdowns ?? []).filter(t => t && !t.notified)
    readonly property var current: timers.find(t => t.id === selectedId) ?? timers[0] ?? null
    readonly property int draft: TimerService.draftCountdownSeconds()
    readonly property int seconds: {
        if (!current)
            return needsDuration && !canOpen ? 300 : draft;
        if (live)
            TimerService.countdownTick;
        return TimerService.countdownSecondsLeft(current);
    }
    readonly property bool needsDuration: !current && draft <= 0
    readonly property var others: timers.filter(t => t.id !== current?.id)

    card.lights: Qt.vector4d(0.52, 0.00, 0.92, 1.00)
    tooltipText: Translation.tr("Neural Countdown")
    tab: "timer"
    badge: "hourglass_top"
    progress: current ? 1 - seconds / Math.max(1, current.durationSeconds) : 0
    caption: current?.label || Translation.tr("Countdown")
    reading: TimerService.formatCountdownDuration(seconds)
    running: current !== null && !current.paused
    primaryLabel: running ? Translation.tr("Pause") : current ? Translation.tr("Resume")
        : needsDuration && canOpen ? Translation.tr("New timer") : Translation.tr("Start")
    primaryIcon: running ? "pause" : needsDuration && canOpen ? "add" : "play_arrow"
    secondaryIcon: current ? "more_time" : ""
    secondaryText: !current
    readonly property int preset: seconds === 300 ? 10 : 5
    secondaryLabel: current ? Translation.tr("Add a minute") : Translation.tr("%1 min").arg(preset)
    onToggle: {
        if (current)
            TimerService.toggleCountdown(current.id);
        else if (draft > 0)
            TimerService.startDraftCountdown();
        else if (canOpen)
            openTool();
        else
            TimerService.addCountdown(5);
    }
    onSecondary: {
        if (current)
            TimerService.extendCountdown(current.id, 60);
        else
            TimerService.addCountdown(preset);
    }

    instrument: NeuralHourglass {
        progress: root.progress
        lifted: root.lifted
    }

    detailCount: current ? Math.min(3, others.length) : 1
    details: Column {
        spacing: 4
        Repeater {
            model: root.current ? root.detailRows : 0
            delegate: TileAction {
                id: other
                required property int index
                readonly property var timer: root.others[index]
                width: parent.width
                height: 28
                label: {
                    if (root.live)
                        TimerService.countdownTick;
                    return timer ? TimerService.formatCountdownDuration(TimerService.countdownSecondsLeft(timer))
                        + (width > 115 && timer.label ? " · " + timer.label : "") : "";
                }
                materialIcon: width < 100 ? "" : timer?.paused ? "pause" : "hourglass_top"
                showLabel: true
                onClicked: if (timer) root.selectedId = timer.id
            }
        }
        Row {
            visible: !root.current
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 5
            Repeater {
                model: root.current ? 0 : root.roomWidth >= 146 ? 2 : 1
                delegate: TileAction {
                    required property int index
                    readonly property int minutes: index ? 30 : 15
                    height: 28
                    width: Math.min(88, root.roomWidth >= 146 ? (root.roomWidth - 5) / 2 : root.roomWidth)
                    showLabel: true
                    label: Translation.tr("%1 min").arg(minutes)
                    onClicked: TimerService.addCountdown(minutes)
                }
            }
        }
    }
}
