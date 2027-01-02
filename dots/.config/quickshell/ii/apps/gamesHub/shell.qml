// Gaming mode: the entry point scripts/gameMode/swap.sh starts in place of shell.qml.
// The library of games takes the place of the desktop, and nothing of the full shell is
// here: no bar, dock, island, widgets, edit mode, media mode or notifications, nor the
// services behind them.
//
// It is a root of its own, as settingsApp is, so `qs.` here is only this folder. At the root
// of the shell it would still load the code of GlobalStates, and with it of most services:
// QML loads every singleton that a file could use, used or not.
//
// Differences from shell.qml's pragmas: no UseQApplication, since QtWidgets would only be
// for the menus of the tray, which ui/TrayMenu.qml draws by itself. The reasons for the others are in shell.qml.
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000
//@ pragma Env QSG_NO_DEPTH_BUFFER=1
//@ pragma Env QSG_ATLAS_WIDTH=512
//@ pragma Env QSG_ATLAS_HEIGHT=512
//@ pragma Env QT_FFMPEG_DECODING_HW_DEVICE_TYPES=
//@ pragma Env QT_FFMPEG_ENCODING_HW_DEVICE_TYPES=
//@ pragma DefaultEnv __GL_YIELD=USLEEP

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.ui
import qs.services

ShellRoot {
    id: root

    Component.onCompleted: {
        root.keepFocused();
        GameLibrary.scan();
    }

    // With the settings read: they say whether there are sounds.
    readonly property bool ready: GamesConfig.ready
    onReadyChanged: HubSound.greet("enter")

    /// The hub is on one screen: the chosen one, or the one that had the focus.
    readonly property var screen: Quickshell.screens.find(s => s.name === root.screenName) ?? Quickshell.screens[0]
    property string focusedName: ""
    readonly property string screenName: GamesConfig.options.monitor || root.focusedName

    function keepFocused(): void {
        if (root.focusedName === "")
            root.focusedName = Hyprland.focusedMonitor?.name ?? "";
    }

    Connections {
        target: Hyprland
        function onFocusedMonitorChanged(): void {
            root.keepFocused();
        }
    }

    HubSurface {
        id: surface
        screen: root.screen
    }

    LazyLoader {
        active: GamesConfig.ready && GamesConfig.options.showBar

        HubBar {
            screen: root.screen
        }
    }

    /// Over the game, on the screen with the focus.
    LazyLoader {
        id: menu
        // Until it has left the screen.
        property bool wanted: false
        active: menu.wanted
        onActiveChanged: if (!menu.active)
            Qt.callLater(gc)

        MenuWindow {
            screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? root.screen
            onGone: menu.wanted = false
            // A game that was paused stays so, and the hub says it.
            onHub: {
                root.show();
                HubState.menu = false;
            }
        }
    }

    Connections {
        target: HubState
        function onMenuChanged(): void {
            if (HubState.menu)
                menu.wanted = true;
        }
    }

    /// The menu of a program of the tray.
    LazyLoader {
        id: tray
        property bool wanted: false
        active: tray.wanted
        onActiveChanged: if (!tray.active)
            Qt.callLater(gc)

        TrayWindow {
            screen: root.screen
            onGone: tray.wanted = false
        }
    }

    Connections {
        target: HubTray
        function onChosenChanged(): void {
            if (HubTray.chosen)
                tray.wanted = true;
        }
    }

    /// An empty workspace, where the hub is what there is.
    function show(): void {
        const from = Hyprland.focusedMonitor ?? surface.monitor;
        if (surface.covered || from !== surface.monitor)
            HubState.cameFrom = from?.activeWorkspace?.id ?? 0;
        if (from !== surface.monitor)
            Hyprland.dispatch(`hl.dsp.focus({ monitor = ${JSON.stringify(root.screen.name)} })`);
        if (surface.covered) {
            Hyprland.dispatch("hl.dsp.focus({ workspace = 'empty' })");
        } else {
            surface.takeKeyboard();
        }
    }

    /// Hub.qml's commands, and "home": the menu over a game, and from the hub back to the game.
    function command(name: string): void {
        if (surface.locked)
            return;
        if (HubTray.chosen)
            name === "home" ? HubTray.chosen = null : tray.item?.command(name);
        else if (HubState.menu)
            name === "home" ? HubState.closeMenu() : menu.item?.command(name);
        else if (name !== "home")
            surface.command(name);
        else if (!surface.inFront)
            GameSession.current?.state === "running" ? HubState.openMenu() : root.show();
        else if (HubState.view === "playing" && !HubState.browsing)
            HubState.returnToGame();
        else if (HubState.sheet !== "")
            HubState.sheet = "";
        else
            HubState.go("home", "rows");
    }

    Connections {
        target: HubPad
        function onPressed(name: string): void {
            HubState.device = "pad";
            root.command(name);
        }
    }

    // With the screen locked the controller would go on opening games behind it.
    Process {
        id: lockWatch
        command: ["sh", "-c", "sleep 2; while pidof hyprlock >/dev/null; do sleep 2; done"]
        onRunningChanged: surface.locked = running
    }

    // The same names as in modules/ii/overlay/Overlay.qml, so each key is one in both: the shell
    // that is running answers it, and there is never more than one.
    GlobalShortcut {
        name: "gamesHubToggle"
        description: "Leaves gaming mode and brings the full shell back"
        onPressed: GamingMode.exit()
    }

    GlobalShortcut {
        name: "overlayToggle"
        description: "The menu over the game, and from the hub back to the game"
        onPressed: {
            HubState.device = "keys";
            root.command("home");
        }
    }

    IpcHandler {
        target: "gamesHub"

        function toggle(): void {
            GamingMode.exit();
        }

        function show(): void {
            root.show();
        }

        function launch(id: string): void {
            const game = GameLibrary.find(id);
            if (game)
                HubState.play(game);
        }

        /// What a controller asks, for a remote or a test: up, down, accept, back, home…
        function command(name: string): void {
            root.command(name);
        }

        function rescan(): void {
            GameLibrary.scan();
        }
    }

    // The shell's lock screen is gone, but hypridle (lock_cmd) and Super+L still end in
    // this global shortcut while any qs runs.
    GlobalShortcut {
        name: "lock"
        description: "Locks the screen with hyprlock while in gaming mode"
        onPressed: {
            Quickshell.execDetached(["sh", "-c", "pidof hyprlock || hyprlock"]);
            lockWatch.running = true;
        }
    }
}
