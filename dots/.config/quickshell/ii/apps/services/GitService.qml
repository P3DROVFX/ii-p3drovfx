pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

/**
 * Lazy local Git & GitHub (`gh` CLI) service for the standalone File Manager app.
 *
 * Spawns zero processes on startup; only runs `scripts/filemanager/git_helper.py`
 * when the user opens Repositories or invokes a git action.
 */
Singleton {
    id: root

    readonly property string helperPath: `${Directories.scriptPath}/filemanager/git_helper.py`

    property var identity: ({
        userName: "",
        userEmail: "",
        signing: "",
        ghLoggedIn: false,
        ghUser: "",
        ghProtocol: "",
        ghStatus: ""
    })
    property var repos: []
    property var candidates: []
    property bool loading: false
    property bool loadedOnce: false
    property var gitOp: null // { repo, op, progress } | null

    property var _activeProcs: []
    property var _trackedPaths: []

    signal reposUpdated()

    function shutdown(): void {
        const list = root._activeProcs ?? [];
        for (let i = 0; i < list.length; i++) {
            const p = list[i];
            if (p) {
                try { p.running = false; } catch (_e) {}
                try { p.destroy(); } catch (_e) {}
            }
        }
        root._activeProcs = [];
    }

    Component.onDestruction: root.shutdown()

    function _runHelper(args, callback): void {
        const proc = _procComponent.createObject(root, {
            command: ["python3", root.helperPath].concat(args)
        });
        if (!proc) {
            if (callback) callback({ ok: false, error: "Failed to create process" });
            return;
        }
        root._activeProcs.push(proc);
        proc.finished.connect((outText) => {
            const idx = root._activeProcs.indexOf(proc);
            if (idx >= 0) root._activeProcs.splice(idx, 1);
            let parsed = null;
            try {
                parsed = JSON.parse(outText);
            } catch (_e) {
                parsed = { ok: false, error: outText || "Invalid JSON from git_helper" };
            }
            if (callback) callback(parsed);
            proc.destroy();
        });
        proc.running = true;
    }

    function ensureLoaded(trackedPaths): void {
        const paths = Array.isArray(trackedPaths) ? trackedPaths.slice() : [];
        root._trackedPaths = paths;
        if (!root.loadedOnce)
            root.refresh(paths);
    }

    function refresh(trackedPaths): void {
        const paths = Array.isArray(trackedPaths) ? trackedPaths.slice() : (root._trackedPaths ?? []);
        root._trackedPaths = paths;
        root.loading = true;
        root._runHelper(["summary", "--fast"].concat(paths), (res) => {
            root.loading = false;
            root.loadedOnce = true;
            if (res && res.ok) {
                if (res.identity) root.identity = res.identity;
                if (Array.isArray(res.repos)) root.repos = res.repos;
                root.reposUpdated();
                if (res.ghStale) {
                    root._runHelper(["summary"].concat(paths), (fullRes) => {
                        if (fullRes && fullRes.ok) {
                            if (fullRes.identity) root.identity = fullRes.identity;
                            if (Array.isArray(fullRes.repos)) root.repos = fullRes.repos;
                            root.reposUpdated();
                        }
                    });
                }
            }
        });
    }

    function loadCandidates(trackedPaths, callback): void {
        const paths = Array.isArray(trackedPaths) ? trackedPaths.slice() : (root._trackedPaths ?? []);
        root._runHelper(["scan-candidates"].concat(paths), (res) => {
            if (res && res.ok && Array.isArray(res.candidates)) {
                root.candidates = res.candidates;
            } else {
                root.candidates = [];
            }
            if (callback) callback(root.candidates);
        });
    }

    function repoById(id: string): var {
        const list = root.repos ?? [];
        for (let i = 0; i < list.length; i++) {
            if (list[i].id === id)
                return list[i];
        }
        return null;
    }

    function aheadOf(repo): int {
        if (!repo) return 0;
        const n = Number(repo.ahead || 0);
        if (n > 0) return n;
        const commits = repo.commits ?? [];
        let c = 0;
        for (let i = 0; i < commits.length; i++) {
            if (commits[i] && commits[i].pushed === false)
                c++;
        }
        return c;
    }

    function stage(repoPath: string, filePath: string, staged: bool, callback): void {
        const args = ["stage", "--repo", repoPath, "--staged", staged ? "1" : "0"];
        if (filePath && filePath.length > 0)
            args.push("--file", filePath);
        root._runHelper(args, (res) => {
            if (res && res.ok)
                root.refresh(root._trackedPaths);
            if (callback) callback(res);
        });
    }

    function discard(repoPath: string, filePath: string, callback): void {
        root._runHelper(["discard", "--repo", repoPath, "--file", filePath], (res) => {
            if (res && res.ok)
                root.refresh(root._trackedPaths);
            if (callback) callback(res);
        });
    }

    function commit(repoPath: string, message: string, callback): void {
        root._runHelper(["commit", "--repo", repoPath, "--message", message], (res) => {
            if (res && res.ok)
                root.refresh(root._trackedPaths);
            if (callback) callback(res);
        });
    }

    function checkout(repoPath: string, branch: string, callback): void {
        root._runHelper(["checkout", "--repo", repoPath, "--branch", branch], (res) => {
            if (res && res.ok)
                root.refresh(root._trackedPaths);
            if (callback) callback(res);
        });
    }

    function createBranch(repoPath: string, branch: string, callback): void {
        root._runHelper(["create-branch", "--repo", repoPath, "--branch", branch], (res) => {
            if (res && res.ok)
                root.refresh(root._trackedPaths);
            if (callback) callback(res);
        });
    }

    function runGitOp(repoPath: string, op: string, callback): void {
        if (root.gitOp)
            return;
        root.gitOp = { repo: repoPath, op: op, progress: 0.18 };
        opPulseTimer.restart();
        root._runHelper(["git-op", "--repo", repoPath, "--op", op], (res) => {
            opPulseTimer.stop();
            root.gitOp = { repo: repoPath, op: op, progress: 1.0 };
            opClearTimer.restart();
            root.refresh(root._trackedPaths);
            if (callback) callback(res);
        });
    }

    function registerRepo(input, callback): void {
        const args = [
            "register",
            "--folder", String(input.folder ?? ""),
            "--name", String(input.name ?? ""),
            "--branch", String(input.branch ?? "main"),
            "--visibility", String(input.visibility ?? "public"),
            "--readme", input.readme ? "1" : "0",
            "--push", input.push ? "1" : "0",
            "--ignore", String(input.ignore ?? "None")
        ];
        root._runHelper(args, (res) => {
            if (callback) callback(res);
        });
    }

    Timer {
        id: opPulseTimer
        interval: 220
        repeat: true
        onTriggered: {
            if (!root.gitOp) {
                stop();
                return;
            }
            const next = Math.min(0.92, Number(root.gitOp.progress || 0.2) + 0.08);
            root.gitOp = { repo: root.gitOp.repo, op: root.gitOp.op, progress: next };
        }
    }

    Timer {
        id: opClearTimer
        interval: 450
        repeat: false
        onTriggered: root.gitOp = null
    }

    Component {
        id: _procComponent
        Process {
            id: p
            property string _buf: ""
            signal finished(string outText)
            stdout: SplitParser {
                splitMarker: ""
                onRead: data => { p._buf += data; }
            }
            onExited: (code, status) => {
                p.finished(p._buf.trim());
            }
        }
    }
}
