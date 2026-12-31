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

    property var _allDiscoverResults: []
    property bool _hasDiscoverCache: false
    property string _currentQuery: ""
    property int _discoverSeq: 0
    property int _activeDiscoverSeq: 0
    property var _pendingDiscover: null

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
    property var installConflict: null
    property var publishInitPrompt: null

    property string _pendingInstallTheme: ""
    property bool _pendingInstallApply: false
    property string _awaitingApplyTheme: ""
    property string _awaitingApplyVersion: ""

    Connections {
        target: HyprlandEnv
        function onCursorApplyFinished(theme: string, ok: bool, error: string) {
            if (root._awaitingApplyTheme === "" || theme !== root._awaitingApplyTheme) return;
            const ver = root._awaitingApplyVersion || "1.0.0";
            root._awaitingApplyTheme = "";
            root._awaitingApplyVersion = "";
            if (ok) {
                root._setStatus(Translation.tr("Installed and applied %1 (v%2).").arg(theme).arg(ver), false);
            } else {
                root._setStatus(
                    Translation.tr("Installed %1 (v%2), but could not apply it: %3").arg(theme).arg(ver).arg(error || Translation.tr("unknown error")),
                    true
                );
            }
        }
    }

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

    function _matchesQuery(row: var, query: string): bool {
        const terms = String(query ?? "").trim().toLowerCase().split(/\s+/).filter(t => t !== "");
        if (terms.length === 0) return true;
        const haystack = [
            row?.slug ?? "",
            row?.cursorId ?? "",
            row?.name ?? "",
            row?.title ?? "",
            row?.description ?? "",
            row?.author ?? ""
        ].join(" ").toLowerCase();
        return terms.every(t => haystack.indexOf(t) >= 0);
    }

    function _applyLocalFilter() {
        const q = root._currentQuery;
        root.discoverResults = Array.from(root._allDiscoverResults ?? []).filter(r => root._matchesQuery(r, q));
    }

    function _startDiscover(limit: int, force: bool) {
        root._discoverSeq += 1;
        root._activeDiscoverSeq = root._discoverSeq;
        root.discovering = true;
        root.discoverError = "";
        root.discoverStale = false;
        const args = ["discover", "--query", "", "--limit", String(limit || 30)];
        if (force) args.push("--force");
        discoverProc.seq = root._activeDiscoverSeq;
        discoverProc.command = root._runPy(args);
        discoverProc.running = true;
    }

    function discover(query: string, limit: int, force: bool) {
        root._currentQuery = String(query ?? "");
        const lim = limit || 30;
        if (root._hasDiscoverCache && !force) {
            root._applyLocalFilter();
            return;
        }
        if (discoverProc.running) {
            root._pendingDiscover = { "limit": lim, "force": Boolean(force) };
            return;
        }
        root._startDiscover(lim, Boolean(force));
    }

    function clearInstallConflict() {
        root.installConflict = null;
    }

    function clearPublishInitPrompt() {
        root.publishInitPrompt = null;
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

    function installPack(slug: string, nameOverride: string, applyNow: bool, overwrite: bool) {
        if (actionProc.running || slug === "") return;
        root.installConflict = null;
        root.working = true;
        root.busySlug = slug;
        root._pendingInstallApply = Boolean(applyNow);
        root._setStatus(Translation.tr("Installing %1…").arg(slug), false);
        const args = ["install", slug];
        if (nameOverride && nameOverride.trim() !== "")
            args.push("--name", nameOverride.trim());
        if (overwrite)
            args.push("--overwrite");
        actionProc.action = "install";
        actionProc.command = root._runPy(args);
        actionProc.running = true;
    }

    function updatePack(themeName: string, applyNow: bool) {
        if (actionProc.running || themeName === "") return;
        root.installConflict = null;
        root.working = true;
        root.busySlug = themeName;
        root._pendingInstallApply = Boolean(applyNow);
        root._setStatus(Translation.tr("Updating %1…").arg(themeName), false);
        actionProc.action = "update";
        actionProc.command = root._runPy(["update", themeName]);
        actionProc.running = true;
    }

    function publishPack(packPath: string, repoName: string, cursorId: string, description: string, version: string, isPrivate: bool, overwrite: bool, initCollection: bool) {
        if (actionProc.running) return;
        root.publishInitPrompt = null;
        const repo = (repoName && repoName.trim() !== "") ? repoName.trim() : "ii-cursors";
        const cid = (cursorId && cursorId.trim() !== "") ? cursorId.trim() : "";
        root.working = true;
        root.busySlug = cid !== "" ? `${repo}:${cid}` : repo;
        root._pendingInstallApply = false;
        root._setStatus(
            cid !== ""
                ? Translation.tr("Publishing %1 to %2…").arg(cid).arg(repo)
                : Translation.tr("Publishing to %1…").arg(repo),
            false
        );
        const args = ["publish", "--pack", packPath, "--repo", repo, "--version", version || "1.0.0"];
        if (cid !== "") args.push("--cursor-id", cid);
        if (description && description.trim() !== "") args.push("--description", description.trim());
        if (isPrivate) args.push("--private");
        if (overwrite) args.push("--overwrite");
        if (initCollection) args.push("--init-collection");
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
        property int seq: 0
        stdout: StdioCollector {
            id: discoverOut
        }
        onExited: code => {
            const isLatest = discoverProc.seq === root._activeDiscoverSeq;
            const pending = root._pendingDiscover;
            root._pendingDiscover = null;
            root.discovering = false;

            if (isLatest) {
                let data = null;
                try { data = JSON.parse(String(discoverOut.text)); } catch (_err) {}
                if (code !== 0 || !data || !data.ok) {
                    root.discoverError = data?.error ?? Translation.tr("Could not reach GitHub.");
                } else {
                    root._allDiscoverResults = data.results ?? [];
                    root._hasDiscoverCache = true;
                    root._applyLocalFilter();
                    root.discoverStale = data.stale === true;
                    if (data.warning) root.discoverError = String(data.warning);
                }
            }

            if (pending) {
                root._startDiscover(pending.limit, pending.force);
            }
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
                if (data && data.conflict === true) {
                    root.installConflict = {
                        "slug": String(data.slug ?? ""),
                        "theme": String(data.theme ?? ""),
                        "existingDir": String(data.existingDir ?? ""),
                        "suggestedRename": String(data.suggestedRename ?? (String(data.theme ?? "Cursor") + "-2")),
                        "applyNow": root._pendingInstallApply,
                        "message": String(data.error ?? Translation.tr("A local theme with this name already exists."))
                    };
                    root._setStatus(root.installConflict.message, true);
                    return;
                }
                if (data && data.needsInitConfirm === true) {
                    root.publishInitPrompt = {
                        "repoSlug": String(data.repoSlug ?? ""),
                        "message": String(data.error ?? Translation.tr("This repository is not yet a Cursor Store collection."))
                    };
                    root._setStatus(root.publishInitPrompt.message, true);
                    return;
                }
                root._setStatus(data?.error ?? Translation.tr("Action failed."), true);
                return;
            }
            if (actionProc.action === "install" || actionProc.action === "update") {
                const theme = String(data.theme ?? "");
                const ver = String(data.version ?? "1.0.0");
                if (root._pendingInstallApply && theme !== "") {
                    root._awaitingApplyTheme = theme;
                    root._awaitingApplyVersion = ver;
                    root._setStatus(Translation.tr("Installed %1 (v%2). Applying cursor…").arg(theme).arg(ver), false);
                } else {
                    root._awaitingApplyTheme = "";
                    root._awaitingApplyVersion = "";
                    root._setStatus(Translation.tr("Installed %1 (v%2).").arg(theme).arg(ver), false);
                }
                HyprlandEnv.refreshAfterCursorInstall(theme, root._pendingInstallApply);
                root.refreshInstalled();
                root.checkUpdates();
                root.discover(root._currentQuery, 30, true);
            } else if (actionProc.action === "publish") {
                const repoLabel = data.repoSlug || data.slug;
                const cursorLabel = data.cursorId || data.theme || data.slug;
                root._setStatus(
                    data.reusedRepo
                        ? Translation.tr("Published %1 (v%2) into %3.").arg(cursorLabel).arg(data.version).arg(repoLabel)
                        : Translation.tr("Created %1 and published %2 (v%3).").arg(repoLabel).arg(cursorLabel).arg(data.version),
                    false
                );
                root.refreshInstalled();
                root.checkUpdates();
            } else if (actionProc.action === "unlink") {
                root._setStatus(Translation.tr("Unlinked %1 from GitHub updates.").arg(data.theme), false);
                root.refreshInstalled();
                root.checkUpdates();
                root.discover(root._currentQuery, 30, true);
            }
        }
    }
}
