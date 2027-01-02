pragma Singleton

import QtQuick
import Quickshell

/**
 * Leaving the gaming mode: this process ends and the full shell starts in its place.
 *
 * Entering is FullGameMode.enterGamingMode(), in the full shell. It is the one that changes
 * Hyprland's options and puts them back, so this side does not need to know about them.
 */
Singleton {
    id: root

    /// From the moment it is asked for. The process is about to be killed.
    property bool leaving: false

    function exit(): void {
        if (root.leaving)
            return;
        root.leaving = true;
        HubSound.greet("leave");
        Quickshell.execDetached(["setsid", "-f", "bash", Quickshell.shellPath("scripts/gameMode/swap.sh"), "exit"]);
    }
}
