import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import Quickshell
import Quickshell.Io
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

        source: active ? Qt.resolvedUrl("WallpaperSelectorWindow.qml") : ""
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
