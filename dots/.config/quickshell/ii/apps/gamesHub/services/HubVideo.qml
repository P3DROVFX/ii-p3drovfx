pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

/**
 * The video behind the home, for a game of Steam that had the focus for a while. The file comes
 * from `games.py video`, and what plays it only exists while it plays: see ui/HubBackdrop.qml.
 */
Singleton {
    id: root

    /// The game with the focus in the home, or null. From ui/Hub.qml.
    property var game: null
    /// Somebody can see it: no window, no lock screen and no game over the hub.
    property bool front: false

    readonly property string id: root.front && GamesConfig.ready && GamesConfig.options.videos && root.game?.source === "steam" && !root.game.id.startsWith("steam:shortcut:") ? root.game.id : ""
    /// What is playing, or "".
    property string file: ""

    onIdChanged: {
        root.stop();
        if (root.id !== "")
            wait.restart();
    }

    function stop(): void {
        wait.stop();
        reader.running = false;
        root.file = "";
    }

    Timer {
        id: wait
        interval: 4000
        onTriggered: {
            reader.command = ["python3", GamesConfig.script, "video", root.id];
            reader.running = true;
        }
    }

    Process {
        id: reader
        command: []
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const read = JSON.parse(text);
                    if (read.ok && read.id === root.id)
                        root.file = read.file;
                } catch (e) {}
            }
        }
    }
}
