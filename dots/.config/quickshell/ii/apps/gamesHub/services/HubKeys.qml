pragma Singleton

import QtQuick
import Quickshell

/**
 * What each key asks for, with the same names that a controller uses.
 */
Singleton {
    id: root

    readonly property var keys: ({
            [Qt.Key_Up]: "up",
            [Qt.Key_Down]: "down",
            [Qt.Key_Left]: "left",
            [Qt.Key_Right]: "right",
            [Qt.Key_Return]: "accept",
            [Qt.Key_Enter]: "accept",
            [Qt.Key_Escape]: "back",
            [Qt.Key_Menu]: "menu",
            [Qt.Key_F10]: "menu",
            [Qt.Key_PageUp]: "previous",
            [Qt.Key_PageDown]: "next",
            [Qt.Key_Tab]: "tabNext",
            [Qt.Key_Backtab]: "tabPrevious"
        })
    /// The ones that are letters while something is typed.
    readonly property var letters: ({
            [Qt.Key_W]: "up",
            [Qt.Key_S]: "down",
            [Qt.Key_A]: "left",
            [Qt.Key_D]: "right",
            [Qt.Key_Space]: "accept",
            [Qt.Key_Backspace]: "back",
            [Qt.Key_Q]: "tabPrevious",
            [Qt.Key_E]: "tabNext",
            [Qt.Key_F]: "favorite",
            [Qt.Key_M]: "menu",
            [Qt.Key_I]: "details",
            [Qt.Key_Slash]: "search"
        })
    readonly property var withControl: ({
            [Qt.Key_F]: "search",
            [Qt.Key_Z]: "undo",
            [Qt.Key_Left]: "tabPrevious",
            [Qt.Key_Right]: "tabNext"
        })

    /// The command of a key, or "" when it has none. With `typing`, letters are letters.
    function nameOf(event: var, typing: bool): string {
        let name = "";
        if (event.modifiers & Qt.ControlModifier)
            name = root.withControl[event.key] ?? "";
        else
            name = root.keys[event.key] ?? (typing ? "" : root.letters[event.key] ?? "");
        // Holding Enter is not pressing it again: it would turn the computer off.
        return event.isAutoRepeat && !["up", "down", "left", "right"].includes(name) ? "" : name;
    }
}
