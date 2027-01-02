import qs
import qs.services
import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

Scope {
    id: root

    Loader {
        active: GlobalStates.overlayOpen || OverlayContext.hasPinnedWidgets
        source: active ? Qt.resolvedUrl("OverlayWindow.qml") : ""
    }

    IpcHandler {
        target: "overlay"

        function toggle(): void {
            GlobalStates.overlayOpen = !GlobalStates.overlayOpen;
        }
    }

    GlobalShortcut {
        name: "overlayToggle"
        description: "Toggles overlay on press"

        onPressed: {
            GlobalStates.overlayOpen = !GlobalStates.overlayOpen;
        }
    }

    // Gaming mode. apps/gamesHub registers the same names, so the same key and command close it.
    IpcHandler {
        target: "gamesHub"

        function toggle(): void {
            FullGameMode.enterGamingMode();
        }
    }

    GlobalShortcut {
        name: "gamesHubToggle"
        description: "Restarts the shell into gaming mode, and back"

        onPressed: FullGameMode.enterGamingMode()
    }

    // Performance HUD: `qs -c ii ipc call perfMonitor toggle`
    IpcHandler {
        target: "perfMonitor"

        function toggle(): void {
            OverlayContext.togglePerfMonitor();
        }
        function cycleGpu(): void {
            OverlayContext.perfSampler?.cycleGpu();
        }
        function toggleFpsOnly(): void {
            Config.options.overlay.perfMonitor.fpsOnly = !Config.options.overlay.perfMonitor.fpsOnly;
        }
        function cycleStyle(): void {
            const styles = ["bars", "graph", "text"];
            const current = styles.indexOf(Config.options.overlay.perfMonitor.style);
            Config.options.overlay.perfMonitor.style = styles[(current + 1) % styles.length];
        }
    }

    GlobalShortcut {
        name: "perfMonitorToggle"
        description: "Shows or hides the performance HUD"

        onPressed: OverlayContext.togglePerfMonitor()
    }
}
