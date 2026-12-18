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

    /// Where a home's apps open: { workspace, monitor }.
    function placeOf(home): var {
        const ws = Config.options.bar.workspaces;
        const monitors = HyprlandData.monitors ?? [];
        // A screen that is not connected falls back to the plain number on any screen.
        const index = home.screen ? monitors.findIndex(m => m.name === home.screen) : -1;
        const connected = index >= 0 && !monitors[index].disabled;
        // Same per-screen ranges as the bar and the arranger.
        const offset = connected && ws.useWorkspaceMap ? (ws.workspaceMap[index] ?? index * ws.shown) : 0;
        return {
            workspace: offset + Math.max(1, Math.floor(home.slot ?? 1)),
            monitor: connected ? home.screen : ""
        };
    }

    /// What Hyprland enforces for one home right now: { workspace, monitor, classes }, or null
    /// while it is off, outside its Modes or has no app.
    function resolveHome(home): var {
        if (home.enabled === false)
            return null;
        const modes = home.modes ?? [];
        const activeModes = (Config.options.modes?.enable ?? false) ? Modes.activeIds : [];
        if (modes.length > 0 && !modes.some(id => activeModes.includes(id)))
            return null;
        const classes = (home.apps ?? []).map(app => app.windowClass).filter(c => !!c);
        if (classes.length === 0)
            return null;
        return Object.assign(root.placeOf(home), { classes: classes });
    }

    function resolve(): var {
        return Array.from(root.homes).map(home => root.resolveHome(home)).filter(h => h !== null);
    }

    function render(resolved): string {
        const q = ClosedWindowsLogic.luaString;
        const lines = resolved.map(h => `    { workspace = ${h.workspace}, monitor = ${q(h.monitor)}, classes = { ${h.classes.map(q).join(", ")} } },`);
        return "-- Written by the shell (services/WorkspaceHomes.qml) from Settings -> Workspaces.\n"
            + "-- Read by ~/.config/hypr/hyprland/homes.lua. Edits here are overwritten.\n"
            + "return {\n" + lines.map(l => l + "\n").join("") + "}\n";
    }

    // ── Editor (Settings -> Workspaces) ─────────────────────────────────────────────────
    // A sub-page is loaded by URL and takes no arguments, so what it edits lives here.
    property int editIndex: -1 // -1: a new home
    property var draft: root.blankHome()
    // Set while the editor's app picker is open: HyprAppPickerPage hands its pick here instead
    // of making a window rule.
    property bool pickingApp: false

    function blankHome(): var {
        return { apps: [], slot: 1, screen: "", modes: [], enabled: true };
    }

    function beginNew(prefill): void {
        root.editIndex = -1;
        root.draft = Object.assign(root.blankHome(), prefill ?? {});
    }

    function beginEdit(index: int): void {
        root.editIndex = index;
        root.draft = JSON.parse(JSON.stringify(root.homes[index]));
    }

    // Reassigned whole, so every binding on the draft sees the change.
    function setDraft(key: string, value): void {
        const next = Object.assign({}, root.draft);
        next[key] = value;
        root.draft = next;
    }

    function appEntry(cls: string): var {
        return { name: HyprlandRules.appLabel(cls), icon: AppSearch.guessIcon(cls), windowClass: cls };
    }

    function addDraftApp(cls: string): void {
        root.pickingApp = false;
        if (root.draft.apps.some(app => app.windowClass === cls))
            return;
        root.setDraft("apps", root.draft.apps.concat([root.appEntry(cls)]));
    }

    function removeDraftApp(cls: string): void {
        root.setDraft("apps", root.draft.apps.filter(app => app.windowClass !== cls));
    }

    function writeHomes(list): void {
        Config.options.bar.workspaces.homes = list;
    }

    function saveDraft(): void {
        const list = JSON.parse(JSON.stringify(root.homes));
        if (root.editIndex < 0) {
            list.push(root.draft);
            // The editor stays on what was saved, so saving it again is not a second home.
            root.editIndex = list.length - 1;
        } else {
            list[root.editIndex] = root.draft;
        }
        root.writeHomes(list);
        root.offerMove(root.draft);
    }

    function deleteEdited(): void {
        const list = JSON.parse(JSON.stringify(root.homes));
        list.splice(root.editIndex, 1);
        root.writeHomes(list);
        root.editIndex = -1;
    }

    function setEnabled(index: int, enabled: bool): void {
        const list = JSON.parse(JSON.stringify(root.homes));
        list[index].enabled = enabled;
        root.writeHomes(list);
    }

    function homeLabel(home): string {
        return (home.apps ?? []).map(app => app.name || app.windowClass).join(", ");
    }

    /// A home that was just made or changed does not move windows already open elsewhere: it
    /// applies on their next open, and a notification offers to move them now.
    function offerMove(home): void {
        const target = root.resolveHome(home);
        if (target === null)
            return;
        const away = Array.from(HyprlandData.windowList ?? []).filter(w => target.classes.includes(w.class)
            && w.workspace?.id !== target.workspace && (w.workspace?.id ?? 0) > 0);
        if (away.length === 0)
            return;
        moveOffer.running = false;
        moveOffer.addresses = away.map(w => w.address);
        moveOffer.command = ["notify-send", "-a", "Shell", "-A", "move=" + Translation.tr("Move now"),
            Translation.tr("Home workspaces"),
            Translation.tr("%1 is open on workspace %2. Move it to its home, workspace %3?")
                .arg(HyprlandRules.appLabel(away[0].class)).arg(away[0].workspace.id).arg(target.workspace)];
        moveOffer.running = true;
    }

    function placeNow(address: string): void {
        Quickshell.execDetached(["hyprctl", "eval", `ii_homes_place('${address}')`]);
    }

    Process {
        id: moveOffer
        property var addresses: []
        stdout: StdioCollector {
            onStreamFinished: {
                if (this.text.trim() !== "move")
                    return;
                for (const address of moveOffer.addresses)
                    root.placeNow(address);
            }
        }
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
