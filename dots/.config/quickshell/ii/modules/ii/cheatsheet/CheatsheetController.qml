pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs
import qs.modules.common

Scope {
    id: root

    property bool activated: false
    readonly property bool requested: GlobalStates.cheatsheetOpen || (Config.ready
        && Persistent.ready
        && (Quickshell.env("II_CHEATSHEET_CACHE_PROBE") === "1"
            || (PanelSchedule.afterFirstPaint && Config.options.cheatsheet.keepLastTabLoaded)))

    onRequestedChanged: if (root.requested) root.activated = true
    Component.onCompleted: if (root.requested) root.activated = true

    Loader {
        active: root.requested || root.activated
        asynchronous: !GlobalStates.cheatsheetOpen
        source: active ? Qt.resolvedUrl("Cheatsheet.qml") : ""
    }

    GlobalShortcut {
        name: "cheatsheetToggle"
        description: "Toggles cheatsheet on press"
        onPressed: {
            GlobalStates.toggleCheatsheet();
        }
    }

    GlobalShortcut {
        name: "cheatsheetOpen"
        description: "Opens cheatsheet on press"
        onPressed: {
            GlobalStates.cheatsheetOpen = true;
        }
    }

    GlobalShortcut {
        name: "cheatsheetClose"
        description: "Closes cheatsheet on press"
        onPressed: {
            GlobalStates.closeCheatsheet();
        }
    }
}
