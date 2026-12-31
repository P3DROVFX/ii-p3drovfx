//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

// ii tools: the phone, on the desktop. Everything the Phone tab of the sidebar does, with room to
// breathe. Runs in its own qs -p process; the phone link stays in the shell, and the app follows
// it through one local socket (services/PhoneAppLink.qml).
//   qs -p ~/.config/quickshell/ii/apps/iitools.qml [ipc call iitools open|page <id>|quit]

import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io

import qs.modules.common
import qs.modules.common.widgets
import qs.monitor
import qs.iitools

ApplicationWindow {
    id: root

    readonly property real screenWidth: Screen.width || 1920
    readonly property real screenHeight: Screen.height || 1080

    visible: true
    // PhoneMirrorService finds the window by this title when it puts the mirror in it.
    title: "ii tools"
    width: Math.round(Math.min(1540, root.screenWidth * 0.95))
    height: Math.round(Math.min(770, root.screenHeight * 0.85))
    minimumWidth: 420
    minimumHeight: 520
    color: Appearance.windowColor(MonitorStyle.bg)

    onClosing: Qt.quit()

    Component.onCompleted: {
        const page = String(Quickshell.env("II_TOOLS_PAGE") ?? "");
        if (page.length)
            ToolsStore.go(page);
    }

    IpcHandler {
        target: "iitools"

        function open(): void {
            root.show();
            root.raise();
            root.requestActivate();
        }

        /// home, screen, camera, gallery, people or settings.
        function page(id: string): void {
            open();
            ToolsStore.go(id);
        }

        function quit(): void {
            root.close();
        }
    }

    ScreenFitScale {
        anchors.fill: parent
        focus: true
        screen: root.screen

        ToolsAppContent {
            anchors.fill: parent
            focus: true
            onClosed: root.close()
        }
    }
}
