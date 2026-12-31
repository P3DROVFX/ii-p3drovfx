pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions

/**
 * Community cursor pack store backed by plain git and GitHub repos tagged
 * with `ii-p3drovfx-cursor`. Mirrors PresetStore without requiring a server.
 */
Singleton {
    id: root

    readonly property string scriptPath: FileUtils.trimFileProtocol(`${Directories.scriptPath}/hyprland/cursor_store.py`)
    readonly property string homeDir: FileUtils.trimFileProtocol(String(Directories.home ?? ""))
    readonly property string pythonBin: {
        const venv = String(Quickshell.env("ILLOGICAL_IMPULSE_VIRTUAL_ENV") ?? "").trim();
        if (venv !== "")
            return venv.replace(/^~\//, root.homeDir + "/") + "/bin/python";
        return "python3";
    }

    property var discoverResults: []
    property bool discovering: false
    property string discoverError: ""
    property bool discoverStale: false

    property var installed: []
    property var updates: ({})
    property bool checkingUpdates: false

    property bool working: false
    property string busySlug: ""
    property string statusText: ""
    property bool statusError: false
    property var pendingPublishTheme: null

    property string _pendingInstallTheme: ""
    property bool _pendingInstallApply: false

    function _runPy(args: var): var {
        return [
            "bash", "-c",
            "py=\"$1\"; script=\"$2\"; shift 2; "
            + "if [ -x \"$py\" ] && \"$py\" -c 'import PIL' >/dev/null 2>&1; then exec \"$py\" \"$script\" \"$@\"; "
            + "else exec python3 \"$script\" \"$@\"; fi",
            "cursor-store",
            root.pythonBin,
            root.scriptPath
        ].concat(args);
    }

    function _setStatus(msg: string, isErr: bool) {
        root.statusText = msg;
        root.statusError = isErr;
    }

    function discover(query: string, limit: int, force: bool) {
        if (discoverProc.running) return;
        root.discovering = true;
        root.discoverError = "";
        root.discoverStale = false;
        const args = ["discover", "--query", String(query ?? ""), "--limit", String(limit || 30)];
        if (force) args.push("--force");
        discoverProc.command = root._runPy(args);
        discoverProc.running = true;
    }

    function refreshInstalled() {
        if (installedProc.running) return;
        installedProc.command = root._runPy(["installed"]);
        installedProc.running = true;
    }

    function checkUpdates() {
        if (updatesProc.running) return;
        root.checkingUpdates = true;
        updatesProc.command = root._runPy(["check-updates"]);
        updatesProc.running = true;
    }

    function installPack(slug: string, nameOverride: string, applyNow: bool) {
        if (actionProc.running || slug === "") return;
        root.working = true;
        root.busySlug = slug;
        root._pendingInstallApply = applyNow;
        root._setStatus(Translation.tr("Installing %1…").arg(slug), false);
        const args = ["install", slug];
        if (nameOverride && nameOverride.trim() !== "")
            args.push("--name", nameOverride.trim());
        actionProc.action = "install";
        actionProc.command = root._runPy(args);
        actionProc.running = true;
    }

    function updatePack(themeName: string, applyNow: bool) {
        if (actionProc.running || themeName === "") return;
        root.working = true;
        root.busySlug = themeName;
        root._pendingInstallApply = applyNow;
        root._setStatus(Translation.tr("Updating %1…").arg(themeName), false);
        actionProc.action = "update";
        actionProc.command = root._runPy(["update", themeName]);
        actionProc.running = true;
    }

    function publishPack(packPath: string, repoName: string, description: string, version: string, isPrivate: bool) {
        if (actionProc.running) return;
        root.working = true;
        root.busySlug = repoName;
        root._pendingInstallApply = false;
        root._setStatus(Translation.tr("Publishing %1 to GitHub…").arg(repoName), false);
        const args = ["publish", "--pack", packPath, "--repo", repoName, "--version", version || "1.0.0"];
        if (description && description.trim() !== "") args.push("--description", description.trim());
        if (isPrivate) args.push("--private");
        actionProc.action = "publish";
        actionProc.command = root._runPy(args);
        actionProc.running = true;
    }

    function unlinkPack(themeName: string) {
        if (actionProc.running || themeName === "") return;
        root.working = true;
        root.busySlug = themeName;
        actionProc.action = "unlink";
        actionProc.command = root._runPy(["unlink", themeName]);
        actionProc.running = true;
    }

    Process {
        id: discoverProc
        stdout: StdioCollector {
            id: discoverOut
        }
        onExited: code => {
            root.discovering = false;
            let data = null;
            try { data = JSON.parse(String(discoverOut.text)); } catch (_err) {}
            if (code !== 0 || !data || !data.ok) {
                root.discoverError = data?.error ?? Translation.tr("Could not reach GitHub.");
                return;
            }
            root.discoverResults = data.results ?? [];
            root.discoverStale = data.stale === true;
            if (data.warning) root.discoverError = String(data.warning);
        }
    }

    Process {
        id: installedProc
        stdout: StdioCollector {
            id: installedOut
        }
        onExited: code => {
            if (code !== 0) return;
            try {
                const data = JSON.parse(String(installedOut.text));
                if (data.ok) root.installed = data.installed ?? [];
            } catch (_err) {}
        }
    }

    Process {
        id: updatesProc
        stdout: StdioCollector {
            id: updatesOut
        }
        onExited: code => {
            root.checkingUpdates = false;
            if (code !== 0) return;
            try {
                const data = JSON.parse(String(updatesOut.text));
                if (data.ok) root.updates = data.updates ?? ({});
            } catch (_err) {}
        }
    }

    Process {
        id: actionProc
        property string action: ""
        stdout: StdioCollector {
            id: actionOut
        }
        onExited: code => {
            root.working = false;
            root.busySlug = "";
            let data = null;
            try { data = JSON.parse(String(actionOut.text)); } catch (_err) {}
            if (code !== 0 || !data || !data.ok) {
                root._setStatus(data?.error ?? Translation.tr("Action failed."), true);
                return;
            }
            if (actionProc.action === "install" || actionProc.action === "update") {
                const theme = String(data.theme ?? "");
                root._setStatus(
                    root._pendingInstallApply
                        ? Translation.tr("Installed and applied %1 (v%2).").arg(theme).arg(data.version ?? "1.0.0")
                        : Translation.tr("Installed %1 (v%2).").arg(theme).arg(data.version ?? "1.0.0"),
                    false
                );
                HyprlandEnv.refreshAfterCursorInstall(theme, root._pendingInstallApply);
                root.refreshInstalled();
                root.discover("", 30, false);
            } else if (actionProc.action === "publish") {
                root._setStatus(
                    Translation.tr("Published %1 (v%2) to %3.").arg(data.slug).arg(data.version).arg(data.htmlUrl),
                    false
                );
                root.refreshInstalled();
            } else if (actionProc.action === "unlink") {
                root._setStatus(Translation.tr("Unlinked %1 from GitHub updates.").arg(data.theme), false);
                root.refreshInstalled();
                root.discover("", 30, false);
            }
        }
    }
}
