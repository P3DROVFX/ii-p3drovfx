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
    readonly property string thumbScriptPath: `${Directories.scriptPath}/filemanager/thumb_helper.py`
    readonly property string homeMediaScriptPath: `${Directories.scriptPath}/filemanager/home_media_helper.py`
    readonly property string homeInsightsScriptPath: `${Directories.scriptPath}/filemanager/home_insights_helper.py`
    readonly property string contribScriptPath: `${Directories.scriptPath}/filemanager/contrib_helper.py`

    // ── Phase 8C: real home storage / system insights (lazy, 0 idle children) ─
    property var homeInsights: null
    property bool homeInsightsLoading: false
    property var _homeInsightsCbs: []
    property bool _homeInsightsActive: false
    property bool _insightsCleanActive: false
    property var _insightsCleanCb: null
    property var utilityInfo: null
    // Live/last Google Drive backup state from the running shell service
    // (scripts/gdrive via rclone). Read through its IPC "status" method — the
    // standalone app must never import the shell's services/ tree.
    property var googleDriveStatus: null
    property var contributions: null
    property bool _contribActive: false
    property var _contribCbs: []
    property bool _driveStatusActive: false
    property var _driveStatusCbs: []
    property var _utilityCbs: []
    property bool _utilityActive: false
    property bool _cloudToggleActive: false
    property var _cloudToggleCb: null
    property var _scannerCb: null
    property bool _scannerActive: false
    property var _serverCb: null
    property bool _serverActive: false

    function loadContributions(repos, cb): void {
        if (cb)
            root._contribCbs.push(cb);
        if (root._contribActive || contribProc.running)
            return;
        root._contribActive = true;
        contribProc.command = ["python3", root.contribScriptPath, "--repos-json", JSON.stringify(repos ?? [])];
        contribProc.running = true;
    }

    function loadGoogleDriveStatus(cb): void {
        if (cb)
            root._driveStatusCbs.push(cb);
        if (root._driveStatusActive || driveStatusProc.running)
            return;
        root._driveStatusActive = true;
        driveStatusProc.command = ["qs", "-c", "ii", "ipc", "call", "googleDriveBackup", "status"];
        driveStatusProc.running = true;
    }

    function openGoogleDriveSettings(): void {
        Quickshell.execDetached([
            "qs", "-c", "ii", "ipc", "call", "settings", "openSubPage",
            "tasksAccounts", "widgets/GoogleDriveBackupConfig.qml"
        ]);
    }

    function loadUtilityInfo(tagsJson, cb): void {
        if (cb)
            root._utilityCbs.push(cb);
        if (root._utilityActive || utilityProc.running)
            return;
        root._utilityActive = true;
        utilityProc.command = ["python3", root.homeInsightsScriptPath, "--action", "utility", "--tags-json", String(tagsJson ?? "{}")];
        utilityProc.running = true;
    }

    function cloudToggle(cb): void {
        if (root._cloudToggleActive || cloudToggleProc.running)
            return;
        root._cloudToggleActive = true;
        root._cloudToggleCb = cb || null;
        cloudToggleProc.command = ["python3", root.homeInsightsScriptPath, "--action", "cloud-toggle"];
        cloudToggleProc.running = true;
    }

    function launchScanner(cb): void {
        if (root._scannerActive || scannerProc.running)
            return;
        root._scannerActive = true;
        root._scannerCb = cb || null;
        scannerProc.command = ["simple-scan"];
        scannerProc.running = true;
    }

    function openServerDialog(cb): void {
        if (root._serverActive || serverProc.running)
            return;
        root._serverActive = true;
        root._serverCb = cb || null;
        serverProc.command = ["xdg-open", "smb://"];
        serverProc.running = true;
    }

    function loadHomeInsights(cb, force): void {
        if (cb)
            root._homeInsightsCbs.push(cb);
        if (root._homeInsightsActive || insightsProc.running)
            return;
        root._homeInsightsActive = true;
        root.homeInsightsLoading = true;
        insightsProc.command = ["python3", root.homeInsightsScriptPath, "--action", "overview"]
            .concat(force ? ["--force"] : []);
        insightsProc.running = true;
    }

    function cleanHomeInsights(targets, cb): void {
        if (root._insightsCleanActive || insightsCleanProc.running)
            return;
        root._insightsCleanActive = true;
        root._insightsCleanCb = cb || null;
        insightsCleanProc.command = ["python3", root.homeInsightsScriptPath, "--action", "clean", "--targets-json", JSON.stringify(targets ?? [])];
        insightsCleanProc.running = true;
    }

    // ── Cached disk thumbnail map (path -> cached 320px jpg path) ───────
    property var thumbMap: ({})
    property int thumbRev: 0
    property var _thumbPending: []
    property var _thumbInFlight: ({})
    property bool _thumbActive: false
    property var _homeMediaCbs: []
    property bool _homeMediaActive: false
    property var _sftpMountCb: null
    property bool _sftpMountActive: false
    property var _phoneOnlyCb: null
    property bool _phoneOnlyActive: false
    property var _phoneSaveCb: null
    property bool _phoneSaveActive: false

    function loadHomeMedia(cb): void {
        if (cb)
            root._homeMediaCbs.push(cb);
        if (root._homeMediaActive || homeMediaProc.running)
            return;
        root._homeMediaActive = true;
        homeMediaProc.command = ["python3", root.homeMediaScriptPath];
        homeMediaProc.running = true;
    }

    function mountPhoneSftp(deviceId: string, cb): void {
        if (root._sftpMountActive || sftpMountProc.running)
            return;
        root._sftpMountActive = true;
        root._sftpMountCb = cb || null;
        sftpMountProc.command = ["python3", root.homeMediaScriptPath, "--action", "mount-sftp", "--device-id", String(deviceId ?? "")];
        sftpMountProc.running = true;
    }
    function loadPhoneOnly(cb): void {
        if (root._phoneOnlyActive || phoneOnlyProc.running)
            return;
        root._phoneOnlyActive = true;
        root._phoneOnlyCb = cb || null;
        phoneOnlyProc.command = ["python3", root.homeMediaScriptPath, "--action", "phone-only"];
        phoneOnlyProc.running = true;
    }

    function mountIiLinkFiles(cb): void {
        if (root._sftpMountActive || sftpMountProc.running)
            return;
        root._sftpMountActive = true;
        root._sftpMountCb = cb || null;
        sftpMountProc.command = ["python3", root.homeMediaScriptPath, "--action", "mount-iilink"];
        sftpMountProc.running = true;
    }

    function savePhoneMedia(itemId: string, cb): void {
        if (root._phoneSaveActive || phoneSaveProc.running)
            return;
        root._phoneSaveActive = true;
        root._phoneSaveCb = cb || null;
        phoneSaveProc.command = ["python3", root.homeMediaScriptPath, "--action", "save-phone-item", "--item-id", String(itemId ?? "")];
        phoneSaveProc.running = true;
    }

    function releasePhoneGallery(): void {
        Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "phoneGallery", "watchRecents", "false"]);
    }
    function thumbFor(path: string): string {
        return String(root.thumbMap[String(path ?? "")] ?? "");
    }

    function requestThumbs(items): void {
        if (!Array.isArray(items) || items.length === 0)
            return;
        const batch = [];
        for (let i = 0; i < items.length; i++) {
            const it = items[i];
            if (!it || !it.path)
                continue;
            const k = String(it.kind ?? "");
            if (k !== "image" && k !== "video")
                continue;
            if (root.thumbMap[it.path] || root._thumbInFlight[it.path])
                continue;
            root._thumbInFlight[it.path] = true;
            batch.push({ path: String(it.path), kind: k });
        }
        if (batch.length === 0)
            return;
        // Chunk in groups of 32 so first screen appears almost immediately.
        for (let i = 0; i < batch.length; i += 32)
            root._thumbPending.push(batch.slice(i, i + 32));
        root._pumpThumbs();
    }

    function cancelPendingThumbs(): void {
        root._thumbPending = [];
        root._thumbInFlight = ({});
    }

    function _pumpThumbs(): void {
        if (root._thumbActive || thumbProc.running || root._thumbPending.length === 0)
            return;
        root._thumbActive = true;
        const chunk = root._thumbPending.shift();
        thumbProc.command = ["python3", root.thumbScriptPath, "--items-json", JSON.stringify(chunk), "--size", "320"];
        thumbProc.running = true;
    }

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
    signal directoryMutated(string dirPath)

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
            usedCpp: false,
            allowFallback: allowFallback !== false
        });
        root._pumpQueue();
    }

    function _pumpQueue(): void {
        if (root._activeJob !== null || workerProc.running || root._queue.length === 0)
            return;
        const job = root._queue.shift();
        job.usedCpp = job.allowFallback && root.helperReady;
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

    function moveItems(paths, destDir: string, cb): void {
        const list = Array.isArray(paths) ? paths.slice() : [];
        const dest = String(destDir ?? "");
        root._enqueue(["move", "--paths-json", JSON.stringify(list), "--dest", dest], res => {
            if (res && res.ok) {
                root.directoryMutated(dest);
                const parents = {};
                for (let i = 0; i < list.length; i++) {
                    const p = String(list[i] ?? "");
                    const slash = p.lastIndexOf("/");
                    const par = slash <= 0 ? "/" : p.slice(0, slash);
                    if (!parents[par]) {
                        parents[par] = true;
                        root.directoryMutated(par);
                    }
                }
            }
            if (cb)
                cb(res);
        }, true);
    }

    function copyItems(paths, destDir: string, cb): void {
        const list = Array.isArray(paths) ? paths.slice() : [];
        const dest = String(destDir ?? "");
        root._enqueue(["copy", "--paths-json", JSON.stringify(list), "--dest", dest], res => {
            if (res && res.ok)
                root.directoryMutated(dest);
            if (cb)
                cb(res);
        }, true);
    }

    function rootMountOf(path: string): string {
        const p = String(path ?? "");
        const list = root.roots ?? [];
        let best = "/";
        for (let i = 0; i < list.length; i++) {
            const m = String(list[i]?.mount ?? "");
            if (!m)
                continue;
            if ((p === m || p.startsWith(m === "/" ? "/" : (m + "/"))) && m.length >= best.length)
                best = m;
        }
        return best;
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

    function openTerminalWithCommand(command: string): void {
        const term = String(Config.options?.apps?.terminal ?? "foot").trim() || "foot";
        Quickshell.execDetached(["sh", "-c", 'exec "$1" sh -c "$2"', "sh", term, String(command ?? "")]);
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

    Process {
        id: thumbProc
        property string _buf: ""
        stdout: StdioCollector {
            onStreamFinished: thumbProc._buf = text
        }
        onExited: (exitCode, exitStatus) => {
            root._thumbActive = false;
            const raw = thumbProc._buf.trim();
            thumbProc._buf = "";
            if (exitCode === 0 && raw.length > 0) {
                try {
                    const parsed = JSON.parse(raw);
                    if (parsed && parsed.ok && parsed.thumbs) {
                        const next = Object.assign({}, root.thumbMap, parsed.thumbs);
                        root.thumbMap = next;
                        root.thumbRev += 1;
                    }
                } catch (e) {}
            }
            root._pumpThumbs();
        }
    }

    Process {
        id: homeMediaProc
        property string _buf: ""
        stdout: StdioCollector {
            onStreamFinished: homeMediaProc._buf = text
        }
        onExited: (exitCode, exitStatus) => {
            root._homeMediaActive = false;
            const raw = homeMediaProc._buf.trim();
            homeMediaProc._buf = "";
            let parsed = null;
            if (exitCode === 0 && raw.length > 0) {
                try {
                    parsed = JSON.parse(raw);
                } catch (e) {
                    parsed = null;
                }
            }
            if (!parsed)
                parsed = { ok: false, error: "Home media helper failed" };
            const cbs = root._homeMediaCbs.slice();
            root._homeMediaCbs = [];
            for (let i = 0; i < cbs.length; i++) {
                try {
                    cbs[i](parsed);
                } catch (e) {
                    console.warn("[FileManagerService] homeMedia callback error:", e);
                }
            }
        }
    }

    Process {
        id: insightsProc
        property string _buf: ""
        stdout: StdioCollector {
            onStreamFinished: insightsProc._buf = text
        }
        onExited: (exitCode, exitStatus) => {
            root._homeInsightsActive = false;
            root.homeInsightsLoading = false;
            const raw = insightsProc._buf.trim();
            insightsProc._buf = "";
            let parsed = null;
            if (exitCode === 0 && raw.length > 0) {
                try {
                    parsed = JSON.parse(raw);
                } catch (e) {
                    parsed = null;
                }
            }
            if (parsed && parsed.ok)
                root.homeInsights = parsed;
            const cbs = root._homeInsightsCbs.slice();
            root._homeInsightsCbs = [];
            for (let i = 0; i < cbs.length; i++) {
                try {
                    cbs[i](parsed || { ok: false, error: "Home insights helper failed" });
                } catch (e) {
                    console.warn("[FileManagerService] homeInsights callback error:", e);
                }
            }
        }
    }

    Process {
        id: insightsCleanProc
        property string _buf: ""
        stdout: StdioCollector {
            onStreamFinished: insightsCleanProc._buf = text
        }
        onExited: (exitCode, exitStatus) => {
            root._insightsCleanActive = false;
            const raw = insightsCleanProc._buf.trim();
            insightsCleanProc._buf = "";
            let parsed = null;
            if (raw.length > 0) {
                try {
                    parsed = JSON.parse(raw);
                } catch (e) {
                    parsed = null;
                }
            }
            if (!parsed)
                parsed = { ok: false, error: `Cleanup exited with code ${exitCode}` };
            const cb = root._insightsCleanCb;
            root._insightsCleanCb = null;
            if (cb) {
                try {
                    cb(parsed);
                } catch (e) {
                    console.warn("[FileManagerService] cleanHomeInsights callback error:", e);
                }
            }
        }
    }

    Process {
        id: contribProc
        property string _buf: ""
        stdout: StdioCollector {
            onStreamFinished: contribProc._buf = text
        }
        onExited: (exitCode, exitStatus) => {
            root._contribActive = false;
            const raw = contribProc._buf.trim();
            contribProc._buf = "";
            let parsed = null;
            if (raw.length > 0) {
                try {
                    parsed = JSON.parse(raw);
                } catch (e) {
                    parsed = null;
                }
            }
            if (parsed && parsed.ok)
                root.contributions = parsed;
            const cbs = root._contribCbs.slice();
            root._contribCbs = [];
            for (let i = 0; i < cbs.length; i++) {
                try {
                    cbs[i](parsed);
                } catch (e) {}
            }
        }
    }

    Process {
        id: driveStatusProc
        property string _buf: ""
        stdout: StdioCollector {
            onStreamFinished: driveStatusProc._buf = text
        }
        onExited: (exitCode, exitStatus) => {
            root._driveStatusActive = false;
            const raw = driveStatusProc._buf.trim();
            driveStatusProc._buf = "";
            let parsed = null;
            if (raw.length > 0) {
                try {
                    parsed = JSON.parse(raw);
                } catch (e) {
                    parsed = null;
                }
            }
            if (parsed && typeof parsed === "object")
                root.googleDriveStatus = parsed;
            const cbs = root._driveStatusCbs.slice();
            root._driveStatusCbs = [];
            for (let i = 0; i < cbs.length; i++) {
                try {
                    cbs[i](parsed);
                } catch (e) {}
            }
        }
    }

    Process {
        id: utilityProc
        property string _buf: ""
        stdout: StdioCollector {
            onStreamFinished: utilityProc._buf = text
        }
        onExited: (exitCode, exitStatus) => {
            root._utilityActive = false;
            const raw = utilityProc._buf.trim();
            utilityProc._buf = "";
            let parsed = null;
            if (raw.length > 0) {
                try {
                    parsed = JSON.parse(raw);
                } catch (e) {
                    parsed = null;
                }
            }
            if (parsed && parsed.ok)
                root.utilityInfo = parsed;
            const cbs = root._utilityCbs.slice();
            root._utilityCbs = [];
            for (let i = 0; i < cbs.length; i++) {
                try {
                    cbs[i](parsed || { ok: false });
                } catch (e) {}
            }
        }
    }

    Process {
        id: cloudToggleProc
        property string _buf: ""
        stdout: StdioCollector {
            onStreamFinished: cloudToggleProc._buf = text
        }
        onExited: (exitCode, exitStatus) => {
            root._cloudToggleActive = false;
            const raw = cloudToggleProc._buf.trim();
            cloudToggleProc._buf = "";
            let parsed = null;
            if (raw.length > 0) {
                try {
                    parsed = JSON.parse(raw);
                } catch (e) {
                    parsed = null;
                }
            }
            const cb = root._cloudToggleCb;
            root._cloudToggleCb = null;
            if (cb)
                cb(parsed || { ok: false, error: `Cloud toggle exited with code ${exitCode}` });
        }
    }

    Process {
        id: scannerProc
        onExited: (exitCode, exitStatus) => {
            root._scannerActive = false;
            const cb = root._scannerCb;
            root._scannerCb = null;
            if (cb)
                cb({ ok: exitCode === 0, error: exitCode === 0 ? "" : `Scanner exited with code ${exitCode}` });
        }
    }

    Process {
        id: serverProc
        onExited: (exitCode, exitStatus) => {
            root._serverActive = false;
            const cb = root._serverCb;
            root._serverCb = null;
            if (cb)
                cb({ ok: exitCode === 0, error: exitCode === 0 ? "" : `Server dialog exited with code ${exitCode}` });
        }
    }

    Process {
        id: sftpMountProc
        property string _buf: ""
        stdout: StdioCollector {
            onStreamFinished: sftpMountProc._buf = text
        }
        onExited: (exitCode, exitStatus) => {
            root._sftpMountActive = false;
            const raw = sftpMountProc._buf.trim();
            sftpMountProc._buf = "";
            let parsed = null;
            if (raw.length > 0) {
                try {
                    parsed = JSON.parse(raw);
                } catch (e) {
                    parsed = null;
                }
            }
            if (!parsed)
                parsed = { ok: false, error: `SFTP mount exited with code ${exitCode}` };
            const cb = root._sftpMountCb;
            root._sftpMountCb = null;
            if (cb) {
                try {
                    cb(parsed);
                } catch (e) {
                    console.warn("[FileManagerService] sftpMount callback error:", e);
                }
            }
        }
    }

    Process {
        id: phoneOnlyProc
        property string _buf: ""
        stdout: StdioCollector {
            onStreamFinished: phoneOnlyProc._buf = text
        }
        onExited: (exitCode, exitStatus) => {
            root._phoneOnlyActive = false;
            const raw = phoneOnlyProc._buf.trim();
            phoneOnlyProc._buf = "";
            let parsed = null;
            if (exitCode === 0 && raw.length > 0) {
                try {
                    parsed = JSON.parse(raw);
                } catch (e) {
                    parsed = null;
                }
            }
            const cb = root._phoneOnlyCb;
            root._phoneOnlyCb = null;
            if (cb) {
                try {
                    cb(parsed || { ok: false });
                } catch (e) {}
            }
        }
    }

    Process {
        id: phoneSaveProc
        property string _buf: ""
        stdout: StdioCollector {
            onStreamFinished: phoneSaveProc._buf = text
        }
        onExited: (exitCode, exitStatus) => {
            root._phoneSaveActive = false;
            const raw = phoneSaveProc._buf.trim();
            phoneSaveProc._buf = "";
            let parsed = null;
            if (raw.length > 0) {
                try {
                    parsed = JSON.parse(raw);
                } catch (e) {
                    parsed = null;
                }
            }
            const cb = root._phoneSaveCb;
            root._phoneSaveCb = null;
            if (cb) {
                try {
                    cb(parsed || { ok: false, error: `Save exited with code ${exitCode}` });
                } catch (e) {}
            }
        }
    }

    Component.onCompleted: root.checkHelper()
}
