import QtQuick
import Qt.labs.platform
import Quickshell
import qs.services
import qs.music

// The app while it has no window: an icon in the system tray, with the player in its menu.
SystemTrayIcon {
    id: root
    signal openWanted()
    signal quitWanted()
    readonly property var cur: MusicPlayer.current
    visible: true
    icon.source: "file://" + Quickshell.shellPath("assets/icons/ii-music.svg")
    tooltip: cur ? [cur.title, cur.artistsText].filter(Boolean).join(" · ") : Translation.tr("Music")
    onActivated: reason => {
        if (reason === SystemTrayIcon.MiddleClick) MusicPlayer.togglePlay();
        else if (reason !== SystemTrayIcon.Context) root.openWanted();
    }
    menu: Menu {
        MenuItem { text: root.tooltip; enabled: false }
        MenuSeparator {}
        MenuItem { text: Translation.tr("Open the app"); onTriggered: root.openWanted() }
        MenuItem { text: Translation.tr("Mini player"); onTriggered: MusicStore.miniOpen = true }
        MenuSeparator {}
        MenuItem {
            text: MusicPlayer.isPlaying ? Translation.tr("Pause") : Translation.tr("Play")
            enabled: !!root.cur
            onTriggered: MusicPlayer.togglePlay()
        }
        MenuItem { text: Translation.tr("Next"); enabled: MusicPlayer.canNext; onTriggered: MusicPlayer.next() }
        MenuItem { text: Translation.tr("Previous"); enabled: MusicPlayer.canPrevious; onTriggered: MusicPlayer.previous() }
        MenuSeparator {}
        MenuItem { text: Translation.tr("Quit"); onTriggered: root.quitWanted() }
    }
}
