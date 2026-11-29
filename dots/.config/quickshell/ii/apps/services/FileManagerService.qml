pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions

/**
 * Slim filesystem backend service for the standalone File Manager app.
 *
 * Prefers the native C++17 binary (`scripts/filemanager/fs_helper`) for <2ms
 * latency and minimal RAM, and transparently falls back to `fs_helper.py`
 * whenever the C++ binary is missing, ABI-incompatible, or fails.
 * Exposes `rebuildHelper()` so an in-app UI button can recompile the C++ binary
 * on Arch, Fedora, and derivatives.
 *
 * Zero background daemons stay alive when idle (`pgrep -P <pid> == 0`).
 */
Singleton {
    id: root

    readonly property string helperBinPath: `${Directories.scriptPath}/filemanager/fs_helper`
    readonly property string helperPyPath: `${Directories.scriptPath}/filemanager/fs_helper.py`
    readonly property string buildScriptPath: `${Directories.scriptPath}/filemanager/build_helper.sh`

    // ── Native C++ accelerator state (UI rebuild button hooks into these) ─
    property bool helperReady: false
    property bool helperChecked: false
    property bool helperCanBuild: false
    property bool helperBuilding: false
    property string helperBuildError: ""
    property string helperCompiler: ""
    property string helperDistro: ""
    readonly property string activeBackend: helperReady ? "cpp" : "python"

    // ── Cached live roots (shared by Sidebar, Home, Details) ────────────
    property var roots: []
    property bool loadingRoots: false

    // ── Internal FIFO queue (bounded: 1 active worker, 0 idle children) ─
    property var _queue: []
    property var _activeJob: null
    property var _rebuildCallback: null

    signal helperStatusChanged()
    signal rootsUpdated()

    function checkHelper(): void {
        if (checkProc.running)
            return;
        checkProc.command = ["bash", root.buildScriptPath, "check"];
        checkProc.running = true;
    }

    function rebuildHelper(callback): void {
        if (buildProc.running)
            return;
        root.helperBuilding = true;
        root.helperBuildError = "";
        root._rebuildCallback = callback || null;
        buildProc.command = ["bash", root.buildScriptPath, "rebuild"];
        buildProc.running = true;
    }

    function _enqueue(args, cb, allowFallback): void {
        root._queue.push({
            args: args,
            cb: cb || null,
            usedCpp: root.helperReady,
            allowFallback: allowFallback !== false
        });
        root._pumpQueue();
    }

    function _pumpQueue(): void {
        if (workerProc.running || root._queue.length === 0)
            return;
        const job = root._queue.shift();
        root._activeJob = job;
        const cmd = job.usedCpp
            ? [root.helperBinPath].concat(job.args)
            : ["python3", root.helperPyPath].concat(job.args);
        workerProc.command = cmd;
        workerProc.running = true;
    }

    function _finishActiveJob(exitCode: int, stdoutText: string): void {
        const job = root._activeJob;
        root._activeJob = null;
        if (!job) {
            root._pumpQueue();
            return;
        }

        let parsed = null;
        const trimmed = String(stdoutText ?? "").trim();
        if (trimmed.length > 0) {
            try {
                parsed = JSON.parse(trimmed);
            } catch (e) {
                parsed = null;
            }
        }

        // If native C++ binary failed to exec or produced non-JSON, seamlessly fall back to Python.
        if (job.usedCpp && job.allowFallback && (parsed === null || (exitCode !== 0 && !parsed.error))) {
            root.helperReady = false;
            root.helperStatusChanged();
            root._queue.unshift({
                args: job.args,
                cb: job.cb,
                usedCpp: false,
                allowFallback: false
            });
            root._pumpQueue();
            return;
        }

        if (!parsed) {
            parsed = { ok: false, error: `Helper exited with code ${exitCode}` };
        }
        if (job.cb) {
            try {
                job.cb(parsed);
            } catch (e) {
                console.warn("[FileManagerService] callback error:", e);
            }
        }
        root._pumpQueue();
    }

    // ── High-level filesystem API ───────────────────────────────────────
    function listDir(path: string, showHidden: bool, cb): void {
        root._enqueue(["list", "--path", String(path ?? ""), "--hidden", showHidden ? "1" : "0"], cb, true);
    }

    function searchDir(rootPath: string, query: string, showHidden: bool, limit: int, cb): void {
        const lim = limit > 0 ? limit : 200;
        root._enqueue([
            "search",
            "--root", String(rootPath ?? ""),
            "--query", String(query ?? ""),
            "--hidden", showHidden ? "1" : "0",
            "--limit", String(lim)
        ], cb, true);
    }

    function loadRoots(cb): void {
        root.loadingRoots = true;
        root._enqueue(["roots"], res => {
            root.loadingRoots = false;
            if (res && res.ok && Array.isArray(res.roots)) {
                root.roots = res.roots;
                root.rootsUpdated();
            }
            if (cb)
                cb(res);
        }, true);
    }

    function loadTrash(cb): void {
        root._enqueue(["trash-list"], cb, true);
    }

    function loadRecent(limit: int, cb): void {
        const lim = limit > 0 ? limit : 36;
        root._enqueue(["recent", "--limit", String(lim)], cb, true);
    }

    function loadMeta(path: string, cb): void {
        root._enqueue(["meta", "--path", String(path ?? "")], cb, true);
    }

    function loadDu(path: string, limit: int, cb): void {
        const lim = limit > 0 ? limit : 6;
        root._enqueue(["du", "--path", String(path ?? ""), "--limit", String(lim)], cb, true);
    }

    function createFolder(parentPath: string, name: string, cb): void {
        root._enqueue(["mkdir", "--parent", String(parentPath ?? ""), "--name", String(name ?? "")], cb, true);
    }

    function createFile(parentPath: string, name: string, cb): void {
        root._enqueue(["touch", "--parent", String(parentPath ?? ""), "--name", String(name ?? "New document.txt")], cb, true);
    }

    function renameItem(path: string, newName: string, cb): void {
        root._enqueue(["rename", "--path", String(path ?? ""), "--name", String(newName ?? "")], cb, true);
    }

    function trashItems(paths, cb): void {
        root._enqueue(["trash", "--paths-json", JSON.stringify(paths ?? [])], cb, true);
    }

    function restoreTrash(trashNames, cb): void {
        root._enqueue(["trash-restore", "--names-json", JSON.stringify(trashNames ?? [])], cb, true);
    }

    function deleteTrash(trashNames, cb): void {
        root._enqueue(["trash-delete", "--names-json", JSON.stringify(trashNames ?? [])], cb, true);
    }

    function emptyTrash(cb): void {
        root._enqueue(["trash-empty"], cb, true);
    }

    function ejectMount(mountPoint: string, cb): void {
        root._enqueue(["eject", "--mount", String(mountPoint ?? "")], cb, true);
    }

    function compressItems(paths, destArchive: string, cb): void {
        root._enqueue(["compress", "--paths-json", JSON.stringify(paths ?? []), "--dest", String(destArchive ?? "")], cb, true);
    }

    function extractArchive(archivePath: string, destDir: string, cb): void {
        root._enqueue(["extract", "--path", String(archivePath ?? ""), "--dest", String(destDir ?? "")], cb, true);
    }

    function openWithDefault(path: string): void {
        const p = String(path ?? "").trim();
        if (p.length === 0)
            return;
        Quickshell.execDetached(["xdg-open", p]);
    }

    function openInTerminal(dirPath: string): void {
        const dir = String(dirPath ?? "").trim() || FileUtils.trimFileProtocol(Directories.home);
        const term = String(Config.options?.apps?.terminal ?? "foot").trim() || "foot";
        Quickshell.execDetached(["sh", "-c", 'cd "$1" && exec "$2"', "sh", dir, term]);
    }

    // ── Processes (one-shot only, 0 idle children) ──────────────────────
    Process {
        id: checkProc
        stdout: StdioCollector {
            onStreamFinished: {
                let parsed = null;
                try {
                    parsed = JSON.parse(text.trim());
                } catch (e) {
                    parsed = null;
                }
                root.helperChecked = true;
                if (parsed && parsed.ok) {
                    root.helperReady = !!parsed.ready;
                    root.helperCanBuild = !!parsed.canBuild;
                    root.helperCompiler = String(parsed.compiler ?? "");
                    root.helperDistro = String(parsed.distro ?? "");
                } else {
                    root.helperReady = false;
                }
                root.helperStatusChanged();
            }
        }
    }

    Process {
        id: buildProc
        stdout: StdioCollector {
            onStreamFinished: {
                let parsed = null;
                try {
                    parsed = JSON.parse(text.trim());
                } catch (e) {
                    parsed = null;
                }
                root.helperBuilding = false;
                if (parsed && parsed.ok && parsed.ready) {
                    root.helperReady = true;
                    root.helperBuildError = "";
                    root.helperCompiler = String(parsed.compiler ?? root.helperCompiler);
                    root.helperDistro = String(parsed.distro ?? root.helperDistro);
                } else {
                    root.helperReady = false;
                    root.helperBuildError = String(parsed?.error ?? "Build failed");
                }
                root.helperStatusChanged();
                const cb = root._rebuildCallback;
                root._rebuildCallback = null;
                if (cb)
                    cb(root.helperReady, root.helperBuildError);
            }
        }
    }

    Process {
        id: workerProc
        property string _buf: ""
        stdout: StdioCollector {
            onStreamFinished: workerProc._buf = text
        }
        onExited: (exitCode, exitStatus) => {
            const out = workerProc._buf;
            workerProc._buf = "";
            root._finishActiveJob(exitCode, out);
        }
    }

    Component.onCompleted: root.checkHelper()
}
