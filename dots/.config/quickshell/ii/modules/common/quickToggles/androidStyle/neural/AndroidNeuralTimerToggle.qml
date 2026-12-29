pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.common

NeuralTimeTile {
    id: root

    // TimerService measures hundredths. Only the whole second reaches the
    // drawing bindings; split times retain their original precision.
    readonly property int seconds: live ? Math.floor(TimerService.stopwatchTime / 100) : 0
    readonly property var laps: TimerService.stopwatchLaps ?? []
    readonly property bool started: live && TimerService.stopwatchTime > 0

    card.lights: Qt.vector4d(0.83, 1.00, 0.00, 1.00)
    tooltipText: Translation.tr("Neural Timer")
    tab: "stopwatch"
    badge: "timer"
    progress: (seconds % 60) / 60
    caption: running ? Translation.tr("Running") : started ? Translation.tr("Paused") : Translation.tr("Stopwatch")
    reading: TimerService.formatCountdownDuration(seconds)
    running: TimerService.stopwatchRunning
    primaryLabel: running ? Translation.tr("Pause") : started ? Translation.tr("Resume") : Translation.tr("Start")
    secondaryIcon: running ? "flag" : started ? "restart_alt" : canOpen ? "open_in_new" : ""
    secondaryLabel: running ? Translation.tr("Lap") : started ? Translation.tr("Reset") : Translation.tr("Stopwatch")
    onToggle: TimerService.toggleStopwatch()
    onSecondary: {
        if (running)
            TimerService.stopwatchRecordLap();
        else if (started)
            TimerService.stopwatchReset();
        else
            openTool();
    }

    instrument: NeuralDial {
        minute: root.progress
        elapsed: minute
        lifted: root.lifted
    }
    detailCount: Math.min(5, laps.length)
    details: Column {
        Repeater {
            model: root.detailRows
            delegate: Item {
                id: lap
                required property int index
                readonly property int number: root.laps.length - index
                readonly property int elapsed: root.laps[number - 1] ?? 0
                readonly property int split: elapsed - (root.laps[number - 2] ?? 0)
                width: parent.width
                height: 32

                function timeText(ticks: int): string {
                    return TimerService.formatCountdownDuration(Math.floor(ticks / 100))
                        + "." + String(ticks % 100).padStart(2, "0");
                }
                TileLabel {
                    height: parent.height
                    width: parent.width * 0.3
                    text: (parent.width > 144 ? Translation.tr("Lap") + " " : "#") + lap.number
                    color: Appearance.colors.colPrimary
                }
                TileLabel {
                    visible: parent.width >= 240
                    x: parent.width * 0.3
                    height: parent.height
                    width: parent.width * 0.35
                    text: "+" + lap.timeText(lap.split)
                }
                TileLabel {
                    anchors.right: parent.right
                    horizontalAlignment: Text.AlignRight
                    width: parent.width * (parent.width >= 240 ? 0.35 : 0.7)
                    height: parent.height
                    text: lap.timeText(lap.elapsed)
                    fontSizeMode: Text.HorizontalFit
                    color: Appearance.colors.colOnSurface
                    weight: 740
                }
            }
        }
    }
}
