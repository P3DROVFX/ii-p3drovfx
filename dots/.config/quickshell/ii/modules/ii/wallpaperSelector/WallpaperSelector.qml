import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

Scope {
    id: root

    RetainedLoader {
        id: wallpaperSelectorLoader
        // The island draws the picker itself when it owns it; two surfaces showing the
        // same browser is the duplicate-surface bug. See IslandPolicy.ownsWallpaper.
        requested: GlobalStates.wallpaperSelectorOpen && !GlobalStates.islandOwnsWallpaper
        retainFor: 400
        asynchronous: false

        sourceComponent: PanelWindow {
            id: panelWindow
            visible: wallpaperSelectorLoader.requested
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
    }

    function toggleWallpaperSelector(target = "desktop") {
        if (Config.options.wallpaperSelector.useSystemFileDialog) {
            Wallpapers.openFallbackPicker(Appearance.m3colors.darkmode, target === "lockscreen");
            return;
        }
        if (!GlobalStates.wallpaperSelectorOpen) {
            GlobalStates.wallpaperSelectorTarget = target;
        }
        GlobalStates.wallpaperSelectorOpen = !GlobalStates.wallpaperSelectorOpen;
    }

    IpcHandler {
        target: "wallpaperSelector"

        function toggle(): void {
            root.toggleWallpaperSelector("desktop");
        }

        function toggleLockscreen(): void {
            root.toggleWallpaperSelector("lockscreen");
        }

        function toggleLightmode(): void {
            root.toggleWallpaperSelector("lightmode");
        }

        function random(): void {
            Wallpapers.randomFromCurrentFolder();
        }
    }

    GlobalShortcut {
        name: "wallpaperSelectorToggle"
        description: "Toggle wallpaper selector"
        onPressed: {
            root.toggleWallpaperSelector();
        }
    }

    GlobalShortcut {
        name: "wallpaperSelectorRandom"
        description: "Select random wallpaper in current folder"
        onPressed: {
            Wallpapers.randomFromCurrentFolder();
        }
    }
}
