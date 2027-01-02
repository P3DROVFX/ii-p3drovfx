pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

/**
 * What the shops say of the game whose page is open, from `games.py about`. It is forgotten
 * when the page closes: what was downloaded is on the disk.
 */
Singleton {
    id: root

    property string id: ""
    /// As scripts/games/ii_games/about.py makes it, or null until something is known.
    property var about: null
    property int players: 0
    /// { have, total } of the achievements, when Steam keeps them here.
    property var unlocked: ({})
    property bool offline: false
    readonly property bool asking: reader.running
    /// { index: file } of the pictures that came in the size of the screen.
    property var large: ({})

    function open(id: string): void {
        root.close();
        root.id = id;
        reader.running = true;
    }

    function close(): void {
        reader.running = false;
        painter.running = false;
        root.id = "";
        root.about = null;
        root.players = 0;
        root.unlocked = {};
        root.offline = false;
        root.large = {};
    }

    /// The large one of a picture comes a moment later, in `large`.
    function enlarge(index: int): void {
        if (root.large[index] || !root.about?.pictures?.[index])
            return;
        painter.running = false;
        painter.command = ["python3", GamesConfig.script, "picture", root.id, String(index)];
        painter.running = true;
    }

    Process {
        id: reader
        command: ["python3", GamesConfig.script, "about", root.id, "--language", HubText.language]
        stdout: SplitParser {
            onRead: line => {
                let read;
                try {
                    read = JSON.parse(line);
                } catch (e) {
                    return;
                }
                if (read.about)
                    root.about = read.about;
                if (read.players !== undefined) {
                    root.players = read.players;
                    root.unlocked = read.unlocked;
                }
                if (read.code === "offline")
                    root.offline = true;
            }
        }
    }

    Process {
        id: painter
        command: []
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const read = JSON.parse(text);
                    if (read.ok)
                        root.large = Object.assign({}, root.large, { [read.index]: read.file });
                } catch (e) {}
            }
        }
    }
}
