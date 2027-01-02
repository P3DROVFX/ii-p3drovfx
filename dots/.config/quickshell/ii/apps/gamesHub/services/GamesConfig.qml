pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

/**
 * The gaming mode's own settings, in gaming-mode.json beside config.json.
 *
 * Config and Appearance are the full shell's, and bring all its settings and the services
 * behind them. The gaming mode exists to not have them in memory. scripts/games reads the
 * same file.
 */
Singleton {
    id: root

    readonly property alias options: adapter
    property bool ready: false

    readonly property string home: Quickshell.env("HOME")
    readonly property string configDir: Quickshell.env("XDG_CONFIG_HOME") || `${root.home}/.config`
    readonly property string cacheDir: `${Quickshell.env("XDG_CACHE_HOME") || `${root.home}/.cache`}/quickshell/games`
    readonly property string runtimeDir: `${Quickshell.env("XDG_RUNTIME_DIR")}/ii-games`
    readonly property string script: Quickshell.shellPath("scripts/games/games.py")

    /// Every list of the home, in the order they have until somebody changes it.
    readonly property var everyList: ["continue", "favorites", "launchers", "emulators", "new", "steam", "stores", "available"]
    /// Goes up when the lists above change, for who has the ones of before written in the file.
    readonly property int version: 2

    /// It is in the file, which is where scripts/games reads it from.
    signal emulatorChosen

    function chooseEmulator(system: string, program: string): void {
        file.chose = true;
        if (adapter.emulators[system] === program)
            file.tell();
        else
            adapter.emulators = Object.assign({}, adapter.emulators, { [system]: program });
    }

    function bringUpToDate(): void {
        if (adapter.version >= root.version)
            return;
        const before = Array.from(adapter.lists);
        adapter.lists = root.everyList.filter(name => name === "launchers" || before.includes(name));
        adapter.version = root.version;
    }

    FileView {
        id: file
        property bool chose: false
        function tell(): void {
            if (!file.chose)
                return;
            file.chose = false;
            root.emulatorChosen();
        }
        onSaved: file.tell()
        path: `${root.configDir}/illogical-impulse/gaming-mode.json`
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onAdapterUpdated: if (root.ready) writeAdapter()
        onLoaded: {
            root.ready = true;
            root.bringUpToDate();
        }
        onLoadFailed: {
            // Nothing is written before there is something to write.
            adapter.version = root.version;
            root.ready = true;
        }

        JsonAdapter {
            id: adapter

            property int version: 0
            /// The screen the hub is on. Empty is the one with the focus when it starts.
            property string monitor: ""
            /// As pt_BR. Empty is the system's.
            property string language: ""
            property bool showBar: true
            /// Reads the controllers. Off, only the keyboard and the mouse move in the hub.
            property bool controller: true
            /// Pauses the game while the menu is over it. One that is online can lose its connection.
            property bool pauseInMenu: false
            property bool sounds: true
            /// From 0 to 1, over the volume of the system.
            property real soundVolume: 0.25
            /// Where programs of the terminal open. Empty is the first that is found.
            property string terminal: ""

            /// "banner" (the game and two lists), "lists" or "hero".
            property string layout: "banner"
            /// The lists of the home, in order: see GameLibrary.list().
            property list<string> lists: ["continue", "favorites", "launchers", "emulators", "new", "steam", "stores", "available"]

            /// Folders of ROMs besides the ones that are found by themselves.
            property list<string> romFolders: []
            /// { system: emulator }, as `games.py emulators` names them. "retroarch:core" chooses a core too.
            property var emulators: ({})
            /// Launchers that are not read, by the name `games.py doctor` gives them.
            property list<string> sourcesOff: []

            /// For games this shell runs itself. Steam, Heroic and Lutris have their own switches.
            property bool gamemode: true
            property bool mangohud: false
            /// Downloads the covers and banners that no launcher has on this machine.
            property bool downloadArt: true
            /// Plays the trailer of a game of Steam behind the home, with no sound, when the focus rests on it.
            property bool videos: true
        }
    }
}
