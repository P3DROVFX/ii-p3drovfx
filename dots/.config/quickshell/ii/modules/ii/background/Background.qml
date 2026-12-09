pragma ComponentBehavior: Bound

import QtQuick
import Quickshell

// Tablet keeps its combined background and provides its own widget overlay.
Scope {
    id: root

    property Component widgetCanvasOverlay: null
    readonly property int widgetSyncVersion: extras.widgetStateManager.syncVersion
    readonly property alias widgetStateManager: extras.widgetStateManager

    WallpaperPanel {
        widgetStateManager: extras.widgetStateManager
    }

    BackgroundExtras {
        id: extras
        widgetCanvasOverlay: root.widgetCanvasOverlay
    }
}
