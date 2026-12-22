//@ pragma UseQApplication
import QtQuick
import Quickshell
import qs.music

// Driven by test_queue_link.py: a queue longer than the player's window, and its socket.
ShellRoot {
    MusicQueueLink {
        id: link
        onAddressChanged: if (address) Qt.callLater(() => console.info("ADDRESS=" + address))
    }
    function track(i: int): var {
        return { title: "Song " + i, videoId: "v" + i, artists: ["Artist " + i], album: "Album",
            coverUrl: "https://lh3.googleusercontent.com/c" + i + "=w60-h60-l90-rj", durationMs: 1000 * i };
    }
    Component.onCompleted: {
        const items = [];
        for (let i = 0; i < 30; i++) items.push(track(i));
        MusicPlayer.playCollection(items, 3, "Test", "", "", null);
        const tail = [];
        for (let i = 30; i < 35; i++) tail.push(MusicPlayer.normalizeTrack(track(i), "Test"));
        MusicPlayer.windowTail = tail;
        MusicPlayer.syncQueueTotal();
        link.open = true;
    }
    Timer { interval: 20000; running: true; onTriggered: Qt.quit() }
}
