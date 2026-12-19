//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

// ii Música: player standalone Material 3 Expressive.
//   qs -p ~/.config/quickshell/ii/apps/music.qml [ipc call music open|quit]

import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.music

ApplicationWindow {
    id: root
    visible: true
    width: MusicStyle.initialWidth(Screen.width)
    height: MusicStyle.initialHeight(Screen.height)
    minimumWidth: MusicStyle.windowMinWidth
    minimumHeight: MusicStyle.windowMinHeight
    title: Translation.tr("Music")
    color: MusicStyle.colBackground
    Component.onCompleted: { MusicStore.start(); MusicMpris.start(); }
    Connections {
        target: MusicMpris
        function onRaiseRequested() { root.show(); root.raise(); root.requestActivate(); }
    }
    onClosing: quitApp()
    onVisibilityChanged: MusicPlayer.windowVisible = (root.visibility !== Window.Hidden && root.visibility !== Window.Minimized)

    function quitApp(): void {
        MusicStore.shutdown();
        Qt.quit();
    }

    IpcHandler {
        target: "music"
        function open(): void {
            root.show();
            root.raise();
            root.requestActivate();
        }
        function quit(): void { root.quitApp(); }
        function toggle(): void { MusicPlayer.togglePlay(); }
        function next(): void { MusicPlayer.next(); }
        function previous(): void { MusicPlayer.previous(); }
    }

    MusicShell {
        anchors.fill: parent
        onCloseRequested: root.quitApp()
    }
}
