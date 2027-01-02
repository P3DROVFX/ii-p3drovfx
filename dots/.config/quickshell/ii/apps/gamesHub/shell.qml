// Gaming mode: the entry point scripts/gameMode/swap.sh starts in place of shell.qml.
// The library of games takes the place of the desktop, and nothing of the full shell is
// here: no bar, dock, island, widgets, edit mode, media mode or notifications, nor the
// services behind them.
//
// It is a root of its own, as settingsApp is, so `qs.` here is only this folder. At the root
// of the shell it would still load the code of GlobalStates, and with it of most services:
// QML loads every singleton that a file could use, used or not.
//
// Differences from shell.qml's pragmas: no UseQApplication, since QtWidgets is only for the
// tray's menus. The reasons for the others are in shell.qml.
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
            onHome: root.show()
        }
    }

    /// An empty workspace, where the hub is what there is.
    function show(): void {
        if (surface.covered)
            Hyprland.dispatch("hl.dsp.focus({ workspace = 'empty' })");
        else
            surface.takeKeyboard();
    }

    // The same names as in modules/ii/overlay/Overlay.qml, where they enter.
    GlobalShortcut {
        name: "gamesHubToggle"
        description: "Leaves gaming mode and brings the full shell back"
        onPressed: GamingMode.exit()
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

        /// The commands of Hub.qml, for a remote or a controller: up, down, accept, back…
        function command(name: string): void {
            surface.command(name);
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
        onPressed: Quickshell.execDetached(["sh", "-c", "pidof hyprlock || hyprlock"])
    }
}
