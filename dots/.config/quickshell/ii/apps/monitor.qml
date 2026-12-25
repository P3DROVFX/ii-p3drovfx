//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

// ii System Monitor: every resource of the machine and what uses it. Runs in its own qs -p
// process, so closing it returns 100% of its RAM to the OS and stops every reading.
//   qs -p ~/.config/quickshell/ii/apps/monitor.qml [ipc call monitor open|page <id>|quit]

import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io

import qs.modules.common
import qs.modules.common.widgets
import qs.monitor

ApplicationWindow {
    id: root

    readonly property real screenWidth: Screen.width || 1920
    readonly property real screenHeight: Screen.height || 1080

    visible: true
    title: "ii System Monitor"
    width: Math.round(Math.min(MonitorStyle.windowWidth, root.screenWidth * 0.95))
    height: Math.round(Math.min(MonitorStyle.windowHeight, root.screenHeight * 0.85))
    minimumWidth: 760
    minimumHeight: 520
    color: Appearance.windowColor(MonitorStyle.bg)

    onClosing: Qt.quit()

    Component.onCompleted: {
        const page = String(Quickshell.env("II_MONITOR_PAGE") ?? "");
        if (page.length)
            MonitorStore.go(page);
    }

    IpcHandler {
        target: "monitor"

        function open(): void {
            root.show();
            root.raise();
            root.requestActivate();
        }

        /// home, proc, cpu, mem, gpu, npu, disk, net, bat, hw or sys.
        function page(id: string): void {
            open();
            MonitorStore.go(id);
        }

        function quit(): void {
            root.close();
        }
    }

    ScreenFitScale {
        anchors.fill: parent
        focus: true
        screen: root.screen

        MonitorAppContent {
            anchors.fill: parent
            focus: true
            onCloseRequested: root.close()
        }
    }
}
