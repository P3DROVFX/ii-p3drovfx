pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

/**
 * The controllers, read by scripts/games/gamepad.py. It says names, the same ones that the
 * keys become in Hub.qml, and ui/HubSurface.qml passes them on.
 */
Singleton {
    id: root

    /// Who the controller is for: "hub", "alone" (the hub, and a game that is open must not
    /// hear it) or "game", when only the middle button is read.
    property string mode: "hub"
    /// "xbox", "playstation" or "nintendo", one for each that is connected.
    property var kinds: []
    readonly property bool connected: root.kinds.length > 0
    readonly property string kind: root.kinds[0] ?? "xbox"

    signal pressed(name: string)

    onModeChanged: root.tell()

    function tell(): void {
        if (reader.running)
            reader.write(`${root.mode}\n`);
    }

    Process {
        id: reader
        property int ends: 0
        command: ["python3", "-I", "-S", Quickshell.shellPath("scripts/games/gamepad.py")]
        running: GamesConfig.ready && GamesConfig.options.controller && reader.ends < 5
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => {
                const words = line.trim().split(" ");
                if (words[0] === "pads")
                    root.kinds = words.slice(1);
                else if (words.length === 2)
                    root.pressed(words[1]);
            }
        }
        onStarted: root.tell()
        onExited: {
            root.kinds = [];
            reader.ends++;
        }
    }
}
