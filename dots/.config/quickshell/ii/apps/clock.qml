//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

// Clock: standalone shell app ported from modules/ii/clock.
// Runs in its own qs -p process so closing it returns 100% of its RAM to the OS,
// while alarms, timers, stopwatch, pomodoro, bedtime and reminders keep running
// in the main shell's services.
//   qs -p ~/.config/quickshell/ii/apps/clock.qml [ipc call clock open [tab]]

import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io

import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.clock
import qs.clock.components

ApplicationWindow {
    id: root

    readonly property real screenWidth: Screen.width || 1920
    readonly property real screenHeight: Screen.height || 1080
    readonly property real familyWidth: Math.min(1500, Math.max(900, root.screenWidth * 0.92)) + 40
    readonly property real familyHeight: Math.min(700, Math.max(460, root.screenHeight * 0.62)) + 100

    visible: true
    title: "Clock"
    width: Math.round(Math.min(root.familyWidth, root.screenWidth * 0.95))
    height: Math.round(Math.min(root.familyHeight, root.screenHeight * 0.85))
    minimumWidth: ClockStyle.windowMinWidth
    minimumHeight: ClockStyle.windowMinHeight
    color: Appearance.windowColor(ClockStyle.colBackground)

    onClosing: Qt.quit()

    readonly property var tabIds: ["alarms", "worldClock", "timer", "stopwatch", "pomodoro", "bedtime", "reminders"]

    Component.onCompleted: {
        const initTab = String(Quickshell.env("II_CLOCK_INITIAL_TAB") ?? "").trim();
        if (initTab.length > 0 && root.tabIds.includes(initTab))
            GlobalStates.clockAppPendingTab = initTab;
    }

    IpcHandler {
        target: "clock"

        function open(tab: string): void {
            const requested = String(tab ?? "").trim();
            if (requested.length > 0 && root.tabIds.includes(requested))
                GlobalStates.clockAppPendingTab = requested;
            root.raise();
            root.requestActivate();
        }

        function openTab(tab: string): void {
            open(tab);
        }

        function quit(): void {
            Qt.quit();
        }
    }

    ScreenFitScale {
        anchors.fill: parent
        focus: true
        screen: root.screen

        ClockAppContent {
            anchors.fill: parent
            focus: true
            onCloseRequested: Qt.quit()
        }
    }
}
