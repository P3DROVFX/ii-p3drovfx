pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions
import qs.services

/**
 * Slim filesystem backend service for the standalone File Manager app.
 *
 * Prefers the native C++17 binary (`scripts/filemanager/fs_helper`) for <2ms
 * latency and minimal RAM, and transparently falls back to `fs_helper.py`
 * whenever the C++ binary is missing, ABI-incompatible, or fails.
 * Downloads the CI's build of a missing C++ binary once per launch, and exposes
 * `getHelper()` so in-app UI buttons can download it again or compile it here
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
    readonly property string netMountScriptPath: `${Directories.scriptPath}/filemanager/net_mount_helper.py`
    readonly property string smartScriptPath: `${Directories.scriptPath}/filemanager/smart_helper.py`
    readonly property string spaceLensScriptPath: `${Directories.scriptPath}/filemanager/spacelens_helper.py`
    readonly property string sysIntegrationScriptPath: `${Directories.scriptPath}/filemanager/install_system_integration.sh`
    readonly property string openWithScriptPath: `${Directories.scriptPath}/filemanager/open_with_helper.py`

    property bool iiShellRunning: true
    property var systemIntegrationStatus: null
    property bool _sysIntActive: false
    property var _sysIntCbs: []

    function callShellIpc(args): void {
        if (!Array.isArray(args) || args.length === 0)
            return;
        Quickshell.execDetached(["bash", "-c", "qs -c ii ipc call \"$@\" >/dev/null 2>&1 || true", "--"].concat(args));
    }

    // ── Send to phone ───────────────────────────────────────────────────
    // The shell picks the route (ii tools → KDE Connect → LocalSend); the context
    // menu is built synchronously, so it reads the last answer kept here.
    /// { method: "iiTools"|"kdeconnect"|"localsend"|"", device: string }
    property var phoneShare: ({ method: "", device: "" })
    /// Set by the file manager window while it has focus; the picker never polls.
    property bool phoneShareWatch: false

    function refreshPhoneShare(): void {
        if (phoneShareProc.running)
            return;
        phoneShareProc.running = true;
    }

    function sendToPhone(paths, cb): void {
        const list = (Array.isArray(paths) ? paths : [paths]).map(p => String(p ?? "")).filter(p => p.length > 0);
        if (list.length === 0 || phoneSendProc.running) {
            if (cb) cb({ ok: false });
            return;
        }
        phoneSendProc._cb = cb || null;
        phoneSendProc.command = ["qs", "-c", "ii", "ipc", "call", "phoneShare", "send", list.join("\n")];
        phoneSendProc.running = true;
    }

    Process {
        id: phoneShareProc
        command: ["qs", "-c", "ii", "ipc", "call", "phoneShare", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(text.trim());
                    root.phoneShare = { method: String(parsed.method ?? ""), device: String(parsed.device ?? "") };
                } catch (e) {
                    root.phoneShare = { method: "", device: "" };
                }
            }
        }
    }

    Process {
        id: phoneSendProc
        property var _cb: null
        stdout: StdioCollector {
            onStreamFinished: {
                const out = text.trim();
                const cb = phoneSendProc._cb;
                phoneSendProc._cb = null;
                root.refreshPhoneShare();
                if (cb) cb({ ok: out.length > 0 && out !== "unavailable" && out !== "no_files", method: out.split(" ")[0] });
            }
        }
    }

    Timer {
        // Cheap enough (one short qs client) and keeps the menu honest as phones come and go.
        interval: 15000
        running: root.phoneShareWatch
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refreshPhoneShare()
    }

    function loadSystemIntegrationStatus(cb): void {
        if (cb)
            root._sysIntCbs.push(cb);
        if (root._sysIntActive || sysIntProc.running)
            return;
        root._sysIntActive = true;
        sysIntProc._buf = "";
        sysIntProc.command = [root.sysIntegrationScriptPath, "status"];
        sysIntProc.running = true;
    }

    function runSystemIntegration(action: string, arg: string, cb): void {
        if (cb)
            root._sysIntCbs.push(cb);
        if (root._sysIntActive || sysIntProc.running)
            return;
        root._sysIntActive = true;
        sysIntProc._buf = "";
        const cmd = [root.sysIntegrationScriptPath, String(action || "status")];
        if (arg && String(arg).length > 0)
            cmd.push(String(arg));
        sysIntProc.command = cmd;
        sysIntProc.running = true;
    }
    property var _smartCb: null
    property int _smartSeq: 0
    property var _pendingSmart: null
    property var _spaceLensCb: null
    property int _spaceLensSeq: 0
    property var _pendingSpaceLens: null
    property var _searchCb: null
    property int _searchSeq: 0
    property var _pendingSearch: null
    property var iiLinkPhones: []
    property bool _iiLinkPhonesActive: false
    property var _iiLinkMountCb: null
    property string _iiLinkMountDev: ""
    property int _iiLinkMountTries: 0
    property var _storageProbeRetries: ({})
    property var _duCache: ({})
    property var _duCb: null
    property int _duSeq: 0
    property var _pendingDu: null
    property var _mountCb: null
    property bool _mountActive: false
    property var _netMountCb: null
    property bool _netMountActive: false
    property var _openWithListCb: null
    property int _openWithListSeq: 0
    property var _openWithLaunchCb: null
    property int _openWithLaunchSeq: 0
    property bool rcloneInstalled: false
    property string rcloneVersion: ""
    property var rcloneRemotes: []
    property bool _rcloneListActive: false
    property var _rcloneListCbs: []
    property bool _extraOpActive: false
    property var _extraOpCb: null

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

    function openGoogleDriveSettings(): bool {
        if (!root.iiShellRunning)
            return false;
        root.callShellIpc([
            "settings", "openSubPage",
            "tasksAccounts", "widgets/GoogleDriveBackupConfig.qml"
        ]);
        return true;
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
    property var _thumbChunk: []
    property var _thumbVisible: []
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
        if (root.iiShellRunning)
            root.callShellIpc(["phoneGallery", "watchRecents", "false"]);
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
            const p = String(it.path);
            // Never bulk-download full photos/videos over single-threaded USB MTP/PTP/AFC links;
            // it stalls gvfsd-mtp and makes subsequent folder opens hang.
            if (p.indexOf("/gvfs/mtp:") >= 0 || p.indexOf("/gvfs/gphoto2:") >= 0 || p.indexOf("/gvfs/afc:") >= 0)
                continue;
            const k = String(it.kind ?? "");
            if (k !== "image" && k !== "video" && k !== "audio")
                continue;
            // A thumbnail there means downloading the file: only for tiles on screen.
            if (root.isNetworkPath(p))
                continue;
            if (root.thumbMap[p] || root._thumbInFlight[p])
                continue;
            root._thumbInFlight[p] = true;
            batch.push({ path: p, kind: k });
        }
        if (batch.length === 0)
            return;
        // Chunk in groups of 32 so first screen appears almost immediately.
        for (let i = 0; i < batch.length; i += 32)
            root._thumbPending.push(batch.slice(i, i + 32));
        root._pumpThumbs();
    }

    // A tile on screen showing a file behind a network, which has no thumbnail yet.
    readonly property real networkThumbMaxBytes: 24 * 1024 * 1024
    function requestVisibleThumb(item): void {
        const p = String(item?.path ?? "");
        const k = String(item?.kind ?? "");
        if (p.length === 0 || (k !== "image" && k !== "video" && k !== "audio") || root.thumbMap[p] || root._thumbInFlight[p])
            return;
        if (k === "image" && Number(item.size ?? 0) > root.networkThumbMaxBytes)
            return;
        root._thumbInFlight[p] = true;
        const req = { path: p, kind: k };
        if (!item.isSymlink && Number(item.mtime ?? 0) > 0)
            req.mtime = Math.floor(Number(item.mtime) / 1000);
        root._thumbVisible.push(req);
        thumbVisibleTimer.restart();
    }

    Timer {
        id: thumbVisibleTimer
        interval: 120
        onTriggered: {
            // Small batches, the newest tiles first: a scroll leaves the older ones behind.
            const list = root._thumbVisible;
            root._thumbVisible = [];
            const chunks = [];
            for (let i = 0; i < list.length; i += 8)
                chunks.push(list.slice(i, i + 8));
            root._thumbPending = chunks.concat(root._thumbPending);
            root._pumpThumbs();
        }
    }

    function cancelPendingThumbs(): void {
        root._thumbPending = [];
        root._thumbVisible = [];
        root._thumbInFlight = ({});
        thumbVisibleTimer.stop();
        // Downloads for a folder no longer shown would hold up the next one's listing.
        if (thumbProc.running && root._thumbChunk.some(it => root.isNetworkPath(it.path)))
            thumbProc.running = false;
    }

    function _pumpThumbs(): void {
        if (root._thumbActive || thumbProc.running || root._thumbPending.length === 0)
            return;
        root._thumbActive = true;
        const chunk = root._thumbPending.shift();
        root._thumbChunk = chunk;
        thumbProc.command = ["python3", root.thumbScriptPath, "--items-json", JSON.stringify(chunk), "--size", "320"];
        thumbProc.running = true;
    }

    // ── Native C++ accelerator state (UI download/build buttons hook into these) ─
    // Optimistically prefer the native C++ binary on startup (<5ms vs ~150ms Python);
    // every C++ invocation transparently falls back to fs_helper.py if exec fails.
    property bool helperReady: true
    property bool helperChecked: false
    property bool helperCanBuild: false
    property bool helperCanDownload: false
    property bool helperBuilding: false
    property bool helperFetching: false
    property string helperError: ""
    property bool _helperAutoFetched: false
    property string helperCompiler: ""
    property string helperDistro: ""
    readonly property string activeBackend: helperReady ? "cpp" : "python"
    readonly property bool usingNativeHelper: helperReady

    // ── Cached live roots (shared by Sidebar, Home, Details) ────────────
    property var roots: []
    property var _rawRoots: []
    property bool loadingRoots: false

    // ── Internal FIFO queue (bounded: 1 active worker, 0 idle children) ─
    property var _queue: []
    property var _activeJob: null
    property var _helperCallback: null

    signal helperStatusChanged()
    signal rootsUpdated()
    signal directoryMutated(string dirPath)

    function checkHelper(): void {
        if (checkProc.running)
            return;
        checkProc.command = ["bash", root.buildScriptPath, "check"];
        checkProc.running = true;
    }

    // verb: "fetch" downloads the CI's build, "rebuild" compiles it here.
    function getHelper(verb, callback): void {
        if (buildProc.running)
            return;
        root.helperFetching = verb === "fetch";
        root.helperBuilding = verb === "rebuild";
        root.helperError = "";
        root._helperCallback = callback || null;
        buildProc.command = ["bash", root.buildScriptPath, verb];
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
        workerProc._buf = "";
        workerProc._awaitingExit = true;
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
    // Folder listings: one process per folder being read, shared by whoever asks for it,
    // and never the shared queue. The last listing of each folder is kept, so entering it
    // again shows it at once while the disk or the server is asked for what changed.
    property var _listJobs: []
    property var _dirCache: ({})        // "<hidden>|<path>" -> { dir, items, rev, tick }
    property int _dirCacheTick: 0
    readonly property int dirCacheMaxDirs: 64
    readonly property int dirCacheMaxItems: 10000
    // Folders known to be behind a network (nothing below them is added again).
    property var _networkDirs: ({})

    function isNetworkPath(path: string): bool {
        if (path.indexOf("/gvfs/") >= 0 || path.indexOf("/ii-tools/") >= 0 || path.indexOf("/ii-rclone/") >= 0)
            return true;
        const dirs = root._networkDirs;
        for (const d in dirs) {
            if (path === d || path.startsWith(d + "/"))
                return true;
        }
        return false;
    }

    function _noteNetwork(dir): void {
        const p = String(dir?.path ?? "");
        if (p.length === 0 || dir.network === undefined || dir.network === root.isNetworkPath(p))
            return;
        const next = Object.assign({}, root._networkDirs);
        if (dir.network) {
            next[p] = true;
        } else {
            for (const d in next) {     // unmounted since
                if (p === d || p.startsWith(d + "/"))
                    delete next[d];
            }
        }
        root._networkDirs = next;
    }

    // opts:
    //   owner    a caller has one listing at a time: asking again drops its previous one,
    //            whose callback is then never called
    //   partial  called with what is known before the answer: the kept listing (at once,
    //            inside this call) or, from a slow folder, what has arrived so far
    //   fresh    the folder just changed: do not join a listing already under way
    // Results carry `rev`: two listings with the same one have the same items.
    function listDir(path: string, showHidden: bool, cb, opts): void {
        const p = String(path ?? "");
        const key = `${showHidden ? 1 : 0}|${p}`;
        const sub = { owner: opts?.owner ?? "", cb: cb || null, partial: opts?.partial || null };
        root.cancelList(sub.owner);

        const kept = root._dirCache[key] ?? null;
        let job = opts?.fresh ? null : root._listJobs.find(j => j.key === key);
        if (job)
            job.subs.push(sub);
        else
            job = root._startListJob(key, p, showHidden, [sub], kept, root.helperReady);
        if (!sub.partial)
            return;
        if (kept) {
            kept.tick = ++root._dirCacheTick;
            sub.partial({ ok: true, dir: kept.dir, items: kept.items, rev: kept.rev });
        } else if (job.lastPartial) {
            sub.partial(job.lastPartial);
        }
    }

    function cancelList(owner): void {
        for (const job of root._listJobs.slice()) {
            job.subs = job.subs.filter(x => x.owner !== owner);
            if (job.subs.length === 0) {
                root._listJobs = root._listJobs.filter(j => j !== job);
                job.running = false;
            }
        }
    }

    function _startListJob(key: string, path: string, showHidden: bool, subs, kept, useCpp: bool): var {
        const args = ["list", "--path", path, "--hidden", showHidden ? "1" : "0"];
        const streams = subs.some(x => x.partial);
        if (kept?.rev)
            args.push("--rev", kept.rev);
        if (streams)
            args.push("--stream", "1", "--snapshot", kept ? "0" : "1");
        const job = listJobComponent.createObject(root, {
            key: key, path: path, showHidden: showHidden, usedCpp: useCpp,
            command: (useCpp ? [root.helperBinPath] : ["python3", root.helperPyPath]).concat(args)
        });
        // Not through createObject(), which would turn them into copies (QVariant lists,
        // no longer arrays).
        job.subs = subs;
        job.kept = kept;
        root._listJobs = root._listJobs.concat([job]);
        root._yieldDirSize();
        job.running = true;
        return job;
    }

    function _onListLine(job, line: string): void {
        if (job.subs.length === 0 || job.settled || line.length === 0)
            return;
        let res = null;
        try { res = JSON.parse(line); } catch (e) { return; }
        if (!res)
            return;
        if (!res.partial) {
            root._settleList(job, res);
            return;
        }
        // What came with the snapshot (or is kept) is more than a part of the same folder.
        if (job.kept || (job.lastPartial?.snapshot && !res.snapshot))
            return;
        root._noteNetwork(res.dir);
        job.lastPartial = res;
        for (const sub of job.subs.slice()) {
            if (sub.partial) {
                try { sub.partial(res); } catch (e) { console.warn("[FileManagerService] list callback error:", e); }
            }
        }
    }

    function _settleList(job, res): void {
        job.settled = true;
        root._listJobs = root._listJobs.filter(j => j !== job);
        if (res.unchanged && job.kept)
            res.items = job.kept.items;
        if (res.ok && Array.isArray(res.items)) {
            root._noteNetwork(res.dir);
            root._keepListing(job.key, res);
        } else {
            delete root._dirCache[job.key];
        }
        for (const sub of job.subs) {
            if (sub.cb) {
                try { sub.cb(res); } catch (e) { console.warn("[FileManagerService] list callback error:", e); }
            }
        }
    }

    function _keepListing(key: string, res): void {
        const cache = root._dirCache;
        cache[key] = { dir: res.dir || null, items: res.items, rev: String(res.rev ?? ""), tick: ++root._dirCacheTick };
        const keys = Object.keys(cache).sort((a, b) => cache[b].tick - cache[a].tick);
        let total = 0;
        for (let i = 0; i < keys.length; i++) {
            total += cache[keys[i]].items.length;
            if (i > 0 && (i >= root.dirCacheMaxDirs || total > root.dirCacheMaxItems))
                delete cache[keys[i]];
        }
    }

    // The process ended. Without an answer, the native helper is not usable here.
    function _onListEnded(job): void {
        if (!job.settled && job.subs.length > 0) {
            root._listJobs = root._listJobs.filter(j => j !== job);
            if (job.usedCpp) {
                root.helperReady = false;
                root.helperStatusChanged();
                root._startListJob(job.key, job.path, job.showHidden, job.subs, job.kept, false);
            } else {
                root._settleList(job, { ok: false, error: "The folder could not be listed" });
            }
        }
        job.destroy();
    }

    Component {
        id: listJobComponent
        Process {
            id: listJob
            property string key: ""
            property string path: ""
            property bool showHidden: false
            property var subs: []
            property var kept: null
            property var lastPartial: null
            property bool usedCpp: false
            property bool settled: false
            property bool _ended: false
            stdout: SplitParser {
                onRead: line => root._onListLine(listJob, line)
            }
            // After the event that ended it, so the last lines are read first.
            function end(): void {
                if (listJob._ended)
                    return;
                listJob._ended = true;
                root._onListEnded(listJob);
            }
            onRunningChanged: {
                if (!running)
                    Qt.callLater(listJob.end);
            }
        }
    }

    // Git state of the entries of a folder: { gitDir, states: { path: state } }, both empty
    // outside a repository. Not in the shared queue, where a slow repository would hold up a rename.
    function gitStatus(path: string, cb): void {
        root._startGitStatus(path, cb, root.helperReady);
    }

    function _startGitStatus(path: string, cb, useCpp: bool): void {
        const job = gitStatusComponent.createObject(root, {
            path: path, cb: cb, usedCpp: useCpp,
            command: (useCpp ? [root.helperBinPath] : ["python3", root.helperPyPath]).concat(["git-status", "--path", path])
        });
        job.running = true;
    }

    Component {
        id: gitStatusComponent
        Process {
            id: gitJob
            property string path: ""
            property var cb: null
            property bool usedCpp: false
            stdout: StdioCollector { id: gitOut }
            function end(): void {
                let res = null;
                try { res = JSON.parse(gitOut.text); } catch (e) {}
                // No native helper, or one older than `git-status`: use Python.
                if (gitJob.usedCpp && !res?.ok)
                    root._startGitStatus(gitJob.path, gitJob.cb, false);
                else
                    gitJob.cb(res ?? {});
                gitJob.destroy();
            }
            // After the event that ended it, so its output is read first.
            onRunningChanged: {
                if (!running)
                    Qt.callLater(gitJob.end);
            }
        }
    }

    // A secondary reader (the Details panel): it joins the folder's listing when there is one.
    function peekDir(path: string, showHidden: bool, cb): void {
        root.listDir(path, showHidden, cb, { owner: "peek" });
    }

    function cancelSearch(): void {
        ++root._searchSeq;
        root._pendingSearch = null;
        root._searchCb = null;
        if (searchProc.running)
            searchProc.running = false;
    }

    function searchDir(rootPath: string, query: string, showHidden: bool, limit: int, cb): void {
        const lim = limit > 0 ? limit : 200;
        const seq = ++root._searchSeq;
        const req = {
            seq: seq,
            cb: cb || null,
            args: [
                "search",
                "--root", String(rootPath ?? ""),
                "--query", String(query ?? ""),
                "--hidden", showHidden ? "1" : "0",
                "--limit", String(lim)
            ]
        };
        if (searchProc.running) {
            root._pendingSearch = req;
            searchProc.running = false;
            return;
        }
        root._startSearch(req);
    }

    function _startSearch(req): void {
        root._pendingSearch = null;
        root._searchCb = req.cb;
        searchProc._seq = req.seq;
        searchProc._req = req;
        searchProc._buf = "";
        searchProc._awaitingExit = true;
        const useCpp = (req.allowFallback !== false) && root.helperReady;
        searchProc._usedCpp = useCpp;
        searchProc.command = useCpp
            ? [root.helperBinPath].concat(req.args)
            : ["python3", root.helperPyPath].concat(req.args);
        searchProc.running = true;
    }

    function _formatMakerModel(maker, model, fallbackName): string {
        const mk = String(maker ?? "").trim();
        const md = String(model ?? "").trim();
        if (mk.length > 0 && md.length > 0) {
            const mkCap = mk.charAt(0).toUpperCase() + mk.slice(1);
            if (md.toLowerCase().startsWith(mk.toLowerCase()))
                return md;
            return `${mkCap} ${md}`;
        }
        return md || String(fallbackName ?? "");
    }

    function _formatPhoneLink(net, addr): string {
        const parts = ["ii-tools"];
        const netType = String(net?.type ?? "").toLowerCase();
        if (netType === "wifi")
            parts.push("Wi-Fi");
        else if (netType === "cellular" || netType === "mobile")
            parts.push("Mobile");
        else if (netType.length > 0 && netType !== "none")
            parts.push(netType);
        const ip = String(addr ?? "").trim();
        if (ip.length > 0)
            parts.push(ip);
        return parts.join(" · ");
    }

    function _mergeRoots(): void {
        const raw = Array.isArray(root._rawRoots) ? root._rawRoots : [];
        const phones = Array.isArray(root.iiLinkPhones) ? root.iiLinkPhones : [];
        const matchedPhones = {};
        const out = [];

        for (let i = 0; i < raw.length; i++) {
            const r = raw[i];
            if (!r)
                continue;
            let merged = r;
            if (r.type === "phone" || r.fs === "SFTP" || r.fs === "fuse.sshfs" || String(r.id ?? "").indexOf("/ii-tools/") >= 0) {
                for (let j = 0; j < phones.length; j++) {
                    const p = phones[j];
                    if (!p || !p.dev)
                        continue;
                    const mBase = String(p.mountPath ?? "");
                    const mOpen = String(p.openPath ?? "");
                    const rId = String(r.id ?? "");
                    const rMnt = String(r.mount ?? "");
                    const hit = (mBase.length > 0 && (rId === mBase || rMnt === mOpen || rMnt.startsWith(mBase + "/")))
                        || (String(r.label ?? "").toLowerCase() === String(p.name ?? "").toLowerCase() && rId.indexOf("/ii-tools/") >= 0);
                    if (hit) {
                        matchedPhones[p.dev] = true;
                        const stTotal = Number(p.storage?.total ?? 0);
                        const stFree = Number(p.storage?.free ?? 0);
                        const total = stTotal > 0 ? stTotal : Number(r.total ?? 0);
                        const free = stTotal > 0 ? stFree : Number(r.free ?? 0);
                        const used = total > 0 ? Math.max(0, total - free) : 0;
                        merged = Object.assign({}, r, {
                            type: "phone",
                            icon: "smartphone",
                            fs: "SFTP",
                            label: String(p.name || r.label || p.dev),
                            model: root._formatMakerModel(p.maker, p.model, p.name || r.label),
                            android: String(p.android ?? ""),
                            iiLinkDev: String(p.dev),
                            mountBase: mBase || rId,
                            mount: mOpen || rMnt,
                            mounted: true,
                            mounting: false,
                            removable: true,
                            ejectable: true,
                            total: total,
                            used: used,
                            free: free,
                            battery: (p.battery && p.battery.level !== undefined && p.battery.level !== null) ? Number(p.battery.level) : -1,
                            charging: Boolean(p.battery?.charging),
                            batteryTemp: (p.battery && p.battery.temp !== undefined && p.battery.temp !== null) ? Number(p.battery.temp) : null,
                            link: root._formatPhoneLink(p.net, p.addr),
                            shellStorage: p.shellStorage ?? null
                        });
                        break;
                    }
                }
            }
            out.push(merged);
        }

        for (let j = 0; j < phones.length; j++) {
            const p = phones[j];
            if (!p || !p.dev || matchedPhones[p.dev])
                continue;
            if (!p.canFiles && !p.mounted)
                continue;
            const stTotal = Number(p.storage?.total ?? 0);
            const stFree = Number(p.storage?.free ?? 0);
            const used = stTotal > 0 ? Math.max(0, stTotal - stFree) : 0;
            const mBase = String(p.mountPath ?? "");
            const mOpen = String(p.openPath ?? "");
            out.push({
                id: "iilink:" + String(p.dev),
                type: "phone",
                label: String(p.name || p.dev),
                model: root._formatMakerModel(p.maker, p.model, p.name),
                android: String(p.android ?? ""),
                device: "ii-tools",
                icon: "smartphone",
                total: stTotal,
                used: used,
                free: stFree,
                fs: "SFTP",
                mount: p.mounted ? (mOpen || mBase) : "",
                mountBase: mBase,
                uri: "",
                mounted: Boolean(p.mounted && (mOpen.length > 0 || mBase.length > 0)),
                mounting: Boolean(p.mounting),
                removable: true,
                ejectable: Boolean(p.mounted),
                iiLinkDev: String(p.dev),
                battery: (p.battery && p.battery.level !== undefined && p.battery.level !== null) ? Number(p.battery.level) : -1,
                charging: Boolean(p.battery?.charging),
                batteryTemp: (p.battery && p.battery.temp !== undefined && p.battery.temp !== null) ? Number(p.battery.temp) : null,
                link: root._formatPhoneLink(p.net, p.addr),
                shellStorage: p.shellStorage ?? null
            });
        }

        root.roots = out;
        root.rootsUpdated();
    }

    function loadRoots(cb): void {
        root.loadingRoots = true;
        root._enqueue(["roots"], res => {
            root.loadingRoots = false;
            if (res && res.ok && Array.isArray(res.roots)) {
                root._rawRoots = res.roots;
                root._mergeRoots();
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

    function _startDu(req): void {
        root._pendingDu = null;
        duProc._seq = req.seq;
        duProc._path = req.path;
        duProc._req = req;
        duProc._buf = "";
        duProc._awaitingExit = true;
        const args = ["du", "--path", req.path, "--limit", String(req.limit)];
        const useCpp = (req.allowFallback !== false) && root.helperReady;
        duProc._usedCpp = useCpp;
        duProc.command = useCpp
            ? [root.helperBinPath].concat(args)
            : ["python3", root.helperPyPath].concat(args);
        duProc.running = true;
    }

    // ── Recursive folder size (Details) ─────────────────────────────────
    // Own process, latest request wins: a big walk must never hold up listDir in the
    // shared queue. Breadth-first under an entry/time budget; `complete: false` means
    // only the shallow part of the tree was counted (the total is a lower bound).
    property var _dirSizeCache: ({})
    property var _pendingDirSize: null

    // A change inside a folder changes the size of it and of every folder above it.
    onDirectoryMutated: dirPath => {
        const p = String(dirPath ?? "");
        const keys = Object.keys(root._dirSizeCache).filter(k => p === k || p.startsWith(k.endsWith("/") ? k : k + "/"));
        if (keys.length === 0)
            return;
        const next = Object.assign({}, root._dirSizeCache);
        for (const k of keys)
            delete next[k];
        root._dirSizeCache = next;
    }

    function loadDirSize(path: string, cb, force): void {
        const key = String(path ?? "");
        if (key.length === 0) {
            if (cb) cb({ ok: false });
            return;
        }
        const hit = root._dirSizeCache[key];
        if (!force && hit && (Date.now() - hit.at) < 120000) {
            if (cb) cb(hit.res);
            return;
        }
        if (dirSizeProc.running && dirSizeProc._req && dirSizeProc._req.path === key && root._pendingDirSize === null) {
            dirSizeProc._req.cb = cb || null;   // same walk already under way: answer the newest caller
            return;
        }
        const req = { path: key, cb: cb || null, useCpp: root.helperReady };
        root._waitingDirSize = null;
        dirSizeDelay.stop();
        if (root._listJobs.length > 0 || root.isNetworkPath(key)) {
            if (dirSizeProc.running) {
                root._pendingDirSize = null;
                dirSizeProc._req = null;
                dirSizeProc.running = false;
            }
            root._waitDirSize(req);
            return;
        }
        root._runDirSize(req);
    }

    function _runDirSize(req): void {
        if (dirSizeProc.running) {
            root._pendingDirSize = req;
            dirSizeProc.running = false;
            return;
        }
        root._startDirSize(req);
    }

    // The walk shares the disk, or the one connection to a server, with the listing the
    // user is waiting for: it starts after it, and over a network only on a folder that
    // stays open or selected.
    property var _waitingDirSize: null

    function _waitDirSize(req): void {
        root._waitingDirSize = req;
        dirSizeDelay.interval = root.isNetworkPath(req.path) ? 900 : 60;
        dirSizeDelay.restart();
    }

    function _yieldDirSize(): void {
        const req = dirSizeProc._req;
        if (!dirSizeProc.running || !req || !root.isNetworkPath(req.path))
            return;
        dirSizeProc._req = null;
        dirSizeProc.running = false;
        if (root._pendingDirSize === null)
            root._waitDirSize(req);
    }

    Timer {
        id: dirSizeDelay
        onTriggered: {
            const req = root._waitingDirSize;
            if (!req)
                return;
            if (root._listJobs.length > 0) {
                root._waitDirSize(req);
                return;
            }
            root._waitingDirSize = null;
            root._runDirSize(req);
        }
    }

    function _startDirSize(req): void {
        root._pendingDirSize = null;
        dirSizeProc._req = req;
        const args = ["dirsize", "--path", req.path, "--budget", "250000", "--ms", "1500", "--limit", "16"];
        dirSizeProc.command = req.useCpp ? [root.helperBinPath].concat(args) : ["python3", root.helperPyPath].concat(args);
        dirSizeProc.running = true;
    }

    Process {
        id: dirSizeProc
        property var _req: null
        property string _buf: ""
        stdout: StdioCollector {
            onStreamFinished: dirSizeProc._buf = text
        }
        onExited: (exitCode, exitStatus) => {
            const req = dirSizeProc._req;
            const raw = dirSizeProc._buf.trim();
            dirSizeProc._buf = "";
            dirSizeProc._req = null;
            if (root._pendingDirSize !== null) {
                root._startDirSize(root._pendingDirSize);
                return;
            }
            if (!req)
                return;
            let res = null;
            try { res = JSON.parse(raw); } catch (e) { res = null; }
            // A downloaded helper older than `dirsize` answers "Unknown command": use Python.
            if (req.useCpp && !(res && res.ok && res.total !== undefined) && !(res && res.error === "Not a folder")) {
                root._startDirSize(Object.assign({}, req, { useCpp: false }));
                return;
            }
            if (!res)
                res = { ok: false };
            if (res.ok) {
                const next = Object.assign({}, root._dirSizeCache);
                const keys = Object.keys(next);
                if (keys.length >= 32) {
                    keys.sort((a, b) => next[a].at - next[b].at);
                    delete next[keys[0]];
                }
                next[req.path] = { at: Date.now(), res: res };
                root._dirSizeCache = next;
            }
            if (req.cb) {
                try { req.cb(res); } catch (e) { console.warn("[FileManagerService] dirsize callback error:", e); }
            }
        }
    }

    function loadDu(path: string, limit: int, cb, force): void {
        const key = String(path ?? "");
        const lim = limit > 0 ? limit : 6;
        if (!force && key.length > 0) {
            const hit = root._duCache[key];
            if (hit && (Date.now() - hit.at) < 120000) {
                if (cb)
                    cb({ ok: true, items: hit.items });
                return;
            }
        }
        const seq = ++root._duSeq;
        root._duCb = cb || null;
        const req = { path: key, limit: lim, seq: seq };
        if (duProc.running) {
            root._pendingDu = req;
            duProc.running = false;
            return;
        }
        root._startDu(req);
    }

    function mountDevice(device: string, cb): void {
        if (!device || root._mountActive || mountProc.running) {
            if (cb) cb({ ok: false, error: "Mount already in progress" });
            return;
        }
        root._mountActive = true;
        root._mountCb = cb || null;
        mountProc._buf = "";
        mountProc._awaitingExit = true;
        const args = ["mount-device", "--device", String(device)];
        mountProc._args = args;
        mountProc._usedCpp = root.helperReady;
        mountProc.command = root.helperReady
            ? [root.helperBinPath].concat(args)
            : ["python3", root.helperPyPath].concat(args);
        mountProc.running = true;
    }

    function mountNetwork(uri: string, username: string, domain: string, password: string, anonymous: bool, cb): void {
        if (!uri || root._netMountActive || netMountProc.running) {
            if (cb) cb({ ok: false, error: "Network mount already in progress" });
            return;
        }
        root._netMountActive = true;
        root._netMountCb = cb || null;
        netMountProc._buf = "";
        const cmd = ["python3", root.netMountScriptPath, "--action", "mount", "--uri", String(uri)];
        if (username && username.length > 0) { cmd.push("--username"); cmd.push(String(username)); }
        if (domain && domain.length > 0) { cmd.push("--domain"); cmd.push(String(domain)); }
        if (password && password.length > 0) { cmd.push("--password"); cmd.push(String(password)); }
        if (anonymous) cmd.push("--anonymous");
        netMountProc.command = cmd;
        netMountProc.running = true;
    }

    function unmountNetwork(target: string, cb): void {
        if (!target || root._netMountActive || netMountProc.running) {
            if (cb) cb({ ok: false, error: "Network operation already in progress" });
            return;
        }
        root._netMountActive = true;
        root._netMountCb = cb || null;
        netMountProc._buf = "";
        netMountProc.command = ["python3", root.netMountScriptPath, "--action", "unmount", "--uri", String(target)];
        netMountProc.running = true;
    }

    function loadRcloneRemotes(cb): void {
        if (cb)
            root._rcloneListCbs.push(cb);
        if (root._rcloneListActive || rcloneListProc.running)
            return;
        root._rcloneListActive = true;
        rcloneListProc._buf = "";
        rcloneListProc.command = ["python3", root.netMountScriptPath, "--action", "list-rclone"];
        rcloneListProc.running = true;
    }

    function mountRcloneRemote(remote: string, cb): void {
        if (!remote || root._netMountActive || netMountProc.running) {
            if (cb) cb({ ok: false, error: "Network operation already in progress" });
            return;
        }
        root._netMountActive = true;
        root._netMountCb = res => {
            root.loadRcloneRemotes(null);
            if (cb) cb(res);
        };
        netMountProc._buf = "";
        netMountProc.command = ["python3", root.netMountScriptPath, "--action", "mount-rclone", "--uri", String(remote)];
        netMountProc.running = true;
    }

    function unmountRcloneRemote(mountPath: string, cb): void {
        if (!mountPath || root._netMountActive || netMountProc.running) {
            if (cb) cb({ ok: false, error: "Network operation already in progress" });
            return;
        }
        root._netMountActive = true;
        root._netMountCb = res => {
            root.loadRcloneRemotes(null);
            if (cb) cb(res);
        };
        netMountProc._buf = "";
        netMountProc.command = ["python3", root.netMountScriptPath, "--action", "unmount-rclone", "--uri", String(mountPath)];
        netMountProc.running = true;
    }

    function openRcloneConfigTerminal(): void {
        root.openTerminalWithCommand(
            FileUtils.trimFileProtocol(Directories.home),
            'rclone config; echo ""; read -p "Press Enter to close..."'
        );
    }

    function _runExtraOp(pyCode: string, args, cb): void {
        if (root._extraOpActive || extraOpProc.running) {
            if (cb) cb({ ok: false, error: "Operation already in progress" });
            return;
        }
        root._extraOpActive = true;
        root._extraOpCb = cb || null;
        extraOpProc._buf = "";
        const cmd = ["python3", "-c", pyCode];
        if (Array.isArray(args)) {
            for (let i = 0; i < args.length; i++)
                cmd.push(String(args[i]));
        }
        extraOpProc.command = cmd;
        extraOpProc.running = true;
    }

    function duplicateItems(paths, cb): void {
        const py = [
            "import json, os, shutil, sys",
            "paths = json.loads(sys.argv[1])",
            "created = []",
            "for p in paths:",
            "  if not os.path.exists(p): continue",
            "  d, base = os.path.dirname(p), os.path.basename(p)",
            "  stem, ext = (base, '') if os.path.isdir(p) else os.path.splitext(base)",
            "  cand = os.path.join(d, f'{stem} (copy){ext}')",
            "  n = 2",
            "  while os.path.exists(cand):",
            "    cand = os.path.join(d, f'{stem} (copy {n}){ext}')",
            "    n += 1",
            "  if os.path.isdir(p): shutil.copytree(p, cand, symlinks=True)",
            "  else: shutil.copy2(p, cand)",
            "  created.append(cand)",
            "print(json.dumps({'ok': True, 'created': created}))"
        ].join("\n");
        root._runExtraOp(py, [JSON.stringify(paths ?? [])], cb);
    }

    function createSymlink(targetPath: string, cb): void {
        const py = [
            "import json, os, sys",
            "p = sys.argv[1]",
            "if not os.path.exists(p): print(json.dumps({'ok': False, 'error': 'Source not found'})); sys.exit(0)",
            "d, base = os.path.dirname(p), os.path.basename(p)",
            "cand = os.path.join(d, f'{base} (link)')",
            "n = 2",
            "while os.path.lexists(cand):",
            "  cand = os.path.join(d, f'{base} (link {n})')",
            "  n += 1",
            "os.symlink(p, cand)",
            "print(json.dumps({'ok': True, 'link': cand}))"
        ].join("\n");
        root._runExtraOp(py, [String(targetPath ?? "")], cb);
    }

    function listOpenWithApps(filePath: string, cb): void {
        const py = [
            "import json, os, subprocess, sys",
            "p = sys.argv[1]",
            "mime = ''",
            "try:",
            "  r = subprocess.run(['gio', 'info', '-a', 'standard::content-type', p], capture_output=True, text=True, timeout=5)",
            "  for ln in r.stdout.splitlines():",
            "    if 'standard::content-type:' in ln: mime = ln.split(':', 2)[-1].strip(); break",
            "except Exception: pass",
            "apps = []",
            "if mime:",
            "  try:",
            "    r = subprocess.run(['gio', 'mime', mime], capture_output=True, text=True, timeout=5)",
            "    seen = set()",
            "    for ln in r.stdout.splitlines():",
            "      ln = ln.strip()",
            "      if ln.endswith('.desktop') and ln not in seen:",
            "        seen.add(ln)",
            "        label = ln[:-8].split('.')[-1].replace('-', ' ').title()",
            "        apps.append({'desktop': ln, 'label': label})",
            "  except Exception: pass",
            "print(json.dumps({'ok': True, 'mime': mime, 'apps': apps[:8]}))"
        ].join("\n");
        root._runExtraOp(py, [String(filePath ?? "")], cb);
    }

    function openWithApp(desktopId: string, filePath: string): void {
        if (!desktopId || !filePath) return;
        Quickshell.execDetached(["gtk-launch", String(desktopId), String(filePath)]);
    }

    function getThumbCacheStats(cb): void {
        const py = [
            "import json, os",
            "base = os.path.expanduser('~/.cache/thumbnails')",
            "total = 0; count = 0",
            "if os.path.isdir(base):",
            "  for r, _, files in os.walk(base):",
            "    for f in files:",
            "      try: total += os.path.getsize(os.path.join(r, f)); count += 1",
            "      except OSError: pass",
            "print(json.dumps({'ok': True, 'bytes': total, 'count': count}))"
        ].join("\n");
        root._runExtraOp(py, [], cb);
    }

    function clearThumbCache(cb): void {
        const py = [
            "import json, os, shutil",
            "base = os.path.expanduser('~/.cache/thumbnails')",
            "for sub in ('normal', 'large', 'fail'):",
            "  p = os.path.join(base, sub)",
            "  if os.path.isdir(p): shutil.rmtree(p, ignore_errors=True)",
            "print(json.dumps({'ok': True}))"
        ].join("\n");
        root._runExtraOp(py, [], res => {
            root.thumbMap = ({});
            root.thumbRev += 1;
            root.thumbRev += 1;
            if (cb) cb(res);
        });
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
        const target = String(mountPoint ?? "");
        const list = root.roots ?? [];
        for (let i = 0; i < list.length; i++) {
            const r = list[i];
            if (r && r.iiLinkDev && (r.mount === target || r.mountBase === target || r.id === target)) {
                root.ejectIiLinkPhone(String(r.iiLinkDev), cb);
                return;
            }
        }
        root._enqueue(["eject", "--mount", target], cb, true);
    }

    function ejectIiLinkPhone(dev: string, cb): void {
        if (!dev) {
            if (cb) cb({ ok: false, error: "No phone device specified" });
            return;
        }
        if (!root.iiShellRunning) {
            if (cb) cb({ ok: false, error: "ii shell is not running" });
            return;
        }
        root.callShellIpc(["iiLink", "unmountPhone", String(dev)]);
        rootsRefreshDebounce.restart();
        if (cb)
            cb({ ok: true });
    }

    function refreshPhoneStorage(dev: string): void {
        if (!dev || !root.iiShellRunning)
            return;
        root.callShellIpc(["iiLink", "refreshPhoneStorage", String(dev)]);
        iiLinkStorageRefreshTimer.restart();
    }

    function compressItems(paths, destArchive: string, cb): void {
        root._enqueue(["compress", "--paths-json", JSON.stringify(paths ?? []), "--dest", String(destArchive ?? "")], cb, true);
    }

    function chmodPath(path: string, modeOctal: string, cb): void {
        root._enqueue(["chmod", "--path", String(path ?? ""), "--mode", String(modeOctal ?? "")], cb, true);
    }

    function computeChecksum(path: string, cb): void {
        root._enqueue(["checksum", "--path", String(path ?? "")], cb, true);
    }

    function listArchive(path: string, cb): void {
        root._enqueue(["archive-list", "--path", String(path ?? "")], cb, false);
    }

    function mountIso(path: string, cb): void {
        root._enqueue(["mount-iso", "--path", String(path ?? "")], res => {
            if (res && res.ok)
                root.loadRoots(null);
            if (cb)
                cb(res);
        }, true);
    }

    function unmountIso(device: string, cb): void {
        root._enqueue(["unmount-iso", "--device", String(device ?? "")], res => {
            if (res && res.ok)
                root.loadRoots(null);
            if (cb)
                cb(res);
        }, true);
    }

    function completePath(prefix: string, cb): void {
        root._enqueue(["complete", "--prefix", String(prefix ?? "")], cb, false);
    }

    function batchRename(pairs, cb): void {
        const flat = [];
        const list = Array.isArray(pairs) ? pairs : [];
        for (let i = 0; i < list.length; i++) {
            const p = list[i];
            if (p && p.from && p.to) {
                flat.push(String(p.from));
                flat.push(String(p.to));
            }
        }
        root._enqueue(["batch-rename", "--pairs-json", JSON.stringify(flat)], res => {
            if (res && res.ok) {
                const seen = {};
                for (let i = 0; i < list.length; i++) {
                    const p = String(list[i]?.from ?? "");
                    const sl = p.lastIndexOf("/");
                    const par = sl <= 0 ? "/" : p.slice(0, sl);
                    if (!seen[par]) {
                        seen[par] = true;
                        root.directoryMutated(par);
                    }
                }
            }
            if (cb)
                cb(res);
        }, true);
    }

    function _pathToFileUri(p: string): string {
        const parts = String(p ?? "").split("/");
        for (let i = 0; i < parts.length; i++)
            parts[i] = encodeURIComponent(parts[i]);
        return "file://" + parts.join("/");
    }

    // Sync Ctrl+C / Ctrl+X with Wayland clipboard (text/uri-list + gnome-copied-files)
    // so files copied here paste into Discord, Telegram, browsers, VS Code, Nautilus, etc.
    function syncSystemClipboard(paths, mode: string): void {
        const list = Array.isArray(paths) ? paths.filter(Boolean) : [];
        if (list.length === 0)
            return;
        const uris = [];
        for (let i = 0; i < list.length; i++)
            uris.push(root._pathToFileUri(String(list[i])));
        const uriPayload = uris.join("\r\n") + "\r\n";
        const gnomePayload = (mode === "cut" ? "cut\n" : "copy\n") + uris.join("\n");
        Quickshell.execDetached([
            "sh", "-c",
            "printf '%s' \"$1\" | wl-copy -t text/uri-list 2>/dev/null; printf '%s' \"$2\" | wl-copy -t x-special/gnome-copied-files 2>/dev/null || true",
            "sh", uriPayload, gnomePayload
        ]);
    }

    property var _clipReadCb: null
    function readSystemClipboard(destDir: string, cb): void {
        if (clipReadProc.running) {
            if (cb) cb({ ok: false });
            return;
        }
        root._clipReadCb = cb || null;
        const script = [
            "import os, subprocess, sys, json, urllib.parse, datetime",
            "dest = sys.argv[1]",
            "def run(cmd):",
            "    try:",
            "        return subprocess.run(cmd, capture_output=True, timeout=3)",
            "    except Exception:",
            "        return None",
            "r = run(['wl-paste', '-l'])",
            "if not r or r.returncode != 0:",
            "    print(json.dumps({'ok': False}))",
            "    raise SystemExit(0)",
            "mimes = [m.strip() for m in r.stdout.decode('utf-8', 'ignore').splitlines() if m.strip()]",
            "if 'x-special/gnome-copied-files' in mimes:",
            "    d = run(['wl-paste', '-t', 'x-special/gnome-copied-files'])",
            "    if d and d.returncode == 0:",
            "        lines = [l.strip() for l in d.stdout.decode('utf-8', 'ignore').splitlines() if l.strip()]",
            "        mode = 'cut' if (lines and lines[0] == 'cut') else 'copy'",
            "        paths = []",
            "        for l in lines[1:]:",
            "            if l.startswith('file://'):",
            "                p = urllib.parse.unquote(urllib.parse.urlparse(l).path)",
            "                if os.path.exists(p): paths.append(p)",
            "        if paths:",
            "            print(json.dumps({'ok': True, 'kind': 'files', 'op': mode, 'paths': paths}))",
            "            raise SystemExit(0)",
            "if 'text/uri-list' in mimes:",
            "    d = run(['wl-paste', '-t', 'text/uri-list'])",
            "    if d and d.returncode == 0:",
            "        paths = []",
            "        for l in d.stdout.decode('utf-8', 'ignore').splitlines():",
            "            l = l.strip()",
            "            if l.startswith('file://'):",
            "                p = urllib.parse.unquote(urllib.parse.urlparse(l).path)",
            "                if os.path.exists(p): paths.append(p)",
            "        if paths:",
            "            print(json.dumps({'ok': True, 'kind': 'files', 'op': 'copy', 'paths': paths}))",
            "            raise SystemExit(0)",
            "if dest and os.path.isdir(dest) and ('image/png' in mimes or 'image/jpeg' in mimes):",
            "    mime = 'image/png' if 'image/png' in mimes else 'image/jpeg'",
            "    ext = '.png' if mime == 'image/png' else '.jpg'",
            "    d = run(['wl-paste', '-t', mime])",
            "    if d and d.returncode == 0 and len(d.stdout) > 64:",
            "        ts = datetime.datetime.now().strftime('%Y-%m-%d %H-%M-%S')",
            "        out_p = os.path.join(dest, f'Pasted image {ts}{ext}')",
            "        with open(out_p, 'wb') as f: f.write(d.stdout)",
            "        print(json.dumps({'ok': True, 'kind': 'image', 'path': out_p}))",
            "        raise SystemExit(0)",
            "print(json.dumps({'ok': False}))"
        ].join("\n");
        clipReadProc.command = ["python3", "-c", script, String(destDir ?? "")];
        clipReadProc.running = true;
    }

    Process {
        id: clipReadProc
        stdout: StdioCollector {
            onStreamFinished: {
                const cb = root._clipReadCb;
                root._clipReadCb = null;
                if (!cb) return;
                try {
                    const parsed = JSON.parse(String(text || "").trim() || "{}");
                    cb(parsed);
                } catch (e) {
                    cb({ ok: false });
                }
            }
        }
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

    function _resolvedTerminalCmd(): string {
        const cfg = String(Config.options?.apps?.terminal ?? "").trim();
        if (cfg.length > 0)
            return cfg;
        const envTerm = String(Quickshell.env("TERMINAL") ?? "").trim();
        if (envTerm.length > 0)
            return envTerm;
        return "kitty -1";
    }

    function openInTerminal(dirPath: string): void {
        const raw = String(dirPath ?? "").trim() || FileUtils.trimFileProtocol(Directories.home);
        const term = root._resolvedTerminalCmd();
        // Split configured terminal command safely (e.g. "kitty -1" has arguments, so
        // `exec "$term"` would look for a binary literally named "kitty -1").
        // For kitty, pass `--directory "$DIR"` so single-instance (`kitty -1`) always
        // opens in the requested folder.
        const script =
            'DIR="$1"; TERM_CMD="$2"; ' +
            'if [ -n "$DIR" ] && [ ! -d "$DIR" ]; then DIR="$(dirname -- "$DIR")"; fi; ' +
            'if [ ! -d "$DIR" ]; then DIR="$HOME"; fi; ' +
            'cd -- "$DIR" || exit 1; ' +
            'read -r -a PARTS <<< "$TERM_CMD"; ' +
            'BIN="${PARTS[0]}"; ' +
            'if [ -n "$BIN" ] && command -v "$BIN" >/dev/null 2>&1; then ' +
            '  case "$(basename -- "$BIN")" in ' +
            '    kitty) exec "${PARTS[@]}" --directory "$DIR" ;; ' +
            '    alacritty) exec "${PARTS[@]}" --working-directory "$DIR" ;; ' +
            '    foot) exec "${PARTS[@]}" --working-directory="$DIR" ;; ' +
            '    wezterm) exec "${PARTS[@]}" start --cwd "$DIR" ;; ' +
            '    ghostty) exec "${PARTS[@]}" --working-directory="$DIR" ;; ' +
            '    konsole) exec "${PARTS[@]}" --workdir "$DIR" ;; ' +
            '    *) exec "${PARTS[@]}" ;; ' +
            '  esac; ' +
            'fi; ' +
            'for t in kitty alacritty foot wezterm ghostty konsole gnome-terminal xterm; do ' +
            '  if command -v "$t" >/dev/null 2>&1; then ' +
            '    case "$t" in ' +
            '      kitty) exec kitty -1 --directory "$DIR" ;; ' +
            '      *) exec "$t" ;; ' +
            '    esac; ' +
            '  fi; ' +
            'done';
        Quickshell.execDetached(["bash", "-c", script, "bash", raw, term]);
    }

    // Alias used by SelectionBar.qml and older callers
    function openTerminal(dirPath: string): void {
        root.openInTerminal(dirPath);
    }

    // Supports both openTerminalWithCommand(cmd) and openTerminalWithCommand(dirPath, cmd)
    function openTerminalWithCommand(arg1: string, arg2): void {
        const hasTwo = (arg2 !== undefined && arg2 !== null && String(arg2).length > 0);
        const rawDir = hasTwo ? String(arg1 ?? "").trim() : FileUtils.trimFileProtocol(Directories.home);
        const cmdStr = hasTwo ? String(arg2 ?? "") : String(arg1 ?? "");
        const term = root._resolvedTerminalCmd();
        const script =
            'DIR="$1"; TERM_CMD="$2"; CMD="$3"; ' +
            'if [ -n "$DIR" ] && [ ! -d "$DIR" ]; then DIR="$(dirname -- "$DIR")"; fi; ' +
            'if [ ! -d "$DIR" ]; then DIR="$HOME"; fi; ' +
            'cd -- "$DIR" || exit 1; ' +
            'read -r -a PARTS <<< "$TERM_CMD"; ' +
            'BIN="${PARTS[0]}"; ' +
            'if [ -n "$BIN" ] && command -v "$BIN" >/dev/null 2>&1; then ' +
            '  case "$(basename -- "$BIN")" in ' +
            '    kitty) exec "${PARTS[@]}" --directory "$DIR" bash -lc "$CMD" ;; ' +
            '    wezterm) exec "${PARTS[@]}" start --cwd "$DIR" -- bash -lc "$CMD" ;; ' +
            '    foot) exec "${PARTS[@]}" --working-directory="$DIR" bash -lc "$CMD" ;; ' +
            '    alacritty) exec "${PARTS[@]}" --working-directory "$DIR" -e bash -lc "$CMD" ;; ' +
            '    ghostty) exec "${PARTS[@]}" --working-directory="$DIR" -e bash -lc "$CMD" ;; ' +
            '    konsole) exec "${PARTS[@]}" --workdir "$DIR" -e bash -lc "$CMD" ;; ' +
            '    *) exec "${PARTS[@]}" -e bash -lc "$CMD" ;; ' +
            '  esac; ' +
            'fi; ' +
            'for t in kitty alacritty foot wezterm ghostty konsole gnome-terminal xterm; do ' +
            '  if command -v "$t" >/dev/null 2>&1; then ' +
            '    exec "$t" -e bash -lc "$CMD"; ' +
            '  fi; ' +
            'done';
        Quickshell.execDetached(["bash", "-c", script, "bash", rawDir, term, cmdStr]);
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
                    root.helperCanDownload = !!parsed.canDownload;
                    root.helperCompiler = String(parsed.compiler ?? "");
                    root.helperDistro = String(parsed.distro ?? "");
                } else {
                    root.helperReady = false;
                }
                root.helperStatusChanged();
                // An optional helper, downloaded once it is needed: fs_helper.py serves
                // meanwhile, and a failure stays in Settings with Download and Build here.
                // One built here is the user's to rebuild, never replaced by a download.
                if (!root.helperReady && root.helperCanDownload && parsed?.builtHere !== true && !root._helperAutoFetched) {
                    root._helperAutoFetched = true;
                    root.getHelper("fetch", null);
                }
            }
        }
    }

    Process {
        id: buildProc
        property string _buf: ""
        stdout: StdioCollector {
            onStreamFinished: buildProc._buf = text
        }
        onExited: (exitCode, exitStatus) => {
            const raw = buildProc._buf.trim();
            buildProc._buf = "";
            let parsed = null;
            if (raw.length > 0) {
                try {
                    parsed = JSON.parse(raw);
                } catch (e) {
                    parsed = null;
                }
            }
            const fetched = root.helperFetching;
            root.helperBuilding = false;
            root.helperFetching = false;
            const succeeded = exitCode === 0 && parsed && parsed.ok && parsed.ready;
            if (succeeded) {
                root.helperReady = true;
                root.helperError = "";
                root.helperCompiler = String(parsed.compiler ?? root.helperCompiler);
                root.helperDistro = String(parsed.distro ?? root.helperDistro);
            } else {
                // A failure leaves the previous binary in place; the script says whether it works.
                root.helperReady = parsed?.ready === true;
                root.helperError = String(parsed?.error ?? (fetched ? Translation.tr("Download failed") : Translation.tr("Build failed")));
            }
            root.helperStatusChanged();
            const cb = root._helperCallback;
            root._helperCallback = null;
            if (cb)
                cb({ ok: succeeded, error: root.helperError, compiler: root.helperCompiler, distro: root.helperDistro });
        }
    }

    Process {
        id: workerProc
        property string _buf: ""
        property bool _awaitingExit: false
        stdout: StdioCollector {
            id: workerStdout
            onStreamFinished: workerProc._buf = text
        }
        onExited: (exitCode, exitStatus) => {
            workerProc._awaitingExit = false;
            const out = workerProc._buf || workerStdout.text || "";
            workerProc._buf = "";
            root._finishActiveJob(exitCode, out);
        }
        onRunningChanged: {
            if (!running && workerProc._awaitingExit) {
                workerProc._awaitingExit = false;
                workerProc._buf = "";
                root._finishActiveJob(127, "");
            }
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
                        const prev = root.thumbMap ?? {};
                        const prevKeys = Object.keys(prev);
                        const base = prevKeys.length > 4000 ? {} : Object.assign({}, prev);
                        const next = Object.assign(base, parsed.thumbs);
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
            if (exitCode === 0 && parsed && typeof parsed === "object") {
                root.iiShellRunning = true;
                root.googleDriveStatus = parsed;
            } else {
                if (exitCode !== 0)
                    root.iiShellRunning = false;
                const opts = Config.options?.googleDrive ?? ({});
                const fallback = {
                    configured: !!opts.enabled || Number(opts.totalDriveUsageMb ?? 0) > 0,
                    syncing: false,
                    progress: 0,
                    standalone: true
                };
                root.googleDriveStatus = fallback;
                parsed = fallback;
            }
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
        id: sysIntProc
        property string _buf: ""
        stdout: StdioCollector {
            onStreamFinished: sysIntProc._buf = text
        }
        onExited: (exitCode, exitStatus) => {
            root._sysIntActive = false;
            const raw = sysIntProc._buf.trim();
            sysIntProc._buf = "";
            let parsed = null;
            if (raw.length > 0) {
                try {
                    parsed = JSON.parse(raw);
                } catch (e) {
                    parsed = null;
                }
            }
            if (parsed && typeof parsed === "object") {
                if (typeof parsed.iiShellRunning === "boolean")
                    root.iiShellRunning = parsed.iiShellRunning;
                if (parsed.status && typeof parsed.status === "object")
                    root.systemIntegrationStatus = parsed.status;
                else if (typeof parsed.desktopInstalled === "boolean")
                    root.systemIntegrationStatus = parsed;
            }
            const cbs = root._sysIntCbs.slice();
            root._sysIntCbs = [];
            for (let i = 0; i < cbs.length; i++) {
                try {
                    cbs[i](parsed || { ok: false, error: `System integration helper exited with code ${exitCode}` });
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


    Process {
        id: searchProc
        property string _buf: ""
        property int _seq: 0
        property bool _usedCpp: false
        property var _req: null
        property bool _awaitingExit: false
        stdout: StdioCollector {
            id: searchStdout
            onStreamFinished: searchProc._buf = text
        }
        function _handleExit(exitCode: int): void {
            const seq = searchProc._seq;
            const usedCpp = searchProc._usedCpp;
            const prevReq = searchProc._req;
            const raw = (searchProc._buf || searchStdout.text || "").trim();
            searchProc._buf = "";
            if (root._pendingSearch !== null) {
                const nextReq = root._pendingSearch;
                root._startSearch(nextReq);
                return;
            }
            if (seq !== root._searchSeq)
                return;
            let parsed = null;
            if (raw.length > 0) {
                try { parsed = JSON.parse(raw); } catch (e) { parsed = null; }
            }
            if (usedCpp && prevReq && prevReq.allowFallback !== false && (parsed === null || (exitCode !== 0 && !parsed.error))) {
                root.helperReady = false;
                root.helperStatusChanged();
                root._startSearch(Object.assign({}, prevReq, { allowFallback: false }));
                return;
            }
            const cb = root._searchCb;
            root._searchCb = null;
            if (cb) {
                try { cb(parsed || { ok: false, error: `Search exited with code ${exitCode}` }); } catch (e) {}
            }
        }
        onExited: (exitCode, exitStatus) => {
            searchProc._awaitingExit = false;
            searchProc._handleExit(exitCode);
        }
        onRunningChanged: {
            if (!running && searchProc._awaitingExit) {
                searchProc._awaitingExit = false;
                searchProc._buf = "";
                searchProc._handleExit(127);
            }
        }
    }

    Process {
        id: duProc
        property string _buf: ""
        property string _path: ""
        property int _seq: 0
        property bool _usedCpp: false
        property var _req: null
        property bool _awaitingExit: false
        stdout: StdioCollector {
            id: duStdout
            onStreamFinished: duProc._buf = text
        }
        function _handleExit(exitCode: int): void {
            const seq = duProc._seq;
            const pth = duProc._path;
            const usedCpp = duProc._usedCpp;
            const prevReq = duProc._req;
            const raw = (duProc._buf || duStdout.text || "").trim();
            duProc._buf = "";
            if (root._pendingDu !== null) {
                const nextReq = root._pendingDu;
                root._startDu(nextReq);
                return;
            }
            if (seq !== root._duSeq)
                return;
            let parsed = null;
            if (raw.length > 0) {
                try { parsed = JSON.parse(raw); } catch (e) { parsed = null; }
            }
            if (usedCpp && prevReq && prevReq.allowFallback !== false && (parsed === null || (exitCode !== 0 && !parsed.error))) {
                root.helperReady = false;
                root.helperStatusChanged();
                root._startDu(Object.assign({}, prevReq, { allowFallback: false }));
                return;
            }
            if (parsed && parsed.ok && Array.isArray(parsed.items) && parsed.items.length > 0 && pth.length > 0) {
                const nextCache = Object.assign({}, root._duCache);
                const keys = Object.keys(nextCache);
                if (keys.length >= 16) {
                    keys.sort((a, b) => (nextCache[a]?.at ?? 0) - (nextCache[b]?.at ?? 0));
                    delete nextCache[keys[0]];
                }
                nextCache[pth] = { items: parsed.items, at: Date.now() };
                root._duCache = nextCache;
            }
            const cb = root._duCb;
            root._duCb = null;
            if (cb) {
                try { cb(parsed || { ok: false, items: [] }); } catch (e) {}
            }
        }
        onExited: (exitCode, exitStatus) => {
            duProc._awaitingExit = false;
            duProc._handleExit(exitCode);
        }
        onRunningChanged: {
            if (!running && duProc._awaitingExit) {
                duProc._awaitingExit = false;
                duProc._buf = "";
                duProc._handleExit(127);
            }
        }
    }

    Process {
        id: mountProc
        property string _buf: ""
        property bool _usedCpp: false
        property var _args: []
        property bool _awaitingExit: false
        stdout: StdioCollector {
            id: mountStdout
            onStreamFinished: mountProc._buf = text
        }
        function _handleExit(exitCode: int): void {
            const usedCpp = mountProc._usedCpp;
            const args = mountProc._args;
            const raw = (mountProc._buf || mountStdout.text || "").trim();
            mountProc._buf = "";
            let parsed = null;
            if (raw.length > 0) {
                try { parsed = JSON.parse(raw); } catch (e) { parsed = null; }
            }
            if (usedCpp && Array.isArray(args) && args.length > 0 && (parsed === null || (exitCode !== 0 && !parsed.error))) {
                root.helperReady = false;
                root.helperStatusChanged();
                mountProc._usedCpp = false;
                mountProc._awaitingExit = true;
                mountProc.command = ["python3", root.helperPyPath].concat(args);
                mountProc.running = true;
                return;
            }
            root._mountActive = false;
            if (!parsed)
                parsed = { ok: false, error: `Mount exited with code ${exitCode}` };
            if (parsed.ok)
                root.loadRoots(null);
            const cb = root._mountCb;
            root._mountCb = null;
            if (cb) {
                try { cb(parsed); } catch (e) {}
            }
        }
        onExited: (exitCode, exitStatus) => {
            mountProc._awaitingExit = false;
            mountProc._handleExit(exitCode);
        }
        onRunningChanged: {
            if (!running && mountProc._awaitingExit) {
                mountProc._awaitingExit = false;
                mountProc._buf = "";
                mountProc._handleExit(127);
            }
        }
    }

    Process {
        id: netMountProc
        property string _buf: ""
        stdout: StdioCollector {
            onStreamFinished: netMountProc._buf = text
        }
        onExited: (exitCode, exitStatus) => {
            root._netMountActive = false;
            const raw = netMountProc._buf.trim();
            netMountProc._buf = "";
            let parsed = null;
            if (raw.length > 0) {
                try { parsed = JSON.parse(raw); } catch (e) { parsed = null; }
            }
            if (!parsed)
                parsed = { ok: false, error: `Network mount exited with code ${exitCode}` };
            if (parsed.ok)
                root.loadRoots(null);
            const cb = root._netMountCb;
            root._netMountCb = null;
            if (cb) {
                try { cb(parsed); } catch (e) {}
            }
        }
    }

    Process {
        id: rcloneListProc
        property string _buf: ""
        stdout: StdioCollector {
            onStreamFinished: rcloneListProc._buf = text
        }
        onExited: (exitCode, exitStatus) => {
            root._rcloneListActive = false;
            const raw = rcloneListProc._buf.trim();
            rcloneListProc._buf = "";
            let parsed = null;
            if (raw.length > 0) {
                try { parsed = JSON.parse(raw); } catch (e) { parsed = null; }
            }
            if (parsed && parsed.ok) {
                root.rcloneInstalled = !!parsed.installed;
                root.rcloneVersion = String(parsed.version ?? "");
                root.rcloneRemotes = Array.isArray(parsed.remotes) ? parsed.remotes : [];
            }
            const cbs = root._rcloneListCbs.slice();
            root._rcloneListCbs = [];
            for (let i = 0; i < cbs.length; i++) {
                try { cbs[i](parsed); } catch (e) {}
            }
        }
    }

    Process {
        id: extraOpProc
        property string _buf: ""
        stdout: StdioCollector {
            onStreamFinished: extraOpProc._buf = text
        }
        onExited: (exitCode, exitStatus) => {
            root._extraOpActive = false;
            const raw = extraOpProc._buf.trim();
            extraOpProc._buf = "";
            let parsed = null;
            if (raw.length > 0) {
                try { parsed = JSON.parse(raw); } catch (e) { parsed = null; }
            }
            if (!parsed)
                parsed = { ok: false, error: `Operation failed (code ${exitCode})` };
            const cb = root._extraOpCb;
            root._extraOpCb = null;
            if (cb) {
                try { cb(parsed); } catch (e) {}
            }
        }
    }

    function loadOpenWithApps(path: string, cb): void {
        if (!path) {
            if (cb) cb({ ok: false, error: "No file specified", recommended: [], other: [] });
            return;
        }
        const seq = ++root._openWithListSeq;
        root._openWithListCb = cb || null;
        openWithListProc._seq = seq;
        if (openWithListProc.running)
            openWithListProc.running = false;
        openWithListProc.command = ["python3", root.openWithScriptPath, "--action", "list", "--path", String(path)];
        openWithListProc.running = true;
    }

    function launchOpenWithApp(appId: string, paths, setDefault: bool, mime: string, cb): void {
        const list = Array.isArray(paths) ? paths.filter(Boolean) : (paths ? [String(paths)] : []);
        if (!appId || list.length === 0) {
            if (cb) cb({ ok: false, error: "Invalid application or file" });
            return;
        }
        const seq = ++root._openWithLaunchSeq;
        root._openWithLaunchCb = cb || null;
        openWithLaunchProc._seq = seq;
        if (openWithLaunchProc.running)
            openWithLaunchProc.running = false;
        openWithLaunchProc.command = [
            "python3", root.openWithScriptPath,
            "--action", "launch",
            "--app-id", String(appId),
            "--paths-json", JSON.stringify(list),
            "--set-default", setDefault ? "1" : "0",
            "--mime", String(mime ?? "")
        ];
        openWithLaunchProc.running = true;
    }

    Process {
        id: openWithListProc
        property int _seq: 0
        stdout: StdioCollector {
            onStreamFinished: {
                if (openWithListProc._seq !== root._openWithListSeq)
                    return;
                const raw = String(text || "").trim();
                let parsed = null;
                if (raw.length > 0) {
                    try { parsed = JSON.parse(raw); } catch (e) { parsed = null; }
                }
                if (!parsed)
                    parsed = { ok: false, error: "Failed to list compatible apps", recommended: [], other: [] };
                const cb = root._openWithListCb;
                root._openWithListCb = null;
                if (cb) {
                    try { cb(parsed); } catch (e) {}
                }
            }
        }
    }

    Process {
        id: openWithLaunchProc
        property int _seq: 0
        stdout: StdioCollector {
            onStreamFinished: {
                if (openWithLaunchProc._seq !== root._openWithLaunchSeq)
                    return;
                const raw = String(text || "").trim();
                let parsed = null;
                if (raw.length > 0) {
                    try { parsed = JSON.parse(raw); } catch (e) { parsed = null; }
                }
                if (!parsed)
                    parsed = { ok: false, error: "Failed to launch application" };
                const cb = root._openWithLaunchCb;
                root._openWithLaunchCb = null;
                if (cb) {
                    try { cb(parsed); } catch (e) {}
                }
            }
        }
    }

    // ── Real-time volume/mount watcher (USB, partitions, MTP, SMB, SFTP) ──
    Timer {
        id: rootsRefreshDebounce
        interval: 250
        repeat: false
        onTriggered: {
            root.loadRoots(null);
            root.loadIiLinkPhones();
        }
    }

    Process {
        id: mountMonitorProc
        command: ["gio", "mount", "-o"]
        running: false
        stdout: SplitParser {
            onRead: line => {
                const t = String(line ?? "").trim();
                // Ignore gio's startup banner ("Monitoring events. Press Ctrl+C to quit.")
                if (t.length > 0 && !t.startsWith("Monitoring events"))
                    rootsRefreshDebounce.restart();
            }
        }
    }

    property double _iiLinkPhonesLastAt: 0

    function loadIiLinkPhones(force): void {
        if (root._iiLinkPhonesActive || iiLinkPhonesProc.running)
            return;
        const now = Date.now();
        if (!force && root._iiLinkMountDev.length === 0 && (now - root._iiLinkPhonesLastAt) < 2000)
            return;
        root._iiLinkPhonesLastAt = now;
        root._iiLinkPhonesActive = true;
        iiLinkPhonesProc._buf = "";
        iiLinkPhonesProc.command = ["qs", "-c", "ii", "ipc", "call", "iiLink", "phoneFilesStatus"];
        iiLinkPhonesProc.running = true;
    }

    function mountIiLinkPhone(dev: string, cb): void {
        if (!dev) {
            if (cb) cb({ ok: false, error: "No phone device specified" });
            return;
        }
        if (!root.iiShellRunning) {
            if (cb) cb({ ok: false, error: "ii shell is not running" });
            return;
        }
        root._iiLinkMountDev = String(dev);
        root._iiLinkMountCb = cb || null;
        root._iiLinkMountTries = 0;
        root.callShellIpc(["iiLink", "mountPhone", String(dev)]);
        iiLinkMountPoll.restart();
    }

    Process {
        id: iiLinkPhonesProc
        property string _buf: ""
        stdout: StdioCollector {
            onStreamFinished: iiLinkPhonesProc._buf = text
        }
        onExited: (exitCode, exitStatus) => {
            root._iiLinkPhonesActive = false;
            const raw = iiLinkPhonesProc._buf.trim();
            iiLinkPhonesProc._buf = "";
            if (exitCode !== 0) {
                root.iiShellRunning = false;
            } else {
                root.iiShellRunning = true;
            }
            if (exitCode === 0 && raw.length > 0) {
                try {
                    const parsed = JSON.parse(raw);
                    if (Array.isArray(parsed)) {
                        root.iiLinkPhones = parsed;
                        root._mergeRoots();
                        for (let i = 0; i < parsed.length; i++) {
                            const p = parsed[i];
                            if (p && p.dev && p.canPerf && !(p.storage && Number(p.storage.total) > 0)) {
                                const tries = Number(root._storageProbeRetries[p.dev] ?? 0);
                                if (tries < 2) {
                                    const nextR = Object.assign({}, root._storageProbeRetries);
                                    nextR[p.dev] = tries + 1;
                                    root._storageProbeRetries = nextR;
                                    root.refreshPhoneStorage(String(p.dev));
                                }
                            }
                        }
                    }
                } catch (e) {}
            }
            if (root._iiLinkMountDev.length > 0) {
                const list = root.iiLinkPhones ?? [];
                for (let i = 0; i < list.length; i++) {
                    if (list[i].dev === root._iiLinkMountDev && list[i].mounted && list[i].mountPath) {
                        const target = String(list[i].openPath || list[i].mountPath);
                        const cb = root._iiLinkMountCb;
                        root._iiLinkMountDev = "";
                        root._iiLinkMountCb = null;
                        iiLinkMountPoll.stop();
                        root.loadRoots(null);
                        if (cb) {
                            try { cb({ ok: true, mount: target }); } catch (e) {}
                        }
                        return;
                    }
                }
            }
        }
    }

    Timer {
        id: iiLinkStorageRefreshTimer
        interval: 2600
        repeat: false
        onTriggered: root.loadIiLinkPhones()
    }

    Timer {
        id: iiLinkMountPoll
        interval: 450
        repeat: true
        onTriggered: {
            root._iiLinkMountTries += 1;
            if (root._iiLinkMountTries > 18) {
                iiLinkMountPoll.stop();
                const cb = root._iiLinkMountCb;
                root._iiLinkMountDev = "";
                root._iiLinkMountCb = null;
                if (cb) {
                    try { cb({ ok: false, error: "Timed out waiting for phone SFTP mount" }); } catch (e) {}
                }
                return;
            }
            root.loadIiLinkPhones();
        }
    }

    function querySmartFolder(scope: string, conds, fileTags, showHidden: bool, cb, recursive, includeFolders): void {
        const req = {
            seq: ++root._smartSeq,
            payload: JSON.stringify({
                scope: String(scope || "everywhere"),
                conds: Array.isArray(conds) ? conds : [],
                fileTags: fileTags || {},
                showHidden: !!showHidden,
                recursive: recursive === undefined ? true : !!recursive,
                includeFolders: !!includeFolders,
                limit: 500
            }),
            cb: cb
        };
        if (smartProc.running) {
            root._pendingSmart = req;
            smartProc.running = false;
            return;
        }
        root._startSmartReq(req);
    }

    function _startSmartReq(req): void {
        root._smartCb = req.cb;
        smartProc._seq = req.seq;
        smartProc._buf = "";
        smartProc.command = ["python3", "-c", "import sys,subprocess; p=subprocess.run(['python3',sys.argv[1]],input=sys.argv[2],text=True,capture_output=True); sys.stdout.write(p.stdout)", root.smartScriptPath, req.payload];
        smartProc.running = true;
    }

    Process {
        id: smartProc
        property int _seq: 0
        property string _buf: ""
        stdout: SplitParser {
            splitMarker: ""
            onRead: chunk => { smartProc._buf += chunk; }
        }
        onExited: (code, status) => {
            const cb = root._smartCb;
            const seq = smartProc._seq;
            const raw = smartProc._buf;
            root._smartCb = null;
            smartProc._buf = "";
            if (root._pendingSmart) {
                const next = root._pendingSmart;
                root._pendingSmart = null;
                root._startSmartReq(next);
                return;
            }
            if (seq !== root._smartSeq || !cb)
                return;
            let parsed = { ok: false, items: [] };
            try { parsed = JSON.parse(raw); } catch (e) {}
            try { cb(parsed); } catch (e) {}
        }
    }

    property var _spaceLensCbs: []
    property string _spaceLensMount: ""

    function scanSpaceLens(mountPath: string, force: bool, cb): void {
        const mp = String(mountPath || "/");
        if (spaceLensProc.running && root._spaceLensMount === mp && !force) {
            if (cb)
                root._spaceLensCbs.push(cb);
            return;
        }
        const req = {
            seq: ++root._spaceLensSeq,
            mountPath: mp,
            force: !!force,
            cb: cb
        };
        if (spaceLensProc.running) {
            root._pendingSpaceLens = req;
            spaceLensProc.running = false;
            return;
        }
        root._startSpaceLensReq(req);
    }

    function _startSpaceLensReq(req): void {
        root._spaceLensCbs = req.cb ? [req.cb] : [];
        root._spaceLensMount = req.mountPath;
        spaceLensProc._seq = req.seq;
        spaceLensProc._buf = "";
        const cmd = ["python3", root.spaceLensScriptPath, req.mountPath];
        if (req.force)
            cmd.push("--force");
        spaceLensProc.command = cmd;
        spaceLensProc.running = true;
    }

    Process {
        id: spaceLensProc
        property int _seq: 0
        property string _buf: ""
        stdout: SplitParser {
            splitMarker: ""
            onRead: chunk => { spaceLensProc._buf += chunk; }
        }
        onExited: (code, status) => {
            const cbs = root._spaceLensCbs.slice();
            const seq = spaceLensProc._seq;
            const raw = spaceLensProc._buf;
            root._spaceLensCbs = [];
            root._spaceLensMount = "";
            spaceLensProc._buf = "";
            if (root._pendingSpaceLens) {
                const next = root._pendingSpaceLens;
                root._pendingSpaceLens = null;
                root._startSpaceLensReq(next);
                return;
            }
            if (seq !== root._spaceLensSeq || cbs.length === 0)
                return;
            let parsed = { ok: false };
            try { parsed = JSON.parse(raw); } catch (e) {}
            for (let i = 0; i < cbs.length; i++) {
                try { cbs[i](parsed); } catch (e) {}
            }
        }
    }

    // ── Space in one folder (status pill → space page) ──────────────────
    // Its own process so opening a folder's space page never kills a drive
    // scan running in Space Lens. Latest request wins.
    property var _folderSpaceCb: null
    property var _pendingFolderSpace: null

    function scanFolderSpace(path: string, force: bool, cb): void {
        const req = { path: String(path), force: !!force, cb: cb };
        if (folderSpaceProc.running) {
            root._pendingFolderSpace = req;
            folderSpaceProc.running = false;
            return;
        }
        root._startFolderSpace(req);
    }

    function cancelFolderSpace(): void {
        root._pendingFolderSpace = null;
        root._folderSpaceCb = null;
        folderSpaceProc.running = false;
    }

    function _startFolderSpace(req): void {
        root._folderSpaceCb = req.cb;
        folderSpaceProc._buf = "";
        const cmd = ["python3", root.spaceLensScriptPath, req.path, "--tree-only"];
        if (req.force)
            cmd.push("--force");
        folderSpaceProc.command = cmd;
        folderSpaceProc.running = true;
    }

    Process {
        id: folderSpaceProc
        property string _buf: ""
        stdout: SplitParser {
            splitMarker: ""
            onRead: chunk => { folderSpaceProc._buf += chunk; }
        }
        onExited: (code, status) => {
            const cb = root._folderSpaceCb;
            const raw = folderSpaceProc._buf;
            root._folderSpaceCb = null;
            folderSpaceProc._buf = "";
            if (root._pendingFolderSpace) {
                const next = root._pendingFolderSpace;
                root._pendingFolderSpace = null;
                root._startFolderSpace(next);
                return;
            }
            if (!cb)
                return;
            let parsed = { ok: false, error: `Space scan failed (exit ${code})` };
            try { parsed = JSON.parse(raw); } catch (e) {}
            cb(parsed);
        }
    }

    Timer {
        id: deferredStartupTimer
        interval: 250
        repeat: false
        running: false
        onTriggered: {
            root.loadIiLinkPhones(false);
            mountMonitorProc.running = true;
        }
    }

    Timer {
        id: deferredHelperCheckTimer
        interval: 2500
        repeat: false
        running: false
        onTriggered: {
            if (!root.helperChecked)
                root.checkHelper();
        }
    }

    Component.onCompleted: {
        deferredStartupTimer.start();
        deferredHelperCheckTimer.start();
    }

    Component.onDestruction: {
        mountMonitorProc.running = false;
        searchProc.running = false;
        smartProc.running = false;
        spaceLensProc.running = false;
    }
}
