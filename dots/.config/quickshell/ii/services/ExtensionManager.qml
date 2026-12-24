pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common
import qs.modules.common.extensions

/**
 * Third-party shell extensions, kept outside the shell's own tree (.github/EXTENSIONS.md).
 *
 * Two processes share extensions.json: Settings installs, toggles and removes; the shell
 * only follows the file and runs the services of what is enabled. An extension stays off
 * after it is installed, so none of its code runs before the user turns it on.
 */
Singleton {
    id: root

    readonly property bool isSettingsApp: Quickshell.env("II_SETTINGS_APP") === "1"

    // { id: { path, isLocal, repoUrl, commit, enabled, revision, manifest } }
    property var installed: ({})
    readonly property var ids: Object.keys(root.installed).sort()
    property bool ready: false
    property string lastError: ""
    readonly property bool busy: job.running
    readonly property string busyId: job.running ? job.extensionId : ""

    /// What is being installed right now, as it was asked for.
    property string busySource: ""

    // [{ id, repo, name, description, icon, stars, verified }] from GitHub's ii-extension topic
    property var discovered: []
    /// The ones that are not installed yet.
    readonly property var available: {
        const repos = Object.values(root.installed).map(entry => root._repoOf(entry.repoUrl));
        return root.discovered.filter(item => !root.installed[item.id] && !repos.includes(item.repo.toLowerCase()));
    }

    /// The extension whose own settings page is open.
    property string openId: ""

    // { id: ExtensionHandle }, enabled extensions only
    property var handles: ({})

    /// Creates the singleton in the shell; the registry does the rest.
    function load(): void {}

    /// Cached for an hour by the helper. Without a connection the list just stays as it is.
    function discover(): void {
        if (!discovery.running)
            discovery.running = true;
    }

    function _repoOf(url: string): string {
        return (/github\.com[\/:]([^\/]+\/[^\/]+?)(?:\.git)?\/?$/.exec(url ?? "")?.[1] ?? "").toLowerCase();
    }

    function install(source: string): void {
        if (job.running)
            return;
        root.busySource = source;
        root._run("", ["install", source, Directories.extensionsPath, Directories.extensionConfigsPath], result => {
            if (root.installed[result.id]) {
                root.lastError = Translation.tr("%1 is already installed").arg(result.id);
                return;
            }
            root._put(result.id, {
                path: result.path,
                isLocal: result.isLocal,
                repoUrl: result.repoUrl ?? "",
                commit: result.commit,
                enabled: false,
                revision: 0,
                manifest: result.manifest
            });
        });
    }

    function setEnabled(id: string, enabled: bool): void {
        const entry = root.installed[id];
        if (!entry || root.busy || entry.enabled === enabled)
            return;
        root._put(id, Object.assign({}, entry, { enabled: enabled }));
        if (!enabled)
            root._run(id, ["cleanup", entry.path], () => {});
    }

    /// Fetches the latest commit, or re-reads a local folder.
    function update(id: string): void {
        const entry = root.installed[id];
        if (!entry)
            return;
        const args = entry.isLocal ? ["read", entry.path] : ["update", id, Directories.extensionsPath];
        root._run(id, args, result => {
            if (result.changed === false)
                return;
            root._put(id, Object.assign({}, root.installed[id], {
                commit: result.commit,
                manifest: result.manifest,
                revision: (entry.revision ?? 0) + 1
            }));
        });
    }

    function uninstall(id: string): void {
        const entry = root.installed[id];
        if (!entry || root.busy)
            return;
        root._put(id, null);
        root._run(id, ["remove", entry.path, Directories.extensionsPath, entry.enabled ? "1" : "0"], result => {
            root.lastError = result.warning;
        });
    }

    function _put(id: string, entry: var): void {
        const next = Object.assign({}, root.installed);
        if (entry)
            next[id] = entry;
        else
            delete next[id];
        root.installed = next;
        registry.setText(JSON.stringify(next, null, 2) + "\n");
        root._sync();
    }

    function _run(id: string, args: var, done: var): void {
        if (job.running)
            return;
        root.lastError = "";
        job.extensionId = id;
        job.done = done;
        job.command = ["python3", `${Directories.scriptPath}/extensions.py`].concat(args);
        job.running = true;
    }

    function _sync(): void {
        const next = {};
        for (const id in root.handles) {
            const handle = root.handles[id];
            const entry = root.installed[id];
            const updated = entry?.enabled && entry.revision !== handle.entry.revision;
            // Qt keeps compiled QML for the life of the engine: only a reload runs the new code.
            if (updated && !root.isSettingsApp && !GlobalStates.screenLocked) {
                Quickshell.reload(false);
                return;
            }
            if (entry?.enabled && !updated)
                next[id] = handle;
            else
                handle.destroy();
        }
        for (const id of root.ids) {
            if (root.installed[id].enabled && !next[id]) {
                next[id] = handleComponent.createObject(root, {
                    extensionId: id,
                    entry: root.installed[id],
                    runsService: !root.isSettingsApp
                });
            }
        }
        root.handles = next;
        root._mergeTranslations();
    }

    function _mergeTranslations(): void {
        const merged = {};
        for (const id in root.handles)
            Object.assign(merged, root.handles[id].translations);
        Translation.extensionTranslations = merged;
    }

    Component {
        id: handleComponent
        ExtensionHandle {
            onTranslationsChanged: Qt.callLater(root._mergeTranslations)
        }
    }

    FileView {
        id: registry
        path: Directories.extensionsRegistryPath
        watchChanges: true
        atomicWrites: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                root.installed = JSON.parse(text() || "{}");
            } catch (e) {
                console.warn("[Extensions] Cannot read the registry:", e);
                return;
            }
            root._sync();
            root.ready = true;
        }
        onLoadFailed: root.ready = true
    }

    Process {
        id: discovery
        command: ["python3", `${Directories.scriptPath}/extensions.py`, "discover", Directories.extensionsDiscoverCache]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const result = JSON.parse(text);
                    if (result.status === "ok")
                        root.discovered = result.extensions;
                    else
                        console.warn("[Extensions]", result.error);
                } catch (e) {
                    console.warn("[Extensions] Discovery failed:", e);
                }
            }
        }
    }

    Process {
        id: job
        property string extensionId: ""
        property var done: null
        stdout: StdioCollector {
            onStreamFinished: {
                let result;
                try {
                    result = JSON.parse(text);
                } catch (e) {
                    result = { status: "error", error: Translation.tr("The extension helper failed") };
                }
                if (result.status === "ok")
                    job.done?.(result);
                else
                    root.lastError = result.error;
            }
        }
        stderr: StdioCollector {
            onStreamFinished: if (text.trim()) console.warn("[Extensions]", text.trim())
        }
    }

    Connections {
        target: HyprlandConfig
        enabled: !root.isSettingsApp
        function onReloaded() {
            for (const id in root.handles)
                root.handles[id].hyprlandReloaded();
        }
    }
}
