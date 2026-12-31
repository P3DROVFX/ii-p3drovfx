//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
// The real app with a way to read it and to close its window. Used by test_close.py.
import QtQuick
import Quickshell
import Quickshell.Io
import qs.music

ShellRoot {
    id: test
    property var app
    Component.onCompleted: {
        const entry = Qt.createComponent("music.qml");
        if (entry.status !== Component.Ready) {
            console.error(entry.errorString());
            return Qt.quit();
        }
        app = entry.createObject(test);
    }
    IpcHandler {
        target: "close"
        function state(): string {
            return JSON.stringify({ state: MusicPlayer.state, index: MusicPlayer.currentIndex, count: MusicPlayer.queue.count,
                title: MusicPlayer.current?.title || "", positionMs: MusicPlayer.positionMs, mixing: MusicMix.playback.active
                    && !MusicMix.playback.loadingTrack, window: Boolean(test.app?.window), background: MusicStore.background });
        }
        function closeWindow(): void { test.app.window.close(); }
        // A song that never arrives: what the mixer runs to fetch it must not outlive the app.
        function fetch(): void { MusicMix.backend.request({ op: "prepare", videoId: "abcdefghijk", localPath: "" }, null); }
    }
}
