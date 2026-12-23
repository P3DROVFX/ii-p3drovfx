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
    // On a workspace that no monitor shows, the compositor asks for no frames but says nothing
    // that QML can read, and timers and the spectrum would go on for nobody. So while a song
    // plays the window asks for a frame every second: two that never came mean nobody sees it.
    // The first frame when it is shown again undoes it.
    property bool drawn: true
    property int missed: 0
    onAfterAnimating: {
        root.missed = 0;
        root.drawn = true;
    }
    Timer {
        interval: 1000
        repeat: true
        running: root.drawn && MusicPlayer.isPlaying
        onRunningChanged: root.missed = 0
        onTriggered: {
            if (root.missed >= 2) root.drawn = false;
            else {
                root.missed++;
                root.update();
            }
        }
    }
    Binding {
        target: MusicPlayer
        property: "windowVisible"
        value: root.drawn && root.visibility !== Window.Hidden && root.visibility !== Window.Minimized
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
