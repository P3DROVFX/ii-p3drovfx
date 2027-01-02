// Gaming mode: the entry point scripts/gameMode/swap.sh starts in place of shell.qml.
// The library of games takes the place of the desktop, and nothing of the full shell is
// here: no bar, dock, island, widgets, edit mode, media mode or notifications, nor the
// services behind them. It imports only qs.services.games and qs.modules.ii.gamesHub, which
// import nothing else of the shell (scripts/tests/test_gaming_mode_contract.py).
//
// Differences from shell.qml's pragmas: no UseQApplication, since QtWidgets is only for the
// tray's menus. The reasons for the others are in shell.qml.
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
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
import qs.modules.ii.gamesHub
import qs.services.games

ShellRoot {
    id: root

    Component.onCompleted: GameLibrary.scan()

    HubSurface {}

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

        function launch(id: string): void {
            GameSession.launch(id);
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
