pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

/**
 * The sounds of moving in the hub. They are made by sounds/make.py, and nobody else's.
 *
 * pw-play plays each one and ends, as in the shell's SoundService: Qt Multimedia would stay
 * in memory with its decoders for as long as the gaming mode does.
 */
Singleton {
    id: root

    /// When many things change at once, only the first of these is heard.
    readonly property var order: ["launch", "error", "favorite", "open", "close", "page", "accept", "move"]
    property string next: ""
    property real last: 0

    function play(name: string): void {
        if (!GamesConfig.ready || !GamesConfig.options.sounds)
            return;
        if (root.next === "")
            Qt.callLater(root.flush);
        if (root.next === "" || root.order.indexOf(name) < root.order.indexOf(root.next))
            root.next = name;
    }

    function flush(): void {
        const name = root.next, now = Date.now();
        root.next = "";
        // Held down, an arrow goes faster than the ear.
        if (name === "" || now - root.last < 70)
            return;
        root.last = now;
        root.start(name);
    }

    function start(name: string): void {
        Quickshell.execDetached(["pw-play", "--volume", Math.max(0, Math.min(1, GamesConfig.options.soundVolume)).toFixed(3), "--media-role", "Game", Quickshell.shellPath(`sounds/${name}.wav`)]);
    }

    /// The gaming mode opening and closing.
    function greet(name: string): void {
        if (GamesConfig.options.sounds)
            root.start(name);
    }

    // The mouse, the keyboard and the controller all end in these.
    Connections {
        target: HubState
        function onZoneChanged(): void {
            root.play("move");
        }
        function onNavChanged(): void {
            root.play("move");
        }
        function onBarChanged(): void {
            root.play("move");
        }
        function onActionChanged(): void {
            root.play("move");
        }
        function onRowChanged(): void {
            root.play("move");
        }
        function onPlacesChanged(): void {
            root.play("move");
        }
        function onPageChanged(): void {
            root.play("page");
        }
        function onFilterChanged(): void {
            root.play("page");
        }
        function onSheetChanged(): void {
            root.play(HubState.sheet !== "" ? "open" : "close");
        }
        function onSearchingChanged(): void {
            root.play(HubState.searching ? "open" : "close");
        }
        function onMenuChanged(): void {
            root.play(HubState.menu ? "open" : "close");
        }
        function onFailureChanged(): void {
            if (HubState.failure)
                root.play("error");
        }
    }
    Connections {
        target: GameSession
        function onLaunchingChanged(): void {
            if (GameSession.launching)
                root.play("launch");
        }
    }
}
