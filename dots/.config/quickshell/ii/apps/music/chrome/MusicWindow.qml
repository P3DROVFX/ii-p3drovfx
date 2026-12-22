import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Wayland
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.music

// The app's window, and everything drawn in it. music.qml destroys it for the mini player and
// for the background mode: nothing that must outlive the interface belongs here.
ApplicationWindow {
    id: root
    signal closeWanted()
    visible: true
    width: MusicStyle.initialWidth(Screen.width)
    height: MusicStyle.initialHeight(Screen.height)
    minimumWidth: MusicStyle.windowMinWidth
    minimumHeight: MusicStyle.windowMinHeight
    title: Translation.tr("Music")
    // The only place that paints the page colour: a second layer of it would undo the transparency.
    color: Appearance.windowColor(MusicStyle.colBackground)
    onClosing: root.closeWanted()
    Binding {
        target: MusicPlayer
        property: "windowVisible"
        value: root.visibility !== Window.Hidden && root.visibility !== Window.Minimized
    }

    // The ambient mode takes the whole screen.
    property int visibilityBefore: Window.Windowed
    Connections {
        target: MusicStore
        function onAmbientOpenChanged() {
            if (MusicStore.ambientOpen) {
                root.visibilityBefore = root.visibility;
                root.showFullScreen();
            } else if (root.visibility === Window.FullScreen && root.visibilityBefore !== Window.FullScreen)
                root.showNormal();
        }
    }
    IdleInhibitor {
        window: root
        enabled: MusicStore.ambientOpen && MusicPlayer.isPlaying
    }

    MusicShell {
        anchors.fill: parent
        onCloseRequested: root.closeWanted()
    }
}
