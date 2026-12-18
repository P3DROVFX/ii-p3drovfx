pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions
import qs.services
import "closedWindows/ClosedWindowsLogic.js" as ClosedWindowsLogic

/**
 * Home workspaces (Settings -> Workspaces): every window of a home's apps opens on its workspace.
 *
 * Hyprland enforces them (~/.config/hypr/hyprland/homes.lua), so it works while the shell restarts.
 * This service turns Config.options.bar.workspaces.homes into what the compositor needs: only the
 * homes active right now (enabled, and in one of their Modes if they name any), with the slot
 * resolved to an absolute workspace id through the workspace map. It writes them to `filePath`
 * and asks Hyprland to re-read it.
 */
Singleton {
    id: root

    readonly property string filePath: FileUtils.trimFileProtocol(`${Directories.state}/user/workspace-homes.lua`)
    readonly property var homes: Config.options.bar.workspaces.homes
    readonly property int count: root.homes.length
    readonly property string fileText: Config.ready ? root.render(root.resolve()) : ""
    property string writtenText: ""

    function resolve(): var {
        const ws = Config.options.bar.workspaces;
        const monitors = HyprlandData.monitors ?? [];
        const modesOn = Config.options.modes?.enable ?? false;
        const activeModes = modesOn ? Modes.activeIds : [];
        const out = [];
        for (const home of root.homes) {
            if (home.enabled === false)
                continue;
            const modes = home.modes ?? [];
            if (modes.length > 0 && !modes.some(id => activeModes.includes(id)))
                continue;
            const classes = (home.apps ?? []).map(app => app.windowClass).filter(c => !!c);
            if (classes.length === 0)
                continue;
            // A screen that is not connected falls back to the plain number on any screen.
            const index = home.screen ? monitors.findIndex(m => m.name === home.screen) : -1;
            const connected = index >= 0 && !monitors[index].disabled;
            // Same per-screen ranges as the bar and the arranger.
            const offset = connected && ws.useWorkspaceMap ? (ws.workspaceMap[index] ?? index * ws.shown) : 0;
            out.push({
                workspace: offset + Math.max(1, Math.floor(home.slot ?? 1)),
                monitor: connected ? home.screen : "",
                classes: classes
            });
        }
        return out;
    }

    function render(resolved): string {
        const q = ClosedWindowsLogic.luaString;
        const lines = resolved.map(h => `    { workspace = ${h.workspace}, monitor = ${q(h.monitor)}, classes = { ${h.classes.map(q).join(", ")} } },`);
        return "-- Written by the shell (services/WorkspaceHomes.qml) from Settings -> Workspaces.\n"
            + "-- Read by ~/.config/hypr/hyprland/homes.lua. Edits here are overwritten.\n"
            + "return {\n" + lines.map(l => l + "\n").join("") + "}\n";
    }

    // An app started by the shell itself ends the engine's quiet login period. A launch that goes
    // through Hyprland's exec dispatcher (dock, launcher) is seen by homes.lua on its own.
    function markIntent(): void {
        Quickshell.execDetached(["hyprctl", "eval", "ii_homes_intent()"]);
    }

    onFileTextChanged: writeTimer.restart()
    // A hot reload finds Config already ready, so fileText never changes on its own.
    Component.onCompleted: writeTimer.restart()

    // Modes and monitors flap together on a switch; write once they settle.
    Timer {
        id: writeTimer
        interval: 200
        onTriggered: {
            if (root.fileText === "" || root.fileText === root.writtenText)
                return;
            root.writtenText = root.fileText;
            homesFile.setText(root.fileText);
        }
    }

    FileView {
        id: homesFile
        path: root.filePath
        atomicWrites: true
        printErrors: false // never read, only written
        onSaved: Quickshell.execDetached(["hyprctl", "eval", "ii_homes_refresh()"])
        onSaveFailed: error => console.warn(`[WorkspaceHomes] can't write ${root.filePath}: ${error}`)
    }
}
