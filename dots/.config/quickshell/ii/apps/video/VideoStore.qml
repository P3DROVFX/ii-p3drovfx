pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services
import "logic/VideoSettings.js" as Settings
import "logic/VideoHistory.js" as History
import "logic/VideoUtils.js" as Utils

Singleton {
    id: root

    property string view: "home"
    property string page: "home"
    property string sheet: ""
    property bool pip: false
    property bool fullscreen: false

    property var current: null
    property int openSerial: 0
    property bool autoPlayPending: false
    property double startAtPending: 0

    property var currentToast: null

    property var settings: ({})
    property int settingsRev: 0
    property bool _settingsDirty: false
    property bool _settingsLoaded: false

    property var _history: null
    property bool _historyLoaded: false
    property bool _historyDirty: false
    property double _lastHistoryWriteMs: 0
    property int historyRev: 0
    property var _pendingExpand: null

    readonly property string settingsPath: `${Directories.appsState}/video.json`
    readonly property string historyPath: `${Directories.appsState}/video-history.json`
    readonly property string playlistsDir: `${Directories.appsState}/video-playlists`
    readonly property string libraryScriptPath: `${Directories.scriptPath}/video/library.py`

    readonly property var defaults: Settings.DEFAULTS

    function opt(key: string): var {
        const _ = root.settingsRev;
        return Settings.getOpt(root.settings, key);
    }

    function set(key: string, value: var): void {
        if (!Settings.hasKey(key))
            return;
        root.settings = Settings.setOpt(root.settings, key, value);
        root.settingsRev = root.settingsRev + 1;
        root._settingsDirty = true;
        settingsSaveTimer.restart();
    }

    function toast(text: string, icon: string, actionLabel: string, action: var): void {
        root.currentToast = {
            text: String(text || ""),
            icon: String(icon || ""),
            actionLabel: String(actionLabel || ""),
            action: (typeof action === "function") ? action : null
        };
        toastTimer.interval = actionLabel ? 5500 : 3200;
        toastTimer.restart();
    }

    function dismissToast(): void {
        toastTimer.stop();
        root.currentToast = null;
    }

    function triggerToastAction(): void {
        const t = root.currentToast;
        const fn = t ? t.action : null;
        root.dismissToast();
        if (typeof fn === "function")
            fn();
    }

    function isUrl(path: string): bool {
        return Utils.isUrl(path);
    }

    function publicUrl(url: string): string {
        return Utils.publicUrl(url);
    }

    function _canStorePath(path: string): bool {
        if (!path)
            return false;
        if (root.opt("privateMode"))
            return false;
        if (Utils.hasCredentialsOrTokens(path))
            return false;
        // A remote URL whose query/userinfo/fragment was stripped cannot be played again.
        if (Utils.isUrl(path) && Utils.publicUrl(path) !== path)
            return false;
        return true;
    }

    function _makeEntry(raw: var): var {
        let rawPath = "";
        let explicitTitle = "";
        let explicitDur = 0;
        if (raw && typeof raw === "object" && raw.path !== undefined) {
            rawPath = String(raw.path || "");
            explicitTitle = raw.title ? String(raw.title) : "";
            explicitDur = Math.max(0, Number(raw.dur || 0));
        } else {
            rawPath = String(raw || "");
        }
        const p = Utils.normalizePath(rawPath);
        if (!p)
            return null;
        const isRemote = Utils.isUrl(p);
        return {
            path: p,
            title: explicitTitle || Utils.titleFromPath(p),
            folder: isRemote ? "" : Utils.folderFromPath(p),
            dur: explicitDur
        };
    }

    function _setCurrent(entry: var, wantPlay: bool, wantFullscreen: var): void {
        if (!entry || !entry.path)
            return;
        const resumeMode = root.opt("resume");
        const startPos = (resumeMode === "always") ? root.resumePosition(entry.path) : 0;
        root.current = {
            path: entry.path,
            title: entry.title || Utils.titleFromPath(entry.path),
            folder: Utils.isUrl(entry.path) ? "" : Utils.folderFromPath(entry.path)
        };
        root.startAtPending = startPos;
        root.autoPlayPending = (wantPlay !== undefined) ? Boolean(wantPlay) : true;
        root.openSerial = root.openSerial + 1;
        root.sheet = "";
        root.view = "player";
        if (wantFullscreen !== undefined && wantFullscreen !== null)
            root.fullscreen = Boolean(wantFullscreen);
        else if (root.opt("openFullscreen"))
            root.fullscreen = true;
    }

    function _looksLikeDirOrUnknown(path: string): bool {
        if (!path || Utils.isUrl(path))
            return false;
        if (path.endsWith("/"))
            return true;
        const slash = path.lastIndexOf("/");
        const base = slash >= 0 ? path.slice(slash + 1) : path;
        const dot = base.lastIndexOf(".");
        if (dot <= 0)
            return true;
        const ext = base.slice(dot).toLowerCase();
        const known = {
            ".mp4": true, ".mkv": true, ".webm": true, ".mov": true, ".avi": true,
            ".m4v": true, ".flv": true, ".wmv": true, ".ts": true, ".m2ts": true,
            ".mts": true, ".mpg": true, ".mpeg": true, ".ogv": true, ".3gp": true,
            ".3g2": true, ".divx": true, ".vob": true, ".asf": true, ".rm": true,
            ".rmvb": true, ".f4v": true, ".mxf": true, ".mp3": true, ".flac": true,
            ".wav": true, ".ogg": true, ".opus": true, ".m4a": true, ".aac": true
        };
        return !known[ext];
    }

    function open(paths: var, opts: var): void {
        const options = opts || {};
        const arr = Utils.toArray(paths);
        const entries = [];
        let needsExpand = Boolean(options.expand);
        for (let i = 0; i < arr.length; i++) {
            const e = root._makeEntry(arr[i]);
            if (e) {
                entries.push(e);
                if (!needsExpand && !options.skipExpand && root._looksLikeDirOrUnknown(e.path))
                    needsExpand = true;
            }
        }
        if (entries.length === 0)
            return;

        if (needsExpand && !options.skipExpand) {
            const rawPaths = [];
            for (let i = 0; i < entries.length; i++)
                rawPaths.push(entries[i].path);
            root._pendingExpand = {
                paths: rawPaths,
                options: {
                    enqueue: Boolean(options.enqueue),
                    play: options.play !== false,
                    fullscreen: options.fullscreen,
                    skipExpand: true
                }
            };
            if (expandProc.running)
                expandProc.running = false;
            const args = ["python3", root.libraryScriptPath, "expand", "--max-items", "500"].concat(rawPaths);
            expandProc.command = args;
            expandProc.running = true;
            return;
        }

        if (options.enqueue) {
            VideoQueue.append(entries);
            if (!root.current && options.play !== false) {
                const startIdx = Math.max(0, VideoQueue.items.length - entries.length);
                VideoQueue.jump(startIdx);
                root._setCurrent(VideoQueue.items[startIdx], options.play !== false, options.fullscreen);
            }
            return;
        }

        if (root.current)
            root.flush();

        VideoQueue.setItems(entries, 0);
        root._setCurrent(entries[0], options.play !== false, options.fullscreen);

        if (entries.length === 1 && !Utils.isUrl(entries[0].path) && root.opt("siblings")) {
            const targetPath = entries[0].path;
            Qt.callLater(function () {
                if (root.current && root.current.path === targetPath)
                    VideoQueue.loadSiblings(targetPath);
            });
        }
    }

    function switchToQueueItem(index: int): void {
        if (index < 0 || index >= VideoQueue.items.length)
            return;
        if (root.current)
            root.flush();
        VideoQueue.jump(index);
        root._setCurrent(VideoQueue.items[index], true, null);
    }

    function closePlayer(): void {
        root.flush();
        root.current = null;
        root.startAtPending = 0;
        root.autoPlayPending = false;
        root.pip = false;
        root.fullscreen = false;
        root.sheet = "";
        root.view = "home";
    }

    function takeOpenRequest(filePath: string, enqueue: bool): void {
        const f = String(filePath || "").trim();
        const runtimeDir = Quickshell.env("XDG_RUNTIME_DIR") || "";
        const cacheDir = Quickshell.env("XDG_CACHE_HOME") || ((Quickshell.env("HOME") || "") + "/.cache");
        if (!Utils.isSafeOpenRequestPath(f, runtimeDir, cacheDir))
            return;
        openReqFile.path = f;
        const raw = openReqFile.text();
        openReqFile.path = "";
        Quickshell.execDetached(["rm", "-f", "--", f]);
        if (!raw)
            return;
        const parts = raw.split("\0").filter(function (s) { return s.length > 0; });
        if (parts.length > 0)
            root.open(parts, { enqueue: Boolean(enqueue), play: true });
    }

    function _loadHistory(): void {
        if (root._historyLoaded)
            return;
        root._historyLoaded = true;
        historyFile.path = root.historyPath;
        const raw = historyFile.text();
        let parsed = null;
        if (raw && raw.trim().length > 0) {
            try {
                parsed = JSON.parse(raw);
            } catch (e) {
                parsed = null;
            }
        }
        root._history = History.normalizeStore(parsed);
        root.historyRev = root.historyRev + 1;
    }

    function _ensureHistory(): void {
        if (root._historyLoaded && root._history)
            return;
        // Initialize synchronously without bumping historyRev so read-only bindings never loop.
        root._historyLoaded = true;
        historyFile.path = root.historyPath;
        const raw = historyFile.text();
        let parsed = null;
        if (raw && raw.trim().length > 0) {
            try {
                parsed = JSON.parse(raw);
            } catch (e) {
                parsed = null;
            }
        }
        root._history = History.normalizeStore(parsed);
    }

    function _scheduleHistoryWrite(immediate: bool): void {
        if (!root._historyLoaded || !root._history)
            return;
        root._historyDirty = true;
        if (immediate) {
            historySaveTimer.stop();
            root._writeHistoryNow();
            return;
        }
        const elapsed = Date.now() - root._lastHistoryWriteMs;
        if (elapsed >= 10000) {
            historySaveTimer.stop();
            root._writeHistoryNow();
        } else if (!historySaveTimer.running) {
            historySaveTimer.interval = Math.max(250, 10000 - elapsed);
            historySaveTimer.start();
        }
    }

    function _writeSettingsNow(): void {
        if (!root._settingsDirty)
            return;
        root._settingsDirty = false;
        const payload = JSON.stringify(root.settings, null, 2) + "\n";
        settingsFile.setText(payload);
        settingsFile.waitForJob();
    }

    function _writeHistoryNow(): void {
        if (!root._historyDirty || !root._history)
            return;
        root._historyDirty = false;
        root._lastHistoryWriteMs = Date.now();
        if (!historyFile.path)
            historyFile.path = root.historyPath;
        const payload = JSON.stringify(root._history) + "\n";
        historyFile.setText(payload);
        historyFile.waitForJob();
    }

    function flush(): void {
        if (settingsSaveTimer.running)
            settingsSaveTimer.stop();
        if (historySaveTimer.running)
            historySaveTimer.stop();
        root._writeSettingsNow();
        root._writeHistoryNow();
    }

    function resumePosition(path: string): real {
        root._ensureHistory();
        return History.resumePosition(root._history, Utils.normalizePath(path));
    }

    function isWatched(path: string): bool {
        root._ensureHistory();
        return History.isWatched(root._history, Utils.normalizePath(path));
    }

    function setWatched(path: string, watched: bool): void {
        const p = Utils.normalizePath(path);
        if (!root._canStorePath(p))
            return;
        root._ensureHistory();
        History.setWatched(root._history, p, watched, Utils.titleFromPath(p), Date.now());
        root.historyRev = root.historyRev + 1;
        root._scheduleHistoryWrite(true);
    }

    function progress(path: string): real {
        root._ensureHistory();
        return History.progress(root._history, Utils.normalizePath(path));
    }

    function saveProgress(path: string, pos: real, dur: real, title: string): void {
        const p = Utils.normalizePath(path);
        if (!root._canStorePath(p))
            return;
        root._ensureHistory();
        const t = title || Utils.titleFromPath(p);
        History.recordProgress(root._history, p, pos, dur, t, Date.now());
        root.historyRev = root.historyRev + 1;
        root._scheduleHistoryWrite(false);
    }

    function continueWatching(n: int): var {
        root._ensureHistory();
        return History.continueWatching(root._history, n);
    }

    function recent(n: int): var {
        root._ensureHistory();
        return History.recent(root._history, n);
    }

    function forget(path: string): void {
        root._ensureHistory();
        const p = Utils.normalizePath(path);
        if (History.forget(root._history, p)) {
            root.historyRev = root.historyRev + 1;
            root._scheduleHistoryWrite(true);
        }
    }

    function clearHistory(): void {
        root._ensureHistory();
        History.clearStore(root._history);
        root.historyRev = root.historyRev + 1;
        root._scheduleHistoryWrite(true);
    }

    function toggleFavorite(path: string): bool {
        const p = Utils.normalizePath(path);
        if (!root._canStorePath(p))
            return false;
        root._ensureHistory();
        const added = History.toggleFavorite(root._history, p);
        root.historyRev = root.historyRev + 1;
        root._scheduleHistoryWrite(true);
        return added;
    }

    function isFavorite(path: string): bool {
        root._ensureHistory();
        const p = Utils.normalizePath(path);
        return History.isFavorite(root._history, p);
    }

    function favorites(): var {
        root._ensureHistory();
        return root._history.favorites;
    }

    function markMissing(path: string, isMissing: bool): void {
        const p = Utils.normalizePath(path);
        if (!p)
            return;
        root._ensureHistory();
        if (isMissing)
            root._history.missing[p] = true;
        else
            delete root._history.missing[p];
        root.historyRev = root.historyRev + 1;
        root._scheduleHistoryWrite(true);
    }

    function isMissing(path: string): bool {
        root._ensureHistory();
        const p = Utils.normalizePath(path);
        return !!(root._history.missing && root._history.missing[p]);
    }

    function filePrefs(path: string): var {
        root._ensureHistory();
        const p = Utils.normalizePath(path);
        const key = Utils.isUrl(p) ? Utils.publicUrl(p) : p;
        return (root._history.prefs && root._history.prefs[key]) ? root._history.prefs[key] : null;
    }

    function setFilePrefs(path: string, patch: var): void {
        const p = Utils.normalizePath(path);
        if (!root._canStorePath(p) || !patch || typeof patch !== "object")
            return;
        root._ensureHistory();
        const key = Utils.isUrl(p) ? Utils.publicUrl(p) : p;
        const prev = root._history.prefs[key] ? Object.assign({}, root._history.prefs[key]) : {};
        Object.assign(prev, patch);
        root._history.prefs[key] = prev;
        root.historyRev = root.historyRev + 1;
        root._scheduleHistoryWrite(true);
    }

    function _loadSettings(): void {
        if (root._settingsLoaded)
            return;
        root._settingsLoaded = true;
        const raw = settingsFile.text();
        let parsed = null;
        if (raw && raw.trim().length > 0) {
            try {
                parsed = JSON.parse(raw);
            } catch (e) {
                parsed = null;
            }
        }
        const out = Settings.diffFromDefaults(parsed);
        // "Autoplay next" was a second setting for the same thing until the two became atEnd.
        const migrated = Boolean(parsed && parsed.autoplayNext !== undefined);
        if (migrated && parsed.autoplayNext === false && parsed.atEnd === undefined)
            out.atEnd = "stop";
        root.settings = out;
        root.settingsRev = root.settingsRev + 1;
        if (migrated) {
            root._settingsDirty = true;
            settingsSaveTimer.restart();
        }
    }

    Component.onCompleted: {
        root._loadSettings();
        root._loadHistory();
    }

    Component.onDestruction: {
        root.flush();
    }

    FileView {
        id: settingsFile
        path: root.settingsPath
        printErrors: false
        atomicWrites: true
        blockLoading: true
        blockWrites: true
    }

    FileView {
        id: historyFile
        path: ""
        printErrors: false
        atomicWrites: true
        blockLoading: true
        blockWrites: true
    }

    FileView {
        id: openReqFile
        path: ""
        printErrors: false
        blockLoading: true
    }

    Timer {
        id: settingsSaveTimer
        interval: 400
        repeat: false
        onTriggered: root._writeSettingsNow()
    }

    Timer {
        id: historySaveTimer
        interval: 10000
        repeat: false
        onTriggered: root._writeHistoryNow()
    }

    Timer {
        id: toastTimer
        interval: 3200
        repeat: false
        onTriggered: root.currentToast = null
    }

    Process {
        id: expandProc
        stdout: StdioCollector {
            onStreamFinished: {
                const req = root._pendingExpand;
                root._pendingExpand = null;
                if (!req)
                    return;
                const raw = String(this.text || "").trim();
                let data = null;
                try {
                    data = raw ? JSON.parse(raw) : null;
                } catch (e) {
                    data = null;
                }
                const items = (data && Array.isArray(data.items)) ? data.items : [];
                if (items.length === 0) {
                    const msg = (data && data.hadDirs)
                        ? Translation.tr("No videos found in this folder")
                        : Translation.tr("No playable videos found");
                    root.toast(msg, "folder_off", "", null);
                    return;
                }
                root.open(items, req.options);
            }
        }
        onExited: code => {
            if (code !== 0 && root._pendingExpand) {
                root._pendingExpand = null;
                root.toast(Translation.tr("No videos found in this folder"), "folder_off", "", null);
            }
        }
    }
}
