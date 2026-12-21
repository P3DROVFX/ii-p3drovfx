pragma ComponentBehavior: Bound

import QtQuick
import Quickshell

Scope {
    id: root

    property QtObject widgetStateManager: null
    property bool prioritizeStartup: false

    Variants {
        model: Quickshell.screens

        BackgroundRoot {
            widgetStateManager: root.widgetStateManager
            prioritizeStartup: root.prioritizeStartup
        }
    }
}
