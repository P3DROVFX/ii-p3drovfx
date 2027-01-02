pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

/**
 * What the launchers are downloading, said by `games.py downloads`. The script is only there
 * while the hub is in front and something is being downloaded, and ends by itself after.
 */
Singleton {
    id: root

    /// The hub can be seen and no game is open: from ui/HubSurface.qml.
    property bool front: false
    /// { id, title, phase, done, total, speed (bytes a second), left (seconds) }, where the phase
    /// is "downloading", "installing", "checking" or "waiting" (paused, or in the queue).
    property var rows: []
    /// Only who they are, which changes much less.
    property var ids: []
    /// When a launcher was last asked to install something: until it begins it takes a moment.
    property real asked: 0
    /// What was asked for and did not begin yet.
    property string wanted: ""
    property var scanned: ({})

    function of(id: string): var {
        return root.rows.find(r => r.id === id) ?? null;
    }

    function expect(id: string): void {
        root.wanted = id;
        root.asked = Date.now();
        root.look();
    }

    function look(): void {
        reader.running = false;
        if (!root.front)
            return;
        reader.command = ["python3", GamesConfig.script, "downloads", "--wait", Date.now() - root.asked < 900000 ? "60" : "0"];
        reader.running = true;
    }

    onFrontChanged: root.look()
    onRowsChanged: {
        const ids = root.rows.map(r => r.id);
        if (ids.join("\n") === root.ids.join("\n"))
            return;
        root.ids = ids;
        // Steam's are in the library from the moment they begin, and it was read before.
        const news = ids.filter(id => id.startsWith("steam:") && !root.scanned[id] && !["downloading", "updating"].includes(GameLibrary.find(id)?.state));
        if (news.length > 0) {
            root.scanned = news.reduce((all, id) => Object.assign(all, { [id]: true }), Object.assign({}, root.scanned));
            GameLibrary.scan();
        }
    }

    Process {
        id: reader
        command: []
        stdout: SplitParser {
            onRead: line => {
                let read;
                try {
                    read = JSON.parse(line);
                } catch (e) {
                    return;
                }
                if (read.downloads)
                    root.rows = read.downloads;
                else if (read.changed?.length > 0 && read.ok === undefined)
                    GameLibrary.scan();
            }
        }
        // Hidden or with a game open, it may go on: what was last known stays.
        onExited: code => {
            if (code === 0 && root.front)
                root.rows = [];
        }
    }
}
