pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

/**
 * Real async file copy/move queue service for the standalone File Manager app.
 *
 * Spawns `scripts/filemanager/transfer_worker.py` ONLY while a transfer is active
 * (0 idle child processes). Supports real Pause, Resume, Cancel (with partial cleanup),
 * smoothed speed/ETA streaming, auto-clearing finished jobs after 6s, and clean
 * shutdown on app exit.
 */
Singleton {
    id: root

    readonly property string workerScriptPath: `${Directories.scriptPath}/filemanager/transfer_worker.py`

    // Active & queued transfers: [{ id, op, paths, fromDir, toDir, fromName, toName, label, count, done, total, speed, eta, status, currentFile, error, destPaths }]
    property var transfers: []
    property string activeJobId: ""
    property int _seq: 1
    // Updated by filemanager.qml (`root.active`) so completion notifications only fire when unfocused.
    property bool windowFocused: true
    // Active file conflict waiting for user resolution: { jobId, name, src, dst, srcSize, dstSize, srcMtime, dstMtime, isDir } or null
    property var pendingConflict: null
    property double _lastShellPushMs: 0

    signal transferFinished(var job)
    signal transferFailed(var job)

    function _fmtBytes(b: real): string {
        if (!b || b <= 0) return "0 B";
        const u = ["B", "KB", "MB", "GB", "TB"];
        const i = Math.min(u.length - 1, Math.floor(Math.log(b) / Math.log(1024)));
        return (b / Math.pow(1024, i)).toFixed(i === 0 ? 0 : 1) + " " + u[i];
    }

    function _fmtEta(sec: real): string {
        if (!sec || !isFinite(sec) || sec <= 0) return "";
        if (sec < 60) return Math.ceil(sec) + "s";
        const m = Math.floor(sec / 60);
        const s = Math.ceil(sec % 60);
        return m < 60 ? `${m}m ${s}s` : `${Math.floor(m / 60)}h ${m % 60}m`;
    }

    function _pushShellProgress(job, force: bool): void {
        if (!job) return;
        const now = Date.now();
        if (!force && (now - root._lastShellPushMs) < 380)
            return;
        root._lastShellPushMs = now;
        const pct = job.total > 0 ? Math.min(100, Math.round((job.done / job.total) * 100)) : 0;
        const verb = job.op === "move" ? "Moving"
            : (job.op === "extract" ? "Extracting"
            : (job.op === "compress" ? "Compressing" : "Copying"));
        const icon = job.op === "move" ? "drive_file_move"
            : ((job.op === "extract" || job.op === "compress") ? "folder_zip" : "content_copy");
        const payload = JSON.stringify({
            id: job.id,
            op: job.op,
            icon: icon,
            status: job.status,
            percent: pct,
            message: `${verb} ${job.currentFile || job.label}`,
            label: job.label,
            done: job.done,
            total: job.total,
            speed: job.speed,
            speedText: job.speed > 0 ? (root._fmtBytes(job.speed) + "/s") : "",
            progressText: job.total > 1 ? `${root._fmtBytes(job.done)} / ${root._fmtBytes(job.total)}` : "",
            etaText: root._fmtEta(job.eta),
            indeterminate: (job.op === "extract" || job.op === "compress") && job.speed <= 0
        });
        Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "fileTransfer", "update", payload]);
    }

    function _pushShellFinish(job, state: string, summary: string, body: string): void {
        if (!job) return;
        const unfocused = !root.windowFocused;
        const payload = JSON.stringify({
            id: job.id,
            state: state,
            doneText: summary,
            summary: summary,
            body: body,
            notifyUnfocused: unfocused && state !== "cleared"
        });
        // Try shell IPC first (updates Dynamic Island + clears Live Notification + posts shell notification if unfocused).
        // If shell is stopped AND window is unfocused, fall back to notify-send so desktop notifications still work.
        if (unfocused && state !== "cleared") {
            const urg = state === "failed" ? "critical" : "normal";
            Quickshell.execDetached([
                "sh", "-c",
                "qs -c ii ipc call fileTransfer finish \"$1\" >/dev/null 2>&1 || notify-send -a 'File Manager' -i system-file-manager -u \"$2\" \"$3\" \"$4\"",
                "sh", payload, urg, summary, body
            ]);
        } else {
            Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "fileTransfer", "finish", payload]);
        }
    }

    function _baseName(p: string): string {
        const s = String(p ?? "").replace(/\/+$/, "");
        if (!s || s === "/") return "/";
        const idx = s.lastIndexOf("/");
        return idx >= 0 ? s.slice(idx + 1) : s;
    }

    function _parentDir(p: string): string {
        const s = String(p ?? "").replace(/\/+$/, "");
        const idx = s.lastIndexOf("/");
        return idx <= 0 ? "/" : s.slice(0, idx);
    }

    function enqueue(paths, destDir: string, op: string): string {
        const list = Array.isArray(paths) ? paths.filter(Boolean) : [];
        const dest = String(destDir ?? "").trim();
        if (list.length === 0 || dest.length === 0)
            return "";
        const mode = (op === "move" || op === "extract" || op === "compress") ? op : "copy";
        const id = `tr-${Date.now().toString(36)}-${root._seq++}`;
        const fromDir = root._parentDir(String(list[0]));
        const firstName = root._baseName(String(list[0]));
        const label = mode === "compress" ? root._baseName(dest)
            : (list.length === 1 ? firstName : `${firstName} +${list.length - 1}`);
        const job = {
            id: id,
            op: mode,
            paths: list.slice(),
            fromDir: fromDir,
            toDir: dest,
            fromName: root._baseName(fromDir),
            toName: mode === "compress" ? root._baseName(root._parentDir(dest)) : root._baseName(dest),
            label: label,
            count: list.length,
            done: 0,
            total: 1,
            speed: 0,
            eta: 0,
            status: "queued",
            currentFile: firstName,
            error: "",
            destPaths: []
        };
        root.transfers = (root.transfers ?? []).concat([job]);
        root._pump();
        return id;
    }

    function enqueueExtract(archivePath: string, destDir: string): string {
        return root.enqueue([archivePath], destDir, "extract");
    }

    function enqueueCompress(paths, destArchivePath: string): string {
        return root.enqueue(paths, destArchivePath, "compress");
    }

    function resolveConflict(action: string, applyToAll: bool): void {
        if (!root.pendingConflict)
            return;
        const act = String(action ?? "skip").toLowerCase();
        const cmd = (act === "cancel") ? "cancel" : (applyToAll ? (act + "_all") : act);
        root.pendingConflict = null;
        if (workerProc.running) {
            try { workerProc.write(cmd + "\n"); } catch (e) {}
        }
    }

    function _patchJob(id: string, patch): void {
        const list = root.transfers ?? [];
        const next = [];
        for (let i = 0; i < list.length; i++) {
            const j = list[i];
            next.push(j.id === id ? Object.assign({}, j, patch) : j);
        }
        root.transfers = next;
    }

    function _removeJob(id: string): void {
        root.transfers = (root.transfers ?? []).filter(j => j.id !== id);
    }

    function _findJob(id: string): var {
        const list = root.transfers ?? [];
        for (let i = 0; i < list.length; i++) {
            if (list[i].id === id)
                return list[i];
        }
        return null;
    }

    function _pump(): void {
        if (workerProc.running)
            return;
        const list = root.transfers ?? [];
        for (let i = 0; i < list.length; i++) {
            const j = list[i];
            if (j.status === "queued") {
                root.activeJobId = j.id;
                root._patchJob(j.id, { status: "running" });
                workerProc.command = [
                    "python3", "-u", root.workerScriptPath,
                    "--op", j.op,
                    "--paths-json", JSON.stringify(j.paths),
                    "--dest", j.toDir
                ];
                workerProc.running = true;
                return;
            }
        }
        root.activeJobId = "";
    }

    function togglePause(id: string): void {
        const job = root._findJob(id);
        if (!job || job.status === "done" || job.status === "error")
            return;
        if (id === root.activeJobId && workerProc.running) {
            if (job.status === "running") {
                workerProc.write("pause\n");
                root._patchJob(id, { status: "paused", speed: 0 });
            } else if (job.status === "paused") {
                workerProc.write("resume\n");
                root._patchJob(id, { status: "running" });
            }
        } else {
            root._patchJob(id, { status: job.status === "paused" ? "queued" : "paused" });
            root._pump();
        }
    }

    function cancel(id: string): void {
        const job = root._findJob(id);
        if (!job)
            return;
        if (id === root.activeJobId && workerProc.running) {
            workerProc.write("cancel\n");
        } else {
            root._removeJob(id);
        }
    }

    function dismiss(id: string): void {
        root._clearIds = (root._clearIds ?? []).filter(e => e.id !== id);
        root._removeJob(id);
    }

    function shutdown(): void {
        if (workerProc.running) {
            try { workerProc.write("cancel\n"); } catch (e) {}
            workerProc.running = false;
        }
        root.activeJobId = "";
    }

    function _handleLine(rawLine: string): void {
        const line = String(rawLine ?? "").trim();
        if (!line || !root.activeJobId)
            return;
        let msg;
        try { msg = JSON.parse(line); } catch (e) { return; }
        const id = root.activeJobId;
        const ev = String(msg.event ?? "");
        if (ev === "progress") {
            root._patchJob(id, {
                status: String(msg.status ?? "running"),
                done: Number(msg.done ?? 0),
                total: Math.max(1, Number(msg.total ?? 1)),
                speed: Number(msg.speed ?? 0),
                eta: Number(msg.eta ?? 0),
                currentFile: String(msg.currentFile ?? "")
            });
            const cur = root._findJob(id);
            if (cur)
                root._pushShellProgress(cur, msg.status === "paused");
        } else if (ev === "conflict") {
            root._patchJob(id, { status: "paused", speed: 0 });
            root.pendingConflict = {
                jobId: id,
                name: String(msg.name ?? ""),
                src: String(msg.src ?? ""),
                dst: String(msg.dst ?? ""),
                srcSize: Number(msg.srcSize ?? 0),
                dstSize: Number(msg.dstSize ?? 0),
                srcMtime: Number(msg.srcMtime ?? 0),
                dstMtime: Number(msg.dstMtime ?? 0),
                isDir: msg.isDir === true
            };
        } else if (ev === "done") {
            root.pendingConflict = null;
            const destPaths = Array.isArray(msg.destPaths) ? msg.destPaths : [];
            const tot = Math.max(1, Number(msg.total ?? 1));
            root._patchJob(id, {
                status: "done",
                done: tot,
                total: tot,
                speed: 0,
                eta: 0,
                destPaths: destPaths
            });
            const finished = root._findJob(id);
            if (finished) {
                const targetDir = finished.op === "compress" ? root._parentDir(finished.toDir) : finished.toDir;
                FileManagerService.directoryMutated(targetDir);
                if (finished.op === "move") {
                    const seen = {};
                    for (let i = 0; i < finished.paths.length; i++) {
                        const par = root._parentDir(String(finished.paths[i]));
                        if (!seen[par]) {
                            seen[par] = true;
                            FileManagerService.directoryMutated(par);
                        }
                    }
                }
                const verb = finished.op === "move" ? "Moved"
                    : (finished.op === "extract" ? "Extracted"
                    : (finished.op === "compress" ? "Compressed" : "Copied"));
                const summary = `${verb} ${finished.label}`;
                const body = `${finished.count} ${finished.count === 1 ? "item" : "items"} → ${finished.toName}`;
                root._pushShellFinish(finished, "completed", summary, body);
                root.transferFinished(finished);
            }
            root._scheduleClear(id);
        } else if (ev === "cancelled") {
            root.pendingConflict = null;
            const cancelled = root._findJob(id);
            if (cancelled)
                root._pushShellFinish(cancelled, "cleared", "", "");
            root._removeJob(id);
        } else if (ev === "error") {
            root.pendingConflict = null;
            const errMsg = String(msg.error ?? "Transfer failed");
            root._patchJob(id, { status: "error", error: errMsg, speed: 0 });
            const failed = root._findJob(id);
            if (failed) {
                root._pushShellFinish(failed, "failed", `Transfer failed: ${failed.label}`, errMsg);
                root.transferFailed(failed);
            }
            root._scheduleClear(id);
        }
    }

    property var _clearIds: []
    function _scheduleClear(id: string): void {
        root._clearIds.push({ id: id, at: Date.now() + 6000 });
        if (!clearTimer.running)
            clearTimer.start();
    }

    Timer {
        id: clearTimer
        interval: 500
        repeat: true
        onTriggered: {
            const now = Date.now();
            const keep = [];
            for (let i = 0; i < root._clearIds.length; i++) {
                const e = root._clearIds[i];
                if (now >= e.at)
                    root._removeJob(e.id);
                else
                    keep.push(e);
            }
            root._clearIds = keep;
            if (keep.length === 0)
                clearTimer.stop();
        }
    }

    Process {
        id: workerProc
        stdinEnabled: true

        stdout: SplitParser {
            onRead: data => root._handleLine(data)
        }

        onExited: (exitCode, exitStatus) => {
            const id = root.activeJobId;
            root.activeJobId = "";
            if (id) {
                const j = root._findJob(id);
                if (j && j.status !== "done" && j.status !== "error")
                    root._removeJob(id);
            }
            root._pump();
        }
    }
}
