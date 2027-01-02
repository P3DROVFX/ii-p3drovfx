pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

/**
 * The wallpaper of the shell, for the workspaces that have windows: see
 * services/Wallpapers.qml and modules/ii/background. Here it is always a picture that does not
 * move, also of a video: for that, the frame the shell takes its colours from.
 */
Singleton {
    id: root

    property var background: ({})
    readonly property var videos: [".mp4", ".mkv", ".webm", ".avi", ".mov", ".m4v", ".ogv"]
    readonly property bool dark: HubTheme.m3background.hslLightness < 0.5

    function of(screen: var): string {
        const b = root.background;
        if (b.useWallpaperEngine)
            return "/tmp/wpe_screenshot.png";
        // As `key` is written there: a screen that says who it is goes by that, and not by its port.
        const key = `${(screen?.model ?? "").trim()}/${(screen?.serialNumber ?? "").trim()}`;
        const own = (b.monitorWallpapers ?? []).find(m => m.key ? m.key === key : m.monitor === screen?.name)?.path;
        const light = !root.dark && b.useSeparateLightModeWallpaper ? b.lightModeWallpaperPath : "";
        const path = own || light || b.wallpaperPath || "";
        if (root.videos.some(end => path.toLowerCase().endsWith(end)))
            return b.thumbnailPath ?? "";
        return path || Quickshell.shellPath("../../assets/images/default_wallpaper.png");
    }

    FileView {
        id: file
        path: `${GamesConfig.configDir}/illogical-impulse/config.json`
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                root.background = JSON.parse(file.text()).background ?? {};
            } catch (e) {
                console.warn("[HubWallpaper] config.json:", e);
            }
        }
    }
}
