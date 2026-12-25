pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import "logic/VideoUtils.js" as Utils
import "logic/VideoFolders.js" as Folders

Singleton {
    id: root

    property int active: 0
    property var items: []
    property var folders: []
    property bool loading: false
    property bool truncated: false
    property int totalCount: 0
    property string query: ""
    property string filter: "all"
    property string sort: "recent"
    property string currentFolder: ""
    property var subfolders: []
    property var folderVideos: []
    property var breadcrumbs: []
    property var results: []
    property int metaRev: 0

    signal cacheChanged()

    property var _thumbs: ({})
    property var _meta: ({})
    property var _folderMtimes: ({})
    property var _thumbQueue: []
    property var _thumbInFlight: ({})
    property var _folderScroll: ({})
    property bool _scannedOnce: false
    property bool _thumbsMadeThisSession: false
    property bool _prunedThisSession: false

    function enter(): void {
        root.active = root.active + 1;
        if (root.active === 1) {
            root.sort = VideoStore.opt("sort");
            root._thumbsMadeThisSession = false;
            root._prunedThisSession = false;
            root.scan(false);
        }
    }

    function leave(): void {
        root.active = Math.max(0, root.active - 1);
        if (root.active === 0)
            root.cancelAllThumbs();
    }

    function scan(force: bool): void {
        if (root.active <= 0 || scanProc.running)
            return;
        root.loading = true;
        const userFolders = VideoStore.opt("folders") || [];
        const args = ["python3", VideoStore.libraryScriptPath, "scan", "--max-items", "5000"];
        if (userFolders.length > 0)
            args.push("--folders-json", JSON.stringify(userFolders));
        if (!force && root._scannedOnce && Object.keys(root._folderMtimes).length > 0)
            args.push("--check-mtimes", JSON.stringify(root._folderMtimes));
        scanProc.command = args;
        scanProc.running = true;
    }

    function openFolder(path: string): void {
        const norm = Folders.normalizeDir(path);
        if (!norm) {
            root.currentFolder = "";
            root.filter = "all";
            return;
        }
        root.currentFolder = norm;
        const rootMatch = Folders.outermostRoot(norm, root.folders);
        root.filter = rootMatch || norm;
        root._recomputeResults();
    }

    function goUpFolder(): bool {
        if (!root.currentFolder)
            return false;
        const up = Folders.parentFolder(root.currentFolder, root.folders);
        if (up) {
            root.currentFolder = up;
            root._recomputeResults();
        } else {
            root.currentFolder = "";
            root.filter = "all";
        }
        return true;
    }

    function saveScroll(folderKey: string, y: real): void {
        const k = Folders.normalizeDir(folderKey) || "__all__";
        root._folderScroll[k] = Math.max(0, Number(y) || 0);
    }

    function savedScroll(folderKey: string): real {
        const k = Folders.normalizeDir(folderKey) || "__all__";
        return Number(root._folderScroll[k] || 0);
    }

    function _recomputeResults(): void {
        const src = root.items;
        const q = Utils.normText(String(root.query || "").trim());
        const words = q ? q.split(/\s+/).filter(Boolean) : [];
        const f = root.filter || "all";

        // Folder browsing mode derives direct subfolders + direct videos in one pass.
        if (root.currentFolder) {
            const view = Folders.browseFolder(src, root.currentFolder, {
                query: root.query,
                sort: root.sort
            });
            root.subfolders = view.subfolders;
            root.folderVideos = view.videos;
            root.breadcrumbs = Folders.breadcrumbs(root.currentFolder, root.folders);
            root.results = view.videos;
            return;
        }

        root.subfolders = [];
        root.folderVideos = [];
        root.breadcrumbs = [];

        const needHistory = (f === "unwatched" || f === "watching" || f === "favorites");
        if (needHistory)
            VideoStore._ensureHistory();

        const out = [];
        for (let i = 0; i < src.length; i++) {
            const it = src[i];
            if (f === "favorites") {
                if (!VideoStore.isFavorite(it.path))
                    continue;
            } else if (f === "watching") {
                if (VideoStore.resumePosition(it.path) <= 0)
                    continue;
            } else if (f === "unwatched") {
                if (VideoStore.isWatched(it.path) || VideoStore.resumePosition(it.path) > 0)
                    continue;
            } else if (f !== "all") {
                if (!Folders.isInside(it.folder, f))
                    continue;
            }

            if (words.length > 0) {
                const hay = Utils.normText((it.title || "") + " " + (it.folder || ""));
                let ok = true;
                for (let w = 0; w < words.length; w++) {
                    if (hay.indexOf(words[w]) < 0) {
                        ok = false;
                        break;
                    }
                }
                if (!ok)
                    continue;
            }
            out.push(it);
        }

        const sortKey = root.sort || "recent";
        out.sort(function (a, b) {
            if (sortKey === "name")
                return Utils.naturalCompare(a.title, b.title);
            if (sortKey === "duration")
                return (b.dur || 0) - (a.dur || 0) || Utils.naturalCompare(a.title, b.title);
            if (sortKey === "size")
                return (b.size || 0) - (a.size || 0) || Utils.naturalCompare(a.title, b.title);
            if (sortKey === "folder")
                return Utils.naturalCompare(a.folder, b.folder) || Utils.naturalCompare(a.title, b.title);
            return (b.mtime || 0) - (a.mtime || 0);
        });
        root.results = out;
    }

    onQueryChanged: root._recomputeResults()
    onFilterChanged: {
        if (root.filter === "all" || root.filter === "unwatched" || root.filter === "watching" || root.filter === "favorites") {
            if (root.currentFolder)
                root.currentFolder = "";
        }
        root._recomputeResults();
    }
    onSortChanged: root._recomputeResults()

    Connections {
        target: VideoStore
        function onHistoryRevChanged() {
            if (root.active > 0 && (root.filter === "unwatched" || root.filter === "watching" || root.filter === "favorites"))
                root._recomputeResults();
        }
    }

    function thumb(path: string): string {
        const _ = root.metaRev;
        return root._thumbs[path] || "";
    }

    function meta(path: string): var {
        const _ = root.metaRev;
        return root._meta[path] || null;
    }

    function requestThumb(path: string): void {
        if (!path || Utils.isUrl(path))
            return;
        if (root._thumbs[path] || root._thumbInFlight[path])
            return;
        if (root._thumbQueue.indexOf(path) >= 0)
            return;
        root._thumbQueue.push(path);
        root._pumpThumbs();
    }

    function cancelThumb(path: string): void {
        const idx = root._thumbQueue.indexOf(path);
        if (idx >= 0)
            root._thumbQueue.splice(idx, 1);
    }

    function cancelAllThumbs(): void {
        root._thumbQueue = [];
        root._thumbInFlight = {};
        if (thumbProc.running)
            thumbProc.running = false;
    }

    function _pumpThumbs(): void {
        if (thumbProc.running || root._thumbQueue.length === 0)
            return;
        const batch = root._thumbQueue.splice(0, 8);
        for (let i = 0; i < batch.length; i++)
            root._thumbInFlight[batch[i]] = true;
        thumbProc.pendingBatch = batch;
        thumbProc.command = ["python3", VideoStore.libraryScriptPath, "thumbs"];
        thumbProc.running = true;
    }

    function pruneCache(ifOlderThanDay: bool): void {
        if (pruneProc.running)
            return;
        const mb = Number(VideoStore.opt("thumbCacheMB") || 200);
        const args = ["python3", VideoStore.libraryScriptPath, "prune", "--max-mb", String(mb)];
        if (ifOlderThanDay)
            args.push("--if-older-than-sec", "86400");
        pruneProc.command = args;
        pruneProc.running = true;
    }

    function clearCache(): void {
        if (pruneProc.running)
            return;
        pruneProc.command = ["python3", VideoStore.libraryScriptPath, "prune", "--max-mb", "0"];
        pruneProc.running = true;
    }

    function release(): void {
        root.cancelAllThumbs();
        if (scanProc.running)
            scanProc.running = false;
        root.items = [];
        root.results = [];
        root.subfolders = [];
        root.folderVideos = [];
        root.breadcrumbs = [];
        root.truncated = false;
        root.totalCount = 0;
        root._thumbs = ({});
        root._meta = ({});
        root._folderMtimes = ({});
        root._scannedOnce = false;
        root.loading = false;
        root.metaRev = root.metaRev + 1;
    }

    Process {
        id: scanProc
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = String(this.text || "").trim();
                if (!raw) {
                    root.loading = false;
                    return;
                }
                try {
                    const data = JSON.parse(raw);
                    if (data.unchanged) {
                        root.loading = false;
                        return;
                    }
                    const list = Array.isArray(data.items) ? data.items : [];
                    root.items = list;
                    root.folders = Array.isArray(data.folders) ? data.folders : [];
                    root.truncated = Boolean(data.truncated);
                    root.totalCount = Number(data.totalCount || list.length);
                    if (data.folderMtimes && typeof data.folderMtimes === "object")
                        root._folderMtimes = data.folderMtimes;
                    const tm = ({});
                    const mm = ({});
                    for (let i = 0; i < list.length; i++) {
                        const it = list[i];
                        if (it.thumb)
                            tm[it.path] = it.thumb;
                        if (it.dur > 0 || it.w > 0 || it.h > 0)
                            mm[it.path] = { dur: it.dur || 0, w: it.w || 0, h: it.h || 0 };
                    }
                    root._thumbs = tm;
                    root._meta = mm;
                    root._scannedOnce = true;
                    root.metaRev = root.metaRev + 1;
                    root._recomputeResults();
                } catch (e) {}
                root.loading = false;
            }
        }
        onExited: code => {
            if (code !== 0)
                root.loading = false;
        }
    }

    // One-shot worker for visible thumbnails; exits as soon as stdin closes.
    Process {
        id: thumbProc
        property var pendingBatch: []
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => {
                const s = String(line || "").trim();
                if (!s)
                    return;
                try {
                    const r = JSON.parse(s);
                    if (r.path) {
                        delete root._thumbInFlight[r.path];
                        if (r.thumb) {
                            root._thumbs[r.path] = r.thumb;
                            root._thumbsMadeThisSession = true;
                        }
                        if (r.dur > 0 || r.w > 0 || r.h > 0)
                            root._meta[r.path] = { dur: r.dur || 0, w: r.w || 0, h: r.h || 0 };
                        root.metaRev = root.metaRev + 1;
                    }
                } catch (e) {}
            }
        }
        onStarted: {
            const payload = pendingBatch.join("\0") + "\0";
            write(payload);
            stdinEnabled = false;
        }
        onExited: {
            for (let i = 0; i < pendingBatch.length; i++)
                delete root._thumbInFlight[pendingBatch[i]];
            pendingBatch = [];
            stdinEnabled = true;
            if (root._thumbQueue.length > 0 && root.active > 0) {
                root._pumpThumbs();
            } else if (root._thumbsMadeThisSession && !root._prunedThisSession) {
                root._prunedThisSession = true;
                root.pruneCache(true);
            }
        }
    }

    Process {
        id: pruneProc
        onExited: root.cacheChanged()
    }
}
