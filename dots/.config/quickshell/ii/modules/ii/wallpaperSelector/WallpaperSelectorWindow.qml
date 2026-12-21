pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs
import qs.modules.common
import qs.services

PanelWindow {
    id: panelWindow
    visible: GlobalStates.wallpaperSelectorOpen && !GlobalStates.islandOwnsWallpaper
    screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]
    readonly property HyprlandMonitor monitor: Hyprland.monitorFor(panelWindow.screen)
    property bool monitorIsFocused: (Hyprland.focusedMonitor?.id == monitor?.id)

    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "quickshell:wallpaperSelector"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
    color: "transparent"

    anchors.top: true
    margins {
        top: BarPlacement.vertical ? Appearance.sizes.hyprlandGapsOut : Appearance.sizes.barHeight + Appearance.sizes.hyprlandGapsOut
    }

    mask: Region {
        item: content
    }

    implicitHeight: Appearance.sizes.wallpaperSelectorHeight
    implicitWidth: Appearance.sizes.wallpaperSelectorWidth

    onVisibleChanged: {
        if (visible) {
            Qt.callLater(() => {
                if (panelWindow && panelWindow.visible)
                    GlobalFocusGrab.addDismissable(panelWindow);
            });
        } else {
            GlobalFocusGrab.removeDismissable(panelWindow);
        }
    }
    Component.onCompleted: {
        Qt.callLater(() => {
            if (panelWindow && panelWindow.visible) {
                GlobalFocusGrab.addDismissable(panelWindow);
            }
        });
    }
    Component.onDestruction: {
        GlobalFocusGrab.removeDismissable(panelWindow);
    }
    Connections {
        target: GlobalFocusGrab
        function onDismissed() {
            if (panelWindow.visible)
                GlobalStates.wallpaperSelectorOpen = false;
        }
    }

    WallpaperSelectorContent {
        id: content
        anchors {
            fill: parent
        }
    }
}
