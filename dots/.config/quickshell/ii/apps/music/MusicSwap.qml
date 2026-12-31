pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.music

// Going to the system tray in a process of its own. Destroying the window gives little memory
// back (the graphics driver and the compiled pages stay), so a process that never had one takes
// over: the backend keeps playing and changes hands through a socket, and what only the
// interface knew travels in a file of the runtime folder, deleted as it is read (MusicHandoff).
Scope {
    id: root
    readonly property bool leaving: MusicHandoff.leaving
    property var pendingFallback: null
    readonly property bool possible: MusicHandoff.folder.length > 0 && !MusicStore.backend.fake

    FileView {
        id: outFile
        path: MusicHandoff.folder ? MusicHandoff.folder + "/ii-music-handoff.json" : ""
        preload: false
        printErrors: false
        blockWrites: true
        atomicWrites: true
    }

    // Hands everything over; `fallback` runs when the other process does not show up. Also when
    // something here has to go on: the downloads and the mixer are children of this process, and
    // only the backend can change hands.
    function leave(extra, fallback): void {
        if (root.leaving) return;
        if (MusicDownloads.busy || MusicDownloads.queuedCount > 0 || MusicMix.busy) {
            if (fallback) fallback();
            return;
        }
        MusicHandoff.leaving = true;
        root.pendingFallback = fallback;
        giveUp.restart();
        MusicStore.backend.call({ op: "detach" }, result => {
            if (!root.leaving) return;
            if (!result.ok || !result.data?.socket) return root.fail();
            MusicStore.saveSession(false, true);
            outFile.setText(JSON.stringify(Object.assign({
                socket: result.data.socket,
                player: MusicPlayer.handoffState(),
                source: MusicSources.current,
                nav: MusicNav.handoffState(),
                sleep: MusicStore.sleepAtTrackEnd ? -1 : MusicStore.sleepMinutesLeft
            }, extra || {})));
            Quickshell.execDetached({
                command: [Directories.scriptPath + "/ytmusic/launch.sh", "--swap"],
                environment: { II_MUSIC_HANDOFF: outFile.path }
            });
        });
    }
    function fail(): void {
        giveUp.stop();
        MusicHandoff.leaving = false;
        const back = root.pendingFallback;
        root.pendingFallback = null;
        if (back) back();
    }
    Timer { id: giveUp; interval: 20000; onTriggered: root.fail() }
    Connections {
        target: MusicStore.backend
        function onPlaybackEvent(msg) {
            if (msg.event === "attached") MusicHandoff.alone = true;
            else if (msg.event === "detached") {
                giveUp.stop();
                MusicStore.release();
                Qt.quit();
            }
        }
    }
}
