pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."
import "../FileManagerFormat.js" as Fmt

/**
 * Virtualized FolderView matching Expressive File Manager's FolderView.tsx.
 *
 * Uses GridView / ListView (never Repeater for directory entries), quantized
 * thumbnail buckets via M3ESplitTrackSlider, dynamic M3EChip type filters,
 * floating selection toolbar, hover-expanding FAB, and real FileManagerService ops.
 */
FocusScope {
    id: root

    required property var store
    required property var menuHost
    property Item dragSurface: null
    property int paneIndex: 0
    property bool active: true
    property bool split: false
    property int otherIndex: -1

    signal trashMutated()

    // ── Drag-and-drop & Rubber-band Marquee state (Phase 5) ─────────────
    property string overFolderPath: ""
    property bool paneDropOver: false
    property bool marqueePressed: false
    property bool marqueeActive: false
    property real marqueeStartX: 0
    property real marqueeStartY: 0
    property real marqueeX: 0
    property real marqueeY: 0
    property real marqueeW: 0
    property real marqueeH: 0
    property var _marqueeBaseSel: []

    // ── Phase 15: Live inotify watch, EACCES state & Type-Ahead jump ────
    property string loadError: ""
    readonly property bool isPermissionDenied: /permission denied|eacces/i.test(loadError)
    property string typeAheadQuery: ""

    Timer {
        id: typeAheadClearTimer
        interval: 1200
        repeat: false
        onTriggered: root.typeAheadQuery = ""
    }

    // positionViewAtIndex ignores bottomMargin, which would leave the item under the SelectionBar.
    function _revealIndex(i: int): void {
        const grid = root.viewMode === "grid";
        const view = grid ? fileGrid : fileList;
        view.positionViewAtIndex(i, grid ? GridView.Contain : ListView.Contain);
        const item = view.itemAtIndex(i);
        if (!item)
            return;
        const overflow = item.y + item.height - (view.contentY + view.height - view.bottomMargin);
        if (overflow > 0)
            view.contentY += overflow;
    }

    function _jumpTypeAhead(ch: string): void {
        root.typeAheadQuery = root.typeAheadQuery + ch;
        typeAheadClearTimer.restart();
        const q = root.typeAheadQuery.toLowerCase();
        const list = root.visibleItems ?? [];
        for (let i = 0; i < list.length; i++) {
            const nm = String(list[i]?.name ?? "").toLowerCase();
            if (nm.startsWith(q)) {
                root.store.setSel([String(list[i].path)], String(list[i].path), root.paneIndex);
                root._revealIndex(i);
                return;
            }
        }
    }

    // One lightweight inotify watch for the currently visible real folder or Trash (0 idle watches when closed/virtual).
    readonly property string _watchTarget: root.visible
        ? (root.isTrash ? "trash" : ((root.canWrite && root.loc.startsWith("/")) ? root.loc : ""))
        : ""
    property bool _watchReloadPending: false
    property bool _watchFellBack: false

    function _stopWatcher(): void {
        watchRestartTimer.stop();
        if (dirWatchProc.running) {
            try { dirWatchProc.write("stop\n"); } catch (e) {}
            dirWatchProc.running = false;
        }
    }

    on_WatchTargetChanged: {
        root._watchReloadPending = false;
        root._watchFellBack = false;
        root._stopWatcher();
        if (root._watchTarget.length > 0)
            watchRestartTimer.restart();
    }
    Component.onDestruction: {
        root._stopWatcher();
        FileManagerService.cancelList(root);
        FileManagerService.cancelPendingThumbs();
        root.rawItems = [];
    }

    Timer {
        id: watchRestartTimer
        interval: 180
        repeat: false
        onTriggered: {
            if (root._watchTarget.length === 0 || dirWatchProc.running)
                return;
            const useCpp = FileManagerService.helperReady && !root._watchFellBack;
            dirWatchProc._usedCpp = useCpp;
            dirWatchProc._target = root._watchTarget;
            dirWatchProc.command = useCpp
                ? [FileManagerService.helperBinPath, "watch", "--path", root._watchTarget]
                : ["python3", "-u", FileManagerService.helperPyPath, "watch", "--path", root._watchTarget];
            dirWatchProc.running = true;
        }
    }

    Process {
        id: dirWatchProc
        property bool _usedCpp: false
        property string _target: ""
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => {
                if (!line || line.indexOf("\"changed\"") < 0)
                    return;
                if (root._watchTarget.length === 0 || dirWatchProc._target !== root._watchTarget)
                    return;
                if (root.isTrash)
                    root.trashMutated();
                if (root.loading)
                    root._watchReloadPending = true;
                else
                    root.reload(true);
            }
        }
        onExited: (exitCode, exitStatus) => {
            if (dirWatchProc._usedCpp && exitCode !== 0 && !root._watchFellBack
                    && root._watchTarget.length > 0 && dirWatchProc._target === root._watchTarget) {
                root._watchFellBack = true;
                watchRestartTimer.restart();
            }
        }
    }

    // ── Git badges ──────────────────────────────────────────────────────
    property var gitStates: ({})    // path → state
    property string _gitDir: ""
    property string _gitAsking: ""
    property bool _gitAgain: false
    readonly property string _gitTarget: root.isTrash || FileManagerService.isNetworkPath(root.loc) ? "" : root._watchTarget
    on_GitTargetChanged: root.refreshGit()

    function refreshGit(): void {
        const target = root._gitTarget;
        if (target.length > 0 && target === root._gitAsking) {
            root._gitAgain = true;
            return;
        }
        root._gitAsking = target;
        root._gitAgain = false;
        if (target.length === 0) {
            root.gitStates = {};
            root._gitDir = "";
            return;
        }
        FileManagerService.gitStatus(target, res => {
            // `root` is null when the page closed meanwhile.
            if (target !== root?._gitAsking)
                return;
            root._gitAsking = "";
            root.gitStates = res.states ?? {};
            root._gitDir = res.gitDir ?? "";
            if (root._gitAgain)
                root.refreshGit();
        });
    }

    // Staging writes the index; a commit, checkout or reset ends with a line in HEAD's log.
    FileView {
        path: root._gitDir.length > 0 ? `${root._gitDir}/index` : ""
        preload: false
        watchChanges: true
        onFileChanged: root.refreshGit()
    }
    FileView {
        path: root._gitDir.length > 0 ? `${root._gitDir}/logs/HEAD` : ""
        preload: false
        watchChanges: true
        onFileChanged: root.refreshGit()
    }

    readonly property var pane: {
        const t = root.store?.activeTab;
        if (!t || !t.panes || t.panes.length === 0)
            return null;
        return t.panes[Math.max(0, Math.min(root.paneIndex, t.panes.length - 1))];
    }
    readonly property string loc: {
        const p = root.pane;
        if (!p || !p.history || p.history.length === 0)
            return "home";
        return p.history[Math.max(0, Math.min(p.idx ?? 0, p.history.length - 1))] || "home";
    }
    readonly property bool isTrash: loc === "trash"
    readonly property bool isVirtual: root.store ? root.store.isVirtual(loc) : false
    readonly property bool canWrite: !isVirtual && loc.length > 0
    readonly property string viewMode: pane?.view ?? "grid"
    readonly property int tileSize: pane?.tile ?? 146
    readonly property string sortKey: loc === "recent" ? "date" : (pane?.sort ?? "name")
    readonly property int sortDir: pane?.dir ?? 1
    readonly property string activeFilter: pane?.filter ?? "all"
    readonly property string searchQuery: String(pane?.query ?? "").trim()
    readonly property string renamingPath: String(pane?.renaming ?? "")
    readonly property var selList: pane?.sel ?? []

    property var rawItems: []
    property var _dirItemsCache: []
    property string _dirItemsLoc: ""
    property string _dirItemsRev: ""
    property bool _dirItemsFinal: false     // the folder answered; not a kept or partial listing
    // `rev` of the folder listing in rawItems ("" while it holds anything else): the same
    // content arriving again leaves the model, and with it the tiles, alone.
    property string _shownRev: ""
    property bool _dirItemsHidden: false
    property var dirInfo: null
    property bool loading: false
    property int _loadToken: 0
    property bool showLoadingIndicator: false

    Timer {
        id: loadingDelayTimer
        interval: 120
        repeat: false
        onTriggered: {
            if (root.loading)
                root.showLoadingIndicator = true;
        }
    }

    onLoadingChanged: {
        if (root.loading) {
            loadingDelayTimer.restart();
        } else {
            loadingDelayTimer.stop();
            root.showLoadingIndicator = false;
            if (root._watchReloadPending) {
                root._watchReloadPending = false;
                if (root._watchTarget.length > 0)
                    root.reload(true);
            }
        }
    }

    readonly property var selMap: {
        const m = {};
        const list = root.selList ?? [];
        for (let i = 0; i < list.length; i++)
            m[list[i]] = true;
        return m;
    }

    readonly property var cutMap: {
        const m = {};
        const c = root.store?.clip;
        if (c && c.op === "cut" && Array.isArray(c.paths)) {
            for (let i = 0; i < c.paths.length; i++)
                m[c.paths[i]] = true;
        }
        return m;
    }

    readonly property var filterDefs: [
        { id: "all",    label: Translation.tr("All"),       icon: "apps" },
        { id: "folder", label: Translation.tr("Folders"),   icon: "folder" },
        { id: "image",  label: Translation.tr("Images"),    icon: "image" },
        { id: "video",  label: Translation.tr("Videos"),    icon: "movie" },
        { id: "audio",  label: Translation.tr("Audio"),     icon: "music_note" },
        { id: "docs",   label: Translation.tr("Documents"), icon: "description" },
        { id: "other",  label: Translation.tr("Other"),     icon: "category" }
    ]

    function matchesFilter(item, filterId: string): bool {
        if (filterId === "all")
            return true;
        const k = String(item?.kind ?? "text");
        if (filterId === "folder")
            return !!(item?.isDir || k === "folder");
        if (filterId === "image" || filterId === "video" || filterId === "audio")
            return k === filterId;
        if (filterId === "docs")
            return k === "pdf" || k === "doc" || k === "sheet" || k === "slides" || k === "text";
        return k === "code" || k === "archive" || k === "app" || k === "design" || k === "iso";
    }

    readonly property var presentFilters: {
        const out = [];
        const list = root.rawItems ?? [];
        for (let i = 0; i < root.filterDefs.length; i++) {
            const f = root.filterDefs[i];
            if (f.id === "all") {
                out.push({ id: f.id, label: f.label, icon: f.icon, count: list.length });
                continue;
            }
            let cnt = 0;
            for (let j = 0; j < list.length; j++) {
                if (root.matchesFilter(list[j], f.id))
                    cnt++;
            }
            if (cnt > 0)
                out.push({ id: f.id, label: f.label, icon: f.icon, count: cnt });
        }
        return out;
    }

    // Lower ranks win. Even a partial local match precedes an exact nested one.
    function searchRank(item, prefix: string, query: string): int {
        const name = String(item.name ?? "");
        const local = item.path === prefix + name;
        const lower = name.toLowerCase();
        const match = lower === query ? 0
            : (!item.isDir && lower.lastIndexOf(".") === query.length && lower.startsWith(query)) ? 1
            : lower.startsWith(query) ? 2 : 3;
        return (local ? 0 : 4) + match;
    }

    readonly property var visibleItems: {
        const list = root.rawItems ?? [];
        const filt = root.activeFilter;
        const filtered = [];
        for (let i = 0; i < list.length; i++) {
            if (root.matchesFilter(list[i], filt))
                filtered.push(list[i]);
        }
        const sk = root.sortKey;
        const sd = root.sortDir;
        const query = root.canWrite ? root.searchQuery.toLowerCase() : "";
        const prefix = root.loc.replace(/\/+$/, "") + "/";
        filtered.sort((a, b) => {
            if (query) {
                const rank = root.searchRank(a, prefix, query) - root.searchRank(b, prefix, query);
                if (rank) return rank;
            }
            const aDir = !!(a.isDir || a.kind === "folder");
            const bDir = !!(b.isDir || b.kind === "folder");
            if (sk !== "date" && aDir !== bDir)
                return aDir ? -1 : 1;
            let r = 0;
            if (sk === "name")
                r = String(a.name ?? "").localeCompare(String(b.name ?? ""), undefined, { numeric: true, sensitivity: "base" });
            else if (sk === "date")
                r = Number(b.mtime ?? 0) - Number(a.mtime ?? 0);
            else if (sk === "size")
                r = Number(b.size ?? 0) - Number(a.size ?? 0);
            else if (sk === "type")
                r = String(a.kind ?? "").localeCompare(String(b.kind ?? "")) || String(a.name ?? "").localeCompare(String(b.name ?? ""));
            return r * sd;
        });
        return filtered;
    }

    readonly property real totalBytes: {
        let sum = 0;
        const list = root.visibleItems ?? [];
        for (let i = 0; i < list.length; i++)
            sum += Number(list[i].size ?? 0);
        return sum;
    }

    readonly property real selectedBytes: {
        let sum = 0;
        const list = root.visibleItems ?? [];
        for (let i = 0; i < list.length; i++) {
            if (root.selMap[list[i].path])
                sum += Number(list[i].size ?? 0);
        }
        return sum;
    }

    // ── Real data loader ────────────────────────────────────────────────
    function _restoreScroll(savedY: real): void {
        Qt.callLater(() => {
            if (root.viewMode === "grid") {
                gridScroll.stop();
                const maxY = Math.max(0, fileGrid.contentHeight - fileGrid.height + fileGrid.bottomMargin);
                fileGrid.contentY = Math.max(0, Math.min(maxY, savedY));
            } else {
                listScroll.stop();
                const maxY = Math.max(0, fileList.contentHeight - fileList.height + fileList.bottomMargin);
                fileList.contentY = Math.max(0, Math.min(maxY, savedY));
            }
        });
    }

    function reload(preserveScroll): void {
        const keepScroll = !!preserveScroll;
        const savedY = keepScroll ? (root.viewMode === "grid" ? fileGrid.contentY : fileList.contentY) : 0;
        const token = ++root._loadToken;
        const target = root.loc;
        const q = root.searchQuery;
        const hidden = root.store?.showHidden ?? false;
        // Derive writability directly from `target`: inside `onLocChanged`, the
        // `root.canWrite` / `root.isVirtual` bindings may not have re-evaluated yet
        // (e.g. navigating Back from `trash` to a real folder would otherwise see
        // `canWrite === false` and leave the folder empty).
        const writable = target.length > 0 && !(root.store ? root.store.isVirtual(target) : false);
        const isSearch = q.length > 0 && writable;
        if (keepScroll)
            root.refreshGit();
        root.loadError = "";
        root.loading = true;
        if (!keepScroll || isSearch || !writable)
            root._shownRev = "";
        if (!keepScroll && !isSearch)
            root.rawItems = [];
        if (!keepScroll)
            FileManagerService.cancelPendingThumbs();
        if (isSearch || !writable)
            FileManagerService.cancelList(root);

        if (isSearch) {
            // The helper stops in filesystem order. Keep every local hit from large listings.
            const limit = Math.max(200, root.rawItems.length);
            FileManagerService.searchDir(target, q, hidden, limit, res => {
                if (token !== root._loadToken)
                    return;
                root.loading = false;
                root.rawItems = (res && res.ok && Array.isArray(res.items)) ? res.items : [];
                if (keepScroll) root._restoreScroll(savedY);
                FileManagerService.requestThumbs(root.rawItems);
                root._selectSearchResult();
                const toolbar = root._pendingSearchToolbar;
                root._pendingSearchToolbar = null;
                if (toolbar?.searchInputActiveFocus && root.active && root.visibleItems.length)
                    root.openSearchResult(toolbar);
            });
            return;
        }
        if (target === "trash") {
            FileManagerService.loadTrash(res => {
                if (token !== root._loadToken)
                    return;
                root.loading = false;
                root.dirInfo = null;
                root.rawItems = (res && res.ok && Array.isArray(res.items)) ? res.items : [];
                if (keepScroll) root._restoreScroll(savedY);
                FileManagerService.requestThumbs(root.rawItems);
            });
            return;
        }
        if (target === "recent") {
            FileManagerService.loadRecent(48, res => {
                if (token !== root._loadToken)
                    return;
                root.loading = false;
                root.dirInfo = null;
                root.rawItems = (res && res.ok && Array.isArray(res.items)) ? res.items : [];
                if (keepScroll) root._restoreScroll(savedY);
                FileManagerService.requestThumbs(root.rawItems);
            });
            return;
        }
        if (target === "starred") {
            root.loading = false;
            root.dirInfo = null;
            const paths = root.store?.starredPaths ?? [];
            const out = [];
            for (let i = 0; i < paths.length; i++) {
                const p = String(paths[i] ?? "");
                if (!p)
                    continue;
                const slash = p.lastIndexOf("/");
                const name = slash >= 0 ? p.slice(slash + 1) : p;
                out.push({ path: p, name: name, isDir: false, size: 0, mtime: 0, kind: "text", ext: "" });
            }
            root.rawItems = out;
            if (keepScroll) root._restoreScroll(savedY);
            return;
        }
        if (target.startsWith("smart:")) {
            const sf = root.store?.findSmartFolder(target);
            if (!sf) {
                root.loading = false;
                root.dirInfo = null;
                root.rawItems = [];
                return;
            }
            FileManagerService.querySmartFolder(
                String(sf.scope || "everywhere"),
                sf.conds || [],
                root.store?.fileTags || {},
                hidden,
                res => {
                    if (token !== root._loadToken)
                        return;
                    root.loading = false;
                    root.dirInfo = null;
                    root.rawItems = (res && res.ok && Array.isArray(res.items)) ? res.items : [];
                    if (keepScroll) root._restoreScroll(savedY);
                    FileManagerService.requestThumbs(root.rawItems);
                },
                sf.recursive !== false,
                !!sf.includeFolders
            );
            return;
        }
        if (target.startsWith("tag:")) {
            root.loading = false;
            root.dirInfo = null;
            const tag = target.slice(4);
            const map = root.store?.fileTags ?? {};
            const out = [];
            for (const p in map) {
                const tags = Array.isArray(map[p]) ? map[p] : [];
                if (tags.indexOf(tag) < 0)
                    continue;
                const slash = p.lastIndexOf("/");
                out.push({
                    path: p,
                    name: slash >= 0 ? p.slice(slash + 1) : p,
                    isDir: false, size: 0, mtime: 0, kind: "text", ext: ""
                });
            }
            root.rawItems = out;
            if (keepScroll) root._restoreScroll(savedY);
            return;
        }
        if (!writable) {
            root.loading = false;
            root.rawItems = [];
            return;
        }
        FileManagerService.listDir(target, hidden, res => {
            if (token !== root._loadToken)
                return;
            root.loading = false;
            if (res && res.ok) {
                root.loadError = "";
                root._showListing(res, target, hidden, true);
                FileManagerService.requestThumbs(root.rawItems);
                root.applyPendingReveal();
            } else {
                root._shownRev = "";
                root.rawItems = [];
                root.loadError = String(res?.error ?? Translation.tr("Could not open folder"));
                if (!root.isPermissionDenied)
                    root.store.showToast(root.loadError, "error", "", null);
            }
        }, {
            owner: root,
            fresh: keepScroll,
            // The last listing of this folder, or the part of a slow one that arrived.
            partial: keepScroll ? null : res => {
                if (token === root._loadToken)
                    root._showListing(res, target, hidden, false);
            }
        });
    }

    function _showListing(res, target: string, hidden: bool, isFinal: bool): void {
        const items = Array.isArray(res.items) ? res.items : [];
        const rev = String(res.rev ?? "");
        root.dirInfo = res.dir || null;
        root._dirItemsCache = items;
        root._dirItemsLoc = target;
        root._dirItemsHidden = hidden;
        root._dirItemsRev = rev;
        root._dirItemsFinal = isFinal;
        if (rev.length > 0 && rev === root._shownRev)
            return;
        const replaces = root.rawItems.length > 0;
        const y = replaces ? (root.viewMode === "grid" ? fileGrid.contentY : fileList.contentY) : 0;
        root._shownRev = rev;
        root.rawItems = items;
        if (replaces)
            root._restoreScroll(y);
    }

    function applyPendingReveal(): void {
        const want = String(root.store?.pendingRevealPath ?? "").trim();
        if (want.length === 0 || !root.active)
            return;
        const list = root.visibleItems ?? [];
        let foundIdx = -1;
        for (let i = 0; i < list.length; i++) {
            if (String(list[i]?.path ?? "") === want) {
                foundIdx = i;
                break;
            }
        }
        if (foundIdx < 0) {
            if (root.loc === root.store._parentOfPath(want)) {
                root.store.pendingRevealPath = "";
                root.store.pendingOpenDetails = false;
            }
            return;
        }
        root.store.setPane({ sel: [want], anchor: want }, root.paneIndex);
        if (root.store.pendingOpenDetails && root.store.detailsMode !== "pinned") {
            root.store.detailsMode = "pinned";
            root.store.detailsVisibilityChanged();
        }
        root.store.pendingRevealPath = "";
        root.store.pendingOpenDetails = false;
        Qt.callLater(() => {
            root._revealIndex(foundIdx);
        });
    }

    property string _autoSelectedPath: ""
    property var _pendingSearchToolbar: null

    function _selectSearchResult(): void {
        if (!root.canWrite || !root.searchQuery)
            return;
        const items = root.visibleItems;
        const sel = root.selList;
        // A click or arrow key during the recursive search takes precedence.
        if (sel.length && (sel.length !== 1 || sel[0] !== root._autoSelectedPath)
                && items.some(item => root.selMap[item.path]))
            return;
        const best = items[0]?.path ?? "";
        root._autoSelectedPath = best;
        if (best) {
            if (sel.length !== 1 || sel[0] !== best)
                root._moveSelectionToIndex(0, false);
        } else if (sel.length) {
            root.store.setSel([], "", root.paneIndex);
        }
    }

    function openSearchResult(toolbar): void {
        if (!root.canWrite || !root.searchQuery)
            return;
        if (!root.visibleItems.length && (searchDebounce.running || root.loading)) {
            root._pendingSearchToolbar = toolbar;
            return;
        }
        if (root.selList.length > 1)
            return;
        const item = root.selectedItemObjects()[0] ?? root.visibleItems[0];
        if (!item)
            return;
        if (item.isDir || item.kind === "folder")
            root.forceActiveFocus();
        root.openItem(item);
    }

    onActiveFilterChanged: Qt.callLater(root._selectSearchResult)
    onSortKeyChanged: Qt.callLater(root._selectSearchResult)
    onSortDirChanged: Qt.callLater(root._selectSearchResult)

    Timer {
        id: searchDebounce
        interval: 55
        repeat: false
        onTriggered: root.reload()
    }

    onLocChanged: {
        root._pendingSearchToolbar = null;
        // A query typed in the old folder would otherwise prefix the first keys typed in the new one.
        typeAheadClearTimer.stop();
        root.typeAheadQuery = "";
        searchDebounce.stop();
        FileManagerService.cancelSearch();
        root.reload();
    }
    onSearchQueryChanged: {
        root._pendingSearchToolbar = null;
        root._autoSelectedPath = "";
        const q = root.searchQuery;
        const hidden = root.store?.showHidden ?? false;
        const writable = root.loc.length > 0 && !(root.store ? root.store.isVirtual(root.loc) : false);
        if (q.length === 0) {
            searchDebounce.stop();
            FileManagerService.cancelSearch();
            if (writable && root._dirItemsFinal && root._dirItemsLoc === root.loc && root._dirItemsHidden === hidden) {
                ++root._loadToken;
                root.loading = false;
                root._shownRev = root._dirItemsRev;
                root.rawItems = root._dirItemsCache;
                return;
            }
            root.reload();
            return;
        }
        if (writable) {
            // Invalidate the previous callback before the debounce window starts.
            ++root._loadToken;
            const ql = q.toLowerCase();
            const instant = [];
            const src = root._dirItemsLoc === root.loc && root._dirItemsHidden === hidden
                ? root._dirItemsCache : [];
            for (let i = 0; i < src.length; i++) {
                if (String(src[i]?.name ?? "").toLowerCase().indexOf(ql) >= 0)
                    instant.push(src[i]);
            }
            root._shownRev = "";
            root.rawItems = instant;
            // Let the store finish applying the query before updating its selection.
            Qt.callLater(root._selectSearchResult);
        }
        searchDebounce.restart();
    }
    onVisibleItemsChanged: {
        if (root.active && root.store)
            root.store.activeItems = root.visibleItems;
    }
    onActiveChanged: {
        if (root.active && root.store)
            root.store.activeItems = root.visibleItems;
    }
    Connections {
        target: root.store
        function onShowHiddenChanged() { root.reload(); }
        function onRevealRequested(path) { root.applyPendingReveal(); }
        // A side sheet or the rail started (or turned back). Nothing has moved yet at this
        // instant, so the occupied width still matches the pane's laid-out width.
        function onPanesPushTargetChanged() {
            if (FileManagerStyle.reducedMotion)
                return;
            fileGrid.reflowing = true;
            reflowTimer.restart();
            fileGrid.latchPush();
        }
        function onPanesPushOccupiedChanged() {
            if (root.store.panesPushOccupied === root.store.panesPushTarget)
                fileGrid.pushWidth = NaN;
        }
    }
    // A resize during a push moves the end width too.
    Connections {
        target: root.Window.window
        function onWidthChanged() {
            if (!isNaN(fileGrid.pushWidth))
                fileGrid.latchPush();
        }
        // The folder watch does not see a file saved deeper down by another app.
        function onActiveChanged() {
            if (root.Window.window.active)
                root.refreshGit();
        }
    }
    // Spans a push (elementMove), while tiles glide to their final slots.
    Timer {
        id: reflowTimer
        interval: Appearance.animation.elementMove.duration + 100
        onTriggered: fileGrid.reflowing = false
    }
    Connections {
        target: FileManagerService
        function onDirectoryMutated(dirPath) {
            if (dirPath === root.loc || (root.isTrash && dirPath === "trash"))
                root.reload(true);
        }
    }
    Component.onCompleted: {
        root.reload();
        if (root._watchTarget.length > 0 && !dirWatchProc.running)
            watchRestartTimer.restart();
        if (root.active) {
            Qt.callLater(() => {
                if (root.active && !root.renamingPath)
                    root.forceActiveFocus();
            });
        }
    }

    // ── Rubber-band Marquee Multi-Selection (blocks scroll while dragging) ─
    function beginMarquee(hostX: real, hostY: real, mods): void {
        root.forceActiveFocus();
        root.store.focusPane(root.paneIndex);
        // A wheel glide already in flight must not move content under the rubber band
        gridScroll.stop();
        listScroll.stop();
        root.marqueePressed = true;
        root.marqueeActive = false;
        root.marqueeStartX = Math.max(0, Math.min(contentHost.width, hostX));
        root.marqueeStartY = Math.max(0, Math.min(contentHost.height, hostY));
        const additive = ((mods & Qt.ControlModifier) !== 0) || ((mods & Qt.MetaModifier) !== 0);
        root._marqueeBaseSel = additive ? (root.selList ?? []).slice() : [];
        if (!additive)
            root.store.setSel([], "", root.paneIndex);
    }

    function moveMarquee(hostX: real, hostY: real): void {
        if (!root.marqueePressed)
            return;
        const cx = Math.max(0, Math.min(contentHost.width, hostX));
        const cy = Math.max(0, Math.min(contentHost.height, hostY));
        const l = Math.min(root.marqueeStartX, cx);
        const r = Math.max(root.marqueeStartX, cx);
        const t = Math.min(root.marqueeStartY, cy);
        const b = Math.max(root.marqueeStartY, cy);
        if (!root.marqueeActive && (r - l) < 4 && (b - t) < 4)
            return;
        root.marqueeActive = true;
        root.marqueeX = l;
        root.marqueeY = t;
        root.marqueeW = r - l;
        root.marqueeH = b - t;

        const list = root.visibleItems ?? [];
        const hits = [];
        if (root.viewMode === "grid" && fileGrid.cols > 0 && fileGrid.cellWidth > 0 && fileGrid.cellHeight > 0) {
            const p0 = contentHost.mapToItem(fileGrid, l, t);
            const p1 = contentHost.mapToItem(fileGrid, r, b);
            const cl = p0.x + fileGrid.contentX;
            const ct = p0.y + fileGrid.contentY;
            const cr = p1.x + fileGrid.contentX;
            const cb = p1.y + fileGrid.contentY;
            const cols = fileGrid.cols;
            const cw = fileGrid.cellWidth;
            const ch = fileGrid.cellHeight;
            for (let i = 0; i < list.length; i++) {
                const col = i % cols;
                const row = Math.floor(i / cols);
                const ix = col * cw + 6;
                const iy = row * ch + 6;
                if ((ix + cw - 12) > cl && ix < cr && (iy + ch - 12) > ct && iy < cb)
                    hits.push(list[i].path);
            }
        } else if (root.viewMode === "list") {
            const p0 = contentHost.mapToItem(fileList, l, t);
            const p1 = contentHost.mapToItem(fileList, r, b);
            const ct = p0.y + fileList.contentY;
            const cb = p1.y + fileList.contentY;
            if (p1.x > 0 && p0.x < fileList.width) {
                for (let i = 0; i < list.length; i++) {
                    const iy = i * 54 + 1;
                    if ((iy + 48) > ct && iy < cb)
                        hits.push(list[i].path);
                }
            }
        }

        const merged = [];
        const seen = {};
        for (let i = 0; i < root._marqueeBaseSel.length; i++) {
            const p = root._marqueeBaseSel[i];
            if (!seen[p]) { seen[p] = true; merged.push(p); }
        }
        for (let i = 0; i < hits.length; i++) {
            const p = hits[i];
            if (!seen[p]) { seen[p] = true; merged.push(p); }
        }
        root.store.setSel(merged, hits.length > 0 ? hits[0] : "", root.paneIndex);
    }

    function endMarquee(): void {
        root.marqueePressed = false;
        root.marqueeActive = false;
        root._marqueeBaseSel = [];
    }

    // ── Native Linux Drag-and-Drop initiation ───────────────────────────
    function prepareItemDrag(item, copyMode: bool): void {
        if (!item || !item.path || root.isTrash)
            return;
        const count = root.selMap[item.path] ? Math.max(1, (root.selList ?? []).length) : 1;
        const label = count > 1
            ? `${String(item.name ?? "")} +${count - 1}`
            : String(item.name ?? "");
        root.store.prepareDragChip(count, label, copyMode);
    }

    function startItemDrag(item, copyMode: bool): void {
        if (!item || !item.path || root.isTrash)
            return;
        root.store.focusPane(root.paneIndex);
        const paths = root.selMap[item.path] ? (root.selList ?? []).slice() : [item.path];
        if (!root.selMap[item.path])
            root.store.setSel([item.path], item.path, root.paneIndex);
        const label = paths.length > 1
            ? `${String(item.name ?? "")} +${paths.length - 1}`
            : String(item.name ?? "");
        const byPath = {};
        const list = root.entries ?? [];
        for (let i = 0; i < list.length; i++) {
            const e = list[i];
            if (e && e.path)
                byPath[e.path] = e;
        }
        const folderPaths = [];
        for (let i = 0; i < paths.length; i++) {
            const p = paths[i];
            const ent = byPath[p] || (p === item.path ? item : null);
            if (ent && (ent.isDir || ent.kind === "folder"))
                folderPaths.push(p);
        }
        root.store.startNativeDrag(paths, label, String(root.pane?.id ?? ""), copyMode, folderPaths);
    }

    function updateDropHover(winX: real, winY: real): var {
        return null;
    }

    function clearDropHover(): void {
        root.overFolderPath = "";
        root.paneDropOver = false;
    }

    function pasteHere(targetDir): void {
        const dest = String(targetDir ?? "").trim() || root.loc;
        if (!dest || root.store.isVirtual(dest))
            return;
        const clip = root.store?.clip;
        if (clip && Array.isArray(clip.paths) && clip.paths.length > 0) {
            const op = clip.op === "cut" ? "move" : "copy";
            TransferService.enqueue(clip.paths, dest, op);
            if (op === "move")
                root.store.clearClip();
            return;
        }
        // Fallback: check Wayland system clipboard (text/uri-list, gnome-copied-files, or pasted image)
        FileManagerService.readSystemClipboard(dest, res => {
            if (!res || !res.ok)
                return;
            if (res.kind === "files" && Array.isArray(res.paths) && res.paths.length > 0) {
                TransferService.enqueue(res.paths, dest, res.op === "cut" ? "move" : "copy");
            } else if (res.kind === "image" && res.path) {
                FileManagerService.directoryMutated(dest);
                root.store.showToast(Translation.tr("Pasted clipboard image"), "image", "", null);
            }
        });
    }

    function copySelectionToOtherPane(): void {
        if (!root.split || root.otherIndex < 0)
            return;
        const tab = root.store?.activeTab;
        if (!tab || !tab.panes || root.otherIndex >= tab.panes.length)
            return;
        const other = tab.panes[root.otherIndex];
        const dest = other.history[other.idx];
        if (!dest || root.store.isVirtual(dest)) {
            root.store.showToast(Translation.tr("The other pane is not a folder"), "block", "", null);
            return;
        }
        const paths = (root.selList ?? []).slice();
        if (paths.length === 0)
            return;
        TransferService.enqueue(paths, dest, "copy");
    }

    // ── Selection & File Actions ────────────────────────────────────────
    function selectItem(item, mouse): void {
        root.commitActiveRenameNow();
        root.store.focusPane(root.paneIndex);
        const path = String(item?.path ?? "");
        const list = root.visibleItems ?? [];
        const mods = mouse ? mouse.modifiers : Qt.NoModifier;
        const anchor = String(root.pane?.anchor ?? "");

        if ((mods & Qt.ShiftModifier) && anchor.length > 0) {
            let aIdx = -1, bIdx = -1;
            for (let i = 0; i < list.length; i++) {
                if (list[i].path === anchor) aIdx = i;
                if (list[i].path === path) bIdx = i;
            }
            if (aIdx >= 0 && bIdx >= 0) {
                const lo = Math.min(aIdx, bIdx);
                const hi = Math.max(aIdx, bIdx);
                const range = [];
                for (let i = lo; i <= hi; i++)
                    range.push(list[i].path);
                root.store.setSel(range, anchor, root.paneIndex);
                return;
            }
        }
        if (mods & Qt.ControlModifier) {
            const cur = (root.selList ?? []).slice();
            const idx = cur.indexOf(path);
            if (idx >= 0) cur.splice(idx, 1);
            else cur.push(path);
            root.store.setSel(cur, path, root.paneIndex);
            return;
        }
        root.store.setSel([path], path, root.paneIndex);
    }

    function openItem(item): void {
        if (!item)
            return;
        if (root.isTrash) {
            root.store.showToast(Translation.tr("Restore the item to open it"), "restore_from_trash", "", null);
            return;
        }
        if (item.isDir || item.kind === "folder") {
            root.store.navigate(item.path, root.paneIndex);
        } else if (Fmt.isPlainArchive(item.name)) {
            root.extractHere(item);
        } else {
            FileManagerService.openWithDefault(item.path);
            root.store.showToast(Translation.tr("Opening “%1”").arg(item.name), "open_in_new", "", null);
        }
    }

    // Next to the archive, also from views that list files of many folders.
    function extractHere(item): void {
        const path = String(item?.path ?? "");
        TransferService.enqueueExtract(path, path.slice(0, path.lastIndexOf("/")) || "/");
    }

    function selectAll(): void {
        const list = root.visibleItems ?? [];
        const paths = [];
        for (let i = 0; i < list.length; i++)
            paths.push(list[i].path);
        root.store.setSel(paths, paths.length > 0 ? paths[0] : "", root.paneIndex);
    }

    function invertSelection(): void {
        const list = root.visibleItems ?? [];
        const paths = [];
        for (let i = 0; i < list.length; i++) {
            if (!root.selMap[list[i].path])
                paths.push(list[i].path);
        }
        root.store.setSel(paths, "", root.paneIndex);
    }

    function createNewFolder(): void {
        if (!root.canWrite)
            return;
        FileManagerService.createFolder(root.loc, "", res => {
            if (res && res.ok && res.item) {
                root.store.recordCreated([res.item.path], Translation.tr("New folder"));
                root.reload();
                root.store.setSel([res.item.path], res.item.path, root.paneIndex);
                root.store.setPane({ renaming: res.item.path }, root.paneIndex);
                root.store.showToast(Translation.tr("Folder created"), "create_new_folder", Translation.tr("Undo"), () => root.store.undo());
            } else {
                root.store.showToast(String(res?.error ?? Translation.tr("Failed to create folder")), "error", "", null);
            }
        });
    }

    function createNewFile(name: string): void {
        if (!root.canWrite)
            return;
        FileManagerService.createFile(root.loc, name, res => {
            if (res && res.ok && res.item) {
                root.store.recordCreated([res.item.path], Translation.tr("New file"));
                root.reload();
                root.store.setSel([res.item.path], res.item.path, root.paneIndex);
                root.store.setPane({ renaming: res.item.path }, root.paneIndex);
                root.store.showToast(Translation.tr("File created"), "note_add", Translation.tr("Undo"), () => root.store.undo());
            } else {
                root.store.showToast(String(res?.error ?? Translation.tr("Failed to create file")), "error", "", null);
            }
        });
    }

    // A left click on the page (empty space or another item) saves the open rename.
    function commitActiveRenameNow(): void {
        const path = String(root.renamingPath ?? "");
        if (path.length === 0)
            return;
        const input = root.store.activeRenameInput;
        const typed = (input && typeof input.text === "string") ? input.text : "";
        const slash = path.lastIndexOf("/");
        root.commitRename({ path: path, name: slash >= 0 ? path.slice(slash + 1) : path }, typed);
    }

    function commitRename(item, newName: string): void {
        root.store.activeRenameInput = null;
        root.store.setPane({ renaming: "" }, root.paneIndex);
        const clean = String(newName ?? "").trim();
        if (clean.length === 0 || clean === String(item?.name ?? ""))
            return;
        FileManagerService.renameItem(item.path, clean, res => {
            if (res && res.ok) {
                root.store.recordRename(item.path, res.newPath, item.name);
                root.reload();
                root.store.setSel([res.newPath], res.newPath, root.paneIndex);
                root.store.showToast(Translation.tr("Renamed"), "drive_file_rename_outline", Translation.tr("Undo"), () => root.store.undo());
            } else {
                root.store.showToast(String(res?.error ?? Translation.tr("Rename failed")), "error", "", null);
            }
        });
    }

    function trashSelection(paths): void {
        const list = Array.isArray(paths) ? paths : (root.selList ?? []);
        if (list.length === 0 || root.isTrash)
            return;
        FileManagerService.trashItems(list, res => {
            if (res && res.ok) {
                root.store.recordTrash(list);
                root.store.setSel([], "", root.paneIndex);
                root.reload(true);
                FileManagerService.directoryMutated("trash");
                root.trashMutated();
                root.store.showToast(
                    Translation.tr("%1 %2 moved to trash").arg(list.length).arg(list.length === 1 ? Translation.tr("item") : Translation.tr("items")),
                    "delete", Translation.tr("Undo"), () => root.store.undo()
                );
            } else {
                root.store.showToast(String(res?.error ?? Translation.tr("Failed to move to trash")), "error", "", null);
            }
        });
    }

    function duplicateSelection(paths): void {
        const list = Array.isArray(paths) ? paths.filter(Boolean).slice() : [];
        if (list.length === 0 || !root.canWrite)
            return;
        FileManagerService.duplicateItems(list, res => {
            if (res && res.ok) {
                const created = Array.isArray(res.created) ? res.created : [];
                root.store.recordCreated(created, Translation.tr("Duplicate"));
                FileManagerService.directoryMutated(root.loc);
                root.store.showToast(
                    Translation.tr("Duplicated %1 %2").arg(list.length).arg(list.length === 1 ? Translation.tr("item") : Translation.tr("items")),
                    "file_copy", Translation.tr("Undo"), () => root.store.undo()
                );
            } else {
                root.store.showToast(String(res?.error ?? Translation.tr("Duplicate failed")), "error", "", null);
            }
        });
    }

    function restoreSelectedTrash(items): void {
        const names = [];
        for (let i = 0; i < items.length; i++) {
            if (items[i].trashName)
                names.push(items[i].trashName);
        }
        if (names.length === 0)
            return;
        FileManagerService.restoreTrash(names, res => {
            if (res && res.ok) {
                root.store.setSel([], "", root.paneIndex);
                root.reload();
                root.trashMutated();
                root.store.showToast(Translation.tr("%1 restored").arg(res.restored ?? names.length), "restore_from_trash", "", null);
            }
        });
    }

    function deleteSelectedTrash(items): void {
        const names = [];
        for (let i = 0; i < items.length; i++) {
            if (items[i].trashName)
                names.push(items[i].trashName);
        }
        if (names.length === 0)
            return;
        FileManagerService.deleteTrash(names, res => {
            if (res && res.ok) {
                root.store.setSel([], "", root.paneIndex);
                root.reload();
                root.trashMutated();
                root.store.showToast(Translation.tr("Permanently deleted"), "delete_forever", "", null);
            }
        });
    }

    function emptyTrashNow(): void {
        FileManagerService.emptyTrash(res => {
            if (res && res.ok) {
                root.store.setSel([], "", root.paneIndex);
                root.reload();
                root.trashMutated();
                root.store.showToast(Translation.tr("Trash emptied"), "delete_forever", "", null);
            }
        });
    }

    function selectedItemObjects(): var {
        const out = [];
        const list = root.visibleItems ?? [];
        for (let i = 0; i < list.length; i++) {
            if (root.selMap[list[i].path])
                out.push(list[i]);
        }
        return out;
    }

    function openItemContextMenu(item, gx: real, gy: real): void {
        if (!root.selMap[item.path])
            root.store.setSel([item.path], item.path, root.paneIndex);
        const pt = root.menuHost.mapFromGlobal(gx, gy);
        const ids = root.selMap[item.path] ? root.selList : [item.path];
        const many = ids.length > 1;

        if (root.isTrash) {
            const objs = root.selectedItemObjects();
            root.menuHost.openContext("fileManagerItem", pt.x, pt.y, [
                { id: "restore", icon: "restore_from_trash", label: many ? Translation.tr("Restore %1 items").arg(objs.length) : Translation.tr("Restore"), onClick: () => root.restoreSelectedTrash(objs) },
                { id: "deleteForever", icon: "delete_forever", label: Translation.tr("Delete permanently"), danger: true, onClick: () => root.deleteSelectedTrash(objs) }
            ], { width: 240, target: ids.join("\n") });
            return;
        }

        const isDir = !!(item.isDir || item.kind === "folder");
        const isArchive = !isDir && Fmt.isArchive(item.name);
        // For a plain archive "Open" hands it to its app: Enter and double click extract it.
        const extracts = !isDir && Fmt.isPlainArchive(item.name);
        const g1 = [{
            id: "open", icon: "open_in_new", label: Translation.tr("Open"), shortcut: extracts ? "" : "Enter",
            onClick: () => extracts ? FileManagerService.openWithDefault(item.path) : root.openItem(item)
        }];
        if (!isDir) {
            g1.push({ id: "openWith", icon: "apps", label: Translation.tr("Open with…"), onClick: () => root.store.openOpenWith(item, ids) });
        }
        if (isDir) {
            g1.push({ id: "newTab", icon: "tab", label: Translation.tr("Open in new tab"), onClick: () => root.store.newTab(item.path) });
            if (root.split && root.otherIndex >= 0)
                g1.push({ id: "otherPane", icon: "view_column_2", label: Translation.tr("Open in other pane"), onClick: () => root.store.navigate(item.path, root.otherIndex) });
            g1.push({ id: "terminal", icon: "terminal", label: Translation.tr("Open in terminal"), onClick: () => FileManagerService.openInTerminal(item.path) });
        }

        const g2 = [
            { id: "cut", icon: "content_cut", label: Translation.tr("Cut"), shortcut: "Ctrl+X", disabled: !root.canWrite, onClick: () => root.store.setClip(ids, "cut") },
            { id: "copy", icon: "content_copy", label: Translation.tr("Copy"), shortcut: "Ctrl+C", onClick: () => root.store.setClip(ids, "copy") },
            { id: "duplicate", icon: "file_copy", label: Translation.tr("Duplicate"), shortcut: "Ctrl+D", disabled: !root.canWrite, onClick: () => root.duplicateSelection(ids) }
        ];
        if (isDir && root.store?.clip && root.store.clip.paths && root.store.clip.paths.length > 0)
            g2.push({ id: "pasteInside", icon: "content_paste", label: Translation.tr("Paste inside"), onClick: () => root.pasteHere(item.path) });
        g2.push({ id: "rename", icon: "drive_file_rename_outline", label: Translation.tr("Rename"), shortcut: "F2 · Ctrl+R", disabled: many || !root.canWrite, onClick: () => root.store.setPane({ renaming: item.path }, root.paneIndex) });
        if (!many && root.canWrite) {
            g2.push({ id: "symlink", icon: "link", label: Translation.tr("Create symlink"), onClick: () => {
                FileManagerService.createSymlink(item.path, res => {
                    if (res && res.ok) {
                        FileManagerService.directoryMutated(root.loc);
                        root.store.showToast(Translation.tr("Symlink created"), "link", "", null);
                    } else {
                        root.store.showToast(String(res?.error ?? Translation.tr("Symlink failed")), "error", "", null);
                    }
                });
            } });
        }
        if (isArchive && !many) {
            g2.push({ id: "extract", icon: "folder_zip", label: Translation.tr("Extract here"), shortcut: extracts ? "Enter" : "", onClick: () => root.extractHere(item) });
        }
        if (!isDir && !many && String(item.path ?? "").toLowerCase().endsWith(".iso")) {
            g2.push({ id: "mountIso", icon: "album", label: Translation.tr("Mount ISO image"), onClick: () => {
                FileManagerService.mountIso(item.path, res => {
                    if (res && res.ok) {
                        root.store.showToast(res.mount ? `${Translation.tr("Mounted")} → ${res.mount}` : Translation.tr("ISO attached"), "album", "", null);
                        if (res.mount)
                            root.store.navigate(res.mount, root.paneIndex);
                    } else {
                        root.store.showToast(String(res?.error ?? Translation.tr("Failed to mount ISO")), "error", "", null);
                    }
                });
            } });
        }
        if (root.canWrite) {
            g2.push({ id: "zip", icon: "archive", label: Translation.tr("Compress to .zip"), onClick: () => {
                const archName = many ? "archive.zip" : (String(item.name ?? "archive") + ".zip");
                const destArchive = root.loc.endsWith("/") ? (root.loc + archName) : (root.loc + "/" + archName);
                TransferService.enqueueCompress(ids, destArchive);
            } });
            g2.push({ id: "tarGz", icon: "inventory_2", label: Translation.tr("Compress to .tar.gz"), onClick: () => {
                const archName = many ? "archive.tar.gz" : (String(item.name ?? "archive") + ".tar.gz");
                const destArchive = root.loc.endsWith("/") ? (root.loc + archName) : (root.loc + "/" + archName);
                TransferService.enqueueCompress(ids, destArchive);
            } });
        }
        if (many && root.canWrite) {
            g2.push({ id: "batchRename", icon: "drive_file_rename_outline", label: Translation.tr("Batch rename…"), shortcut: "F2", onClick: () => {
                root.store.openBatchRename(root.selectedItemObjects());
            } });
        }

        const g3 = [
            { id: "star", icon: "star", label: root.store.isStarred(item.path) ? Translation.tr("Remove from starred") : Translation.tr("Add to starred"), onClick: () => root.store.toggleStar(ids) }
        ];
        if (isDir && !many) {
            const isPinned = root.store.isPinnedFolder(item.path);
            g3.push({
                id: "pin",
                icon: isPinned ? "keep_off" : "push_pin",
                label: isPinned ? Translation.tr("Unpin from sidebar") : Translation.tr("Pin to sidebar"),
                onClick: () => {
                    if (isPinned) {
                        root.store.unpinFolder(item.path);
                        root.store.showToast(Translation.tr("Unpinned %1").arg(item.name), "keep_off", "", null);
                    } else {
                        root.store.pinFolder(item.path);
                        root.store.showToast(Translation.tr("Pinned %1 to sidebar").arg(item.name), "push_pin", "", null);
                    }
                }
            });
        }
        if (!isDir) {
            const share = FileManagerService.phoneShare ?? {};
            const method = String(share.method ?? "");
            const device = String(share.device ?? "");
            const files = (ids.length > 1 ? root.selectedItemObjects() : [item])
                .filter(o => !(o.isDir || o.kind === "folder")).map(o => String(o.path));
            g3.push({
                id: "phone",
                icon: "mobile_share",
                label: method === "localsend" ? Translation.tr("Send with LocalSend")
                    : device.length > 0 ? Translation.tr("Send to %1").arg(device)
                    : Translation.tr("Send to phone"),
                disabled: method === "" || files.length === 0,
                onClick: () => {
                    FileManagerService.sendToPhone(files, res => {
                        if (!res || !res.ok)
                            root.store.showToast(Translation.tr("No phone available"), "error", "", null);
                        else if (res.method !== "localsend")
                            root.store.showToast(files.length > 1 ? Translation.tr("Sending %1 files to %2").arg(files.length).arg(device)
                                : Translation.tr("Sending %1 to %2").arg(item.name).arg(device), "mobile_share", "", null);
                    });
                }
            });
        }
        FileManagerService.refreshPhoneShare();
        g3.push({ id: "copyPath", icon: "content_paste_go", label: Translation.tr("Copy path"), onClick: () => {
            Quickshell.clipboardText = ids.join("\n");
            root.store.showToast(Translation.tr("Copied path"), "content_copy", "", null);
        } });
        g3.push({ id: "properties", icon: "info", label: Translation.tr("Properties"), shortcut: "Alt+Enter", onClick: () => root.store.setDetails("pinned") });

        const g4 = [
            { id: "remove", icon: "delete", label: Translation.tr("Move to trash"), shortcut: "Del", danger: true, disabled: !root.canWrite, onClick: () => root.trashSelection(ids) }
        ];
        root.menuHost.openContext("fileManagerItem", pt.x, pt.y, g1.concat(g2, g3, g4), { width: 256, target: ids.join("\n") });
    }

    function openBgContextMenu(gx: real, gy: real): void {
        const pt = root.menuHost.mapFromGlobal(gx, gy);
        if (root.isTrash) {
            root.menuHost.openContext("fileManagerFolder", pt.x, pt.y, [
                { id: "selectAll", icon: "select_all", label: Translation.tr("Select all"), shortcut: "Ctrl+A", onClick: () => root.selectAll() },
                { id: "empty", icon: "delete_forever", label: Translation.tr("Empty trash"), danger: true, onClick: () => root.emptyTrashNow() }
            ], { width: 230, target: root.loc });
            return;
        }
        const hasClip = !!(root.store?.clip && root.store.clip.paths && root.store.clip.paths.length > 0);
        const clipCount = hasClip ? root.store.clip.paths.length : 0;
        root.menuHost.openContext("fileManagerFolder", pt.x, pt.y, [
            { id: "newFolder", icon: "create_new_folder", label: Translation.tr("New folder"), disabled: !root.canWrite, onClick: () => root.createNewFolder() },
            { id: "newDocument", icon: "note_add", label: Translation.tr("New document"), disabled: !root.canWrite, onClick: () => root.createNewFile("New document.txt") },
            { id: "paste", icon: "content_paste", label: hasClip ? Translation.tr("Paste %1 %2").arg(clipCount).arg(clipCount === 1 ? Translation.tr("item") : Translation.tr("items")) : Translation.tr("Paste"), shortcut: "Ctrl+V", disabled: !hasClip || !root.canWrite, onClick: () => root.pasteHere("") },
            { id: "selectAll", icon: "select_all", label: Translation.tr("Select all"), shortcut: "Ctrl+A", onClick: () => root.selectAll() },
            { id: "view", icon: root.viewMode === "grid" ? "view_list" : "grid_view", label: root.viewMode === "grid" ? Translation.tr("View as list") : Translation.tr("View as grid"), onClick: () => root.store.setPane({ view: root.viewMode === "grid" ? "list" : "grid" }, root.paneIndex) },
            { id: "terminal", icon: "terminal", label: Translation.tr("Open in terminal"), onClick: () => FileManagerService.openInTerminal(root.canWrite ? root.loc : root.store.homePath) }
        ], { width: 240, target: root.loc });
    }

    function _moveSelectionToIndex(nextIdx: int, extendRange: bool): void {
        const list = root.visibleItems ?? [];
        if (list.length === 0)
            return;
        const clamped = Math.max(0, Math.min(list.length - 1, nextIdx));
        const targetPath = String(list[clamped]?.path ?? "");
        if (!targetPath)
            return;
        if (extendRange && root.selList.length > 0) {
            const anchorPath = String(root.pane?.anchor ?? root.selList[0] ?? targetPath);
            let aIdx = -1;
            for (let i = 0; i < list.length; i++) {
                if (String(list[i]?.path ?? "") === anchorPath) { aIdx = i; break; }
            }
            if (aIdx >= 0) {
                const lo = Math.min(aIdx, clamped);
                const hi = Math.max(aIdx, clamped);
                const range = [];
                for (let i = lo; i <= hi; i++)
                    range.push(String(list[i].path));
                root.store.setSel(range, anchorPath, root.paneIndex);
            } else {
                root.store.setSel([targetPath], targetPath, root.paneIndex);
            }
        } else {
            root.store.setSel([targetPath], targetPath, root.paneIndex);
        }
        root._revealIndex(clamped);
    }

    function _currentFocusIndex(): int {
        const list = root.visibleItems ?? [];
        if (list.length === 0 || root.selList.length === 0)
            return -1;
        const lastSel = String(root.selList[root.selList.length - 1] ?? "");
        for (let i = 0; i < list.length; i++) {
            if (String(list[i]?.path ?? "") === lastSel)
                return i;
        }
        return -1;
    }

    // ── Keyboard shortcuts inside FolderView ────────────────────────────
    Keys.onPressed: event => {
        if (!root.active || root.renamingPath.length > 0)
            return;
        if (newFabMenu.open && event.key === Qt.Key_Escape) {
            newFabMenu.close();
            event.accepted = true;
            return;
        }
        const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
        const alt = (event.modifiers & Qt.AltModifier) !== 0;
        const meta = (event.modifiers & Qt.MetaModifier) !== 0;
        const shift = (event.modifiers & Qt.ShiftModifier) !== 0;

        // Arrow / Home / End keyboard navigation across Grid & List
        if (!ctrl && !alt && !meta && (event.key === Qt.Key_Left || event.key === Qt.Key_Right
                || event.key === Qt.Key_Up || event.key === Qt.Key_Down
                || event.key === Qt.Key_Home || event.key === Qt.Key_End)) {
            const list = root.visibleItems ?? [];
            if (list.length > 0) {
                const cur = root._currentFocusIndex();
                const cols = root.viewMode === "grid" ? Math.max(1, fileGrid.cols) : 1;
                let nextIdx = 0;
                if (event.key === Qt.Key_Home) nextIdx = 0;
                else if (event.key === Qt.Key_End) nextIdx = list.length - 1;
                else if (cur < 0) nextIdx = 0;
                else if (event.key === Qt.Key_Right) nextIdx = cur + 1;
                else if (event.key === Qt.Key_Left) nextIdx = cur - 1;
                else if (event.key === Qt.Key_Down) nextIdx = cur + cols;
                else if (event.key === Qt.Key_Up) nextIdx = cur - cols;
                root._moveSelectionToIndex(nextIdx, shift);
                event.accepted = true;
                return;
            }
        }

        // Tab switches focus to the other pane when Split View is open
        if (!ctrl && !alt && !meta && event.key === Qt.Key_Tab && root.split) {
            root.store.toggleFocusOtherPane();
            event.accepted = true;
            return;
        }

        const keyCode = (event.text && event.text.length === 1) ? event.text.charCodeAt(0) : 0;
        if (!ctrl && !alt && !meta &&
            event.key !== Qt.Key_Delete && event.key !== Qt.Key_Backspace &&
            event.key !== Qt.Key_Escape && event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter &&
            keyCode > 32 && keyCode !== 127) {
            if (root.store?.searchOnType) {
                root.store.typeToSearchRequested(event.text);
            } else {
                root._jumpTypeAhead(event.text);
            }
            event.accepted = true;
            return;
        }
        if (ctrl && event.key === Qt.Key_A) {
            root.selectAll();
            event.accepted = true;
        } else if (ctrl && event.key === Qt.Key_C && root.selList.length > 0) {
            root.store.setClip(root.selList, "copy");
            event.accepted = true;
        } else if (ctrl && event.key === Qt.Key_X && root.selList.length > 0 && root.canWrite) {
            root.store.setClip(root.selList, "cut");
            event.accepted = true;
        } else if (ctrl && event.key === Qt.Key_V && root.canWrite) {
            root.pasteHere("");
            event.accepted = true;
        } else if (ctrl && shift && event.key === Qt.Key_N && root.canWrite) {
            root.createNewFolder();
            event.accepted = true;
        } else if (event.key === Qt.Key_Delete && root.selList.length > 0 && !root.isTrash) {
            root.trashSelection(root.selList);
            event.accepted = true;
        } else if (event.key === Qt.Key_F2 && root.selList.length === 1 && root.canWrite) {
            root.store.setPane({ renaming: root.selList[0] }, root.paneIndex);
            event.accepted = true;
        } else if (event.key === Qt.Key_F2 && root.selList.length >= 2 && root.canWrite) {
            root.store.openBatchRename(root.selectedItemObjects());
            event.accepted = true;
        } else if (event.key === Qt.Key_Escape) {
            root.store.setSel([], "", root.paneIndex);
            event.accepted = true;
        } else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && root.selList.length === 1) {
            const objs = root.selectedItemObjects();
            if (objs.length === 1) {
                if (ctrl && (objs[0].isDir || objs[0].kind === "folder"))
                    root.store.newTab(objs[0].path);
                else
                    root.openItem(objs[0]);
            }
            event.accepted = true;
        } else if (event.key === Qt.Key_Backspace) {
            root.store.back(root.paneIndex);
            event.accepted = true;
        }
    }

    // ── Main layout ─────────────────────────────────────────────────────
    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // ── Header (Title + count/size + TileSlider / Trash Empty) ──────
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: root.split ? 20 : 28
            Layout.rightMargin: root.split ? 20 : 28
            Layout.topMargin: root.split ? 16 : 22
            Layout.bottomMargin: 10
            spacing: 16

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4

                StyledText {
                    id: folderTitleText
                    property real titleSlideY: 0
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: root.searchQuery.length > 0
                        ? `“${root.searchQuery}”`
                        : Translation.tr(root.store.locationLabel(root.loc))
                    font.family: FileManagerStyle.fontTitle
                    font.pixelSize: root.split ? 30 : 40
                    font.variableAxes: FileManagerStyle.axesDisplay
                    color: FileManagerStyle.colOnSurface
                    transform: Translate { y: folderTitleText.titleSlideY }

                    onTextChanged: {
                        if (FileManagerStyle.reducedMotion) {
                            titleSlideY = 0;
                            opacity = 1.0;
                            return;
                        }
                        titleEnterAnim.restart();
                    }

                    ParallelAnimation {
                        id: titleEnterAnim
                        NumberAnimation {
                            target: folderTitleText
                            property: "titleSlideY"
                            from: 6
                            to: 0
                            duration: 240
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Appearance.animationCurves.emphasizedDecel
                        }
                        NumberAnimation {
                            target: folderTitleText
                            property: "opacity"
                            from: 0.45
                            to: 1.0
                            duration: 200
                            easing.type: Easing.OutCubic
                        }
                    }
                }

                StyledText {
                    text: {
                        const n = root.visibleItems.length;
                        const base = `${n} ${n === 1 ? Translation.tr("item") : Translation.tr("items")} · ${Fmt.fmtSize(root.totalBytes)}`;
                        return root.searchQuery.length > 0 ? (base + " · " + Translation.tr("in this folder and subfolders")) : base;
                    }
                    font.pixelSize: 13
                    font.weight: Font.Medium
                    color: FileManagerStyle.colSubtext
                }
            }

            // "Save as smart folder" tonal button when searching (FolderView.tsx:325-333)
            RippleButton {
                visible: root.searchQuery.length > 0
                Layout.alignment: Qt.AlignBottom
                implicitHeight: 40
                implicitWidth: saveSmartRow.implicitWidth + 32
                buttonRadius: 20
                padding: 0
                colBackground: FileManagerStyle.colSecondaryContainer
                colBackgroundHover: FileManagerStyle.colSecondaryContainerHover
                onClicked: {
                    const q = root.searchQuery;
                    const isRealDir = root.canWrite && !root.loc.startsWith("smart:");
                    const label = isRealDir
                        ? `“${q}” in ${root.store.locationLabel(root.loc)}`
                        : `“${q}”`;
                    root.store.addSmartFolder({
                        name: label,
                        icon: "search",
                        hue: "violet",
                        scope: isRealDir ? root.loc : "everywhere",
                        conds: [{ id: "cd-" + Date.now(), field: "name", op: "contains", value: q }]
                    }, root.paneIndex);
                }

                contentItem: Item {
                    anchors.fill: parent
                    Row {
                        id: saveSmartRow
                        anchors.centerIn: parent
                        spacing: 8
                        MaterialSymbol {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "folder_special"
                            iconSize: 18
                            fill: 1
                            color: FileManagerStyle.colOnSecondaryContainer
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Translation.tr("Save as smart folder")
                            font.pixelSize: 13
                            font.weight: Font.Bold
                            font.variableAxes: FileManagerStyle.axesRoundBold
                            color: FileManagerStyle.colOnSecondaryContainer
                        }
                    }
                }
            }

            // Trash header action
            RowLayout {
                visible: root.isTrash && root.visibleItems.length > 0
                spacing: 12

                StyledText {
                    Layout.maximumWidth: 180
                    horizontalAlignment: Text.AlignRight
                    wrapMode: Text.WordWrap
                    text: Translation.tr("Items are deleted forever after 30 days")
                    font.pixelSize: 12
                    color: FileManagerStyle.colSubtext
                }

                RippleButton {
                    implicitHeight: 40
                    implicitWidth: emptyRow.implicitWidth + 30
                    buttonRadius: 20
                    padding: 0
                    colBackground: FileManagerStyle.colErrorContainer
                    colBackgroundHover: Qt.darker(FileManagerStyle.colErrorContainer, 1.08)
                    onClicked: root.emptyTrashNow()

                    contentItem: Item {
                        anchors.fill: parent
                        Row {
                            id: emptyRow
                            anchors.centerIn: parent
                            spacing: 6
                            MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "delete_forever"; iconSize: 18; color: FileManagerStyle.colOnErrorContainer }
                            StyledText { anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("Empty"); font.pixelSize: 14; font.weight: Font.Bold; color: FileManagerStyle.colOnErrorContainer }
                        }
                    }
                }
            }

            // M3E Item Size Preview Slider (grid & list modes)
            M3ESplitTrackSlider {
                visible: !root.isTrash
                Layout.alignment: Qt.AlignBottom
                from: 88
                to: 240
                value: root.tileSize
                onMoved: v => root.store.setPane({ tile: Math.round(v) }, root.paneIndex)
            }
        }

        // ── Dynamic Filter Chips row (shown when >2 categories exist) ───
        Flickable {
            visible: root.presentFilters.length > 2
            Layout.fillWidth: true
            Layout.leftMargin: root.split ? 20 : 28
            Layout.rightMargin: root.split ? 20 : 28
            Layout.bottomMargin: 8
            implicitHeight: 36
            contentWidth: chipsRow.implicitWidth
            contentHeight: 36
            clip: true

            Row {
                id: chipsRow
                spacing: 8
                anchors.verticalCenter: parent.verticalCenter

                Repeater {
                    model: root.presentFilters
                    delegate: M3EChip {
                        required property var modelData
                        label: modelData.label
                        symbol: modelData.icon
                        trailingCount: String(modelData.count)
                        selected: root.activeFilter === modelData.id
                        onClicked: root.store.setPane({ filter: modelData.id }, root.paneIndex)
                    }
                }
            }
        }

        // ── Virtualized Content Area (GridView or ListView) ─────────────
        Item {
            id: contentHost
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true

            // Background click clears selection; left-drag starts marquee (blocks scroll); right-click opens bg menu
            MouseArea {
                anchors.fill: parent
                z: -1
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                preventStealing: true
                onPressed: mouse => {
                    if (mouse.button === Qt.LeftButton) {
                        root.commitActiveRenameNow();
                        root.beginMarquee(mouse.x, mouse.y, mouse.modifiers);
                    } else if (mouse.button === Qt.RightButton) {
                        root.forceActiveFocus();
                        root.store.focusPane(root.paneIndex);
                        const pt = mapToGlobal(mouse.x, mouse.y);
                        root.openBgContextMenu(pt.x, pt.y);
                    }
                }
                onPositionChanged: mouse => {
                    if (mouse.buttons & Qt.LeftButton)
                        root.moveMarquee(mouse.x, mouse.y);
                }
                onReleased: mouse => {
                    if (mouse.button === Qt.LeftButton)
                        root.endMarquee();
                }
                onCanceled: root.endMarquee()
            }

            // Loading state (shown after 120ms so fast local folders never flicker)
            ColumnLayout {
                anchors.centerIn: parent
                visible: root.showLoadingIndicator && root.visibleItems.length === 0
                spacing: 12
                width: 240

                M3EWavyProgressBar {
                    Layout.fillWidth: true
                    value: 0.65
                    running: root.showLoadingIndicator
                    indicatorColor: FileManagerStyle.colPrimary
                    trackColor: FileManagerStyle.colSurfaceHighest
                }
                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: Translation.tr("Loading folder…")
                    font.pixelSize: 13
                    font.weight: Font.Medium
                    color: FileManagerStyle.colSubtext
                }
            }

            // Empty / Permission-Denied state
            M3EEmptyState {
                anchors.centerIn: parent
                visible: !root.loading && root.visibleItems.length === 0
                shape: root.isPermissionDenied
                    ? MaterialShape.Shape.Cookie7Sided
                    : (root.searchQuery.length > 0
                        ? MaterialShape.Shape.Clover4Leaf
                        : (root.isTrash ? MaterialShape.Shape.Scallop : MaterialShape.Shape.Flower))
                icon: root.isPermissionDenied ? "lock" : (root.searchQuery.length > 0 ? "search_off" : (root.isTrash ? "recycling" : "folder_open"))
                title: root.isPermissionDenied
                    ? Translation.tr("Permission denied")
                    : (root.searchQuery.length > 0
                        ? Translation.tr("Nothing here")
                        : (root.isTrash ? Translation.tr("Trash is spotless") : Translation.tr("Empty folder")))
                subtitle: root.isPermissionDenied
                    ? Translation.tr("You do not have permission to read %1.").arg(root.loc)
                    : (root.searchQuery.length > 0
                        ? Translation.tr("Try another term or search from a parent folder.")
                        : (root.isTrash
                            ? Translation.tr("Nothing to delete. Removed items stay here for 30 days.")
                            : Translation.tr("Drag files here or start by creating something new.")))
                actionLabel: root.isPermissionDenied
                    ? Translation.tr("Open terminal as root (pkexec)")
                    : ((root.canWrite && root.searchQuery.length === 0) ? Translation.tr("New folder") : "")
                actionIcon: root.isPermissionDenied ? "admin_panel_settings" : "create_new_folder"
                onActionTriggered: {
                    if (root.isPermissionDenied) {
                        FileManagerService.openTerminalWithCommand(
                            FileUtils.trimFileProtocol(Directories.home),
                            `pkexec sh -c 'cd "$1" && exec "\${SHELL:-/bin/sh}"' _ '${root.loc.replace(/'/g, "'\\''")}'`
                        );
                        root.store.showToast(Translation.tr("Elevated terminal requested via Polkit"), "admin_panel_settings", "", null);
                    } else {
                        root.createNewFolder();
                    }
                }
            }

            // ── GRID VIEW (Virtualized; interactive:false disables drag-flick so marquee works everywhere) ─
            GridView {
                id: fileGrid
                visible: root.viewMode === "grid" && root.visibleItems.length > 0
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.leftMargin: root.split ? 12 : 20
                // Sized for where a side sheet's or the rail's slide ends (panes share the row
                // equally), so columns re-deal once instead of on every frame; the pane clips any
                // overhang. Taken once: the pane's laid-out width trails the animated sheet widths
                // by a frame, so a live sum drifts across column boundaries mid-slide.
                property real pushWidth: NaN
                width: isNaN(pushWidth) ? Math.max(0, parent.width - 2 * anchors.leftMargin) : pushWidth
                function latchPush(): void {
                    const p = (root.store?.panesPushOccupied ?? 0) - (root.store?.panesPushTarget ?? 0);
                    pushWidth = p === 0 ? NaN : Math.max(0, parent.width - 2 * anchors.leftMargin + p / (root.split ? 2 : 1));
                }
                bottomMargin: 96
                clip: true
                cacheBuffer: 180
                reuseItems: true
                interactive: false
                property bool reflowing: false

                readonly property int cols: Math.max(1, Math.floor(width / (root.tileSize + 14)))
                readonly property int labelHeight: root.tileSize < 110 ? 38 : 54
                cellWidth: Math.floor(width / cols)
                cellHeight: Math.round(cellWidth + labelHeight)

                // Eased to the new cell size during a re-deal, centred in its cell meanwhile.
                property real tileWidth: cellWidth
                Behavior on tileWidth {
                    enabled: fileGrid.reflowing
                    NumberAnimation { duration: Appearance.animation.elementMoveSmall.duration; easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animationCurves.expressiveEffects }
                }
                model: root.viewMode === "grid" ? root.visibleItems : []

                // Same smooth wheel/touchpad engine as apps/gallery: animated
                // wheel steps + kinetic touchpad glide. The view stays
                // non-interactive so left-drag is always a marquee, never a flick.
                TouchpadScrollHandler {
                    id: gridScroll
                    flickable: fileGrid
                    forceEnabled: true
                    bounce: true
                    scrollAllowed: !root.marqueePressed && fileGrid.visible
                }

                ScrollBar.vertical: StyledScrollBar {}

                delegate: FileTileDelegate {
                    required property var modelData
                    required property int index
                    width: fileGrid.tileWidth
                    height: Math.round(fileGrid.tileWidth + fileGrid.labelHeight)
                    slotShift: (fileGrid.cellWidth - fileGrid.tileWidth) / 2
                    item: modelData
                    itemIndex: index
                    tileSize: root.tileSize
                    glide: fileGrid.reflowing
                    selected: !!root.selMap[modelData.path]
                    cut: !!root.cutMap[modelData.path]
                    dropOver: root.overFolderPath === modelData.path
                    renaming: root.renamingPath === modelData.path
                    starred: root.store.isStarred(modelData.path)
                    subText: root.isTrash && modelData.origDir ? ("from " + modelData.origDir.split("/").pop()) : ""
                    customIcon: String(root.store?.folderIcons?.[modelData.path]?.icon ?? "")
                    customHue: String(root.store?.folderIcons?.[modelData.path]?.hue ?? "")
                    repoBranch: {
                        if (!(modelData.isDir || modelData.kind === "folder")) return "";
                        const p = String(modelData.path ?? "");
                        const gitList = GitService.repos ?? [];
                        for (let i = 0; i < gitList.length; i++) {
                            if (String(gitList[i]?.path ?? "") === p) {
                                const b = String(gitList[i]?.branch ?? "git");
                                return b.indexOf("/") >= 0 ? b.split("/").pop() : b;
                            }
                        }
                        const tracked = root.store?.trackedRepos ?? [];
                        for (let j = 0; j < tracked.length; j++) {
                            if (String(tracked[j]) === p)
                                return "git";
                        }
                        return "";
                    }
                    gitState: root.searchQuery.length > 0 ? "" : String(root.gitStates[modelData.path] ?? "")
                    fromPhone: {
                        const p = String(modelData.path ?? "");
                        return String(modelData.origin ?? "") === "phone" ||
                               p.indexOf("/Received/") >= 0 || p.endsWith("/Received") ||
                               p.indexOf("/gvfs/mtp:") >= 0 || p.indexOf("iilink") >= 0;
                    }
                    tags: root.store.tagsFor(modelData.path)
                    dragSurface: root.dragSurface
                    dragEnabled: !root.isTrash

                    onClicked: mouse => root.selectItem(modelData, mouse)
                    onDoubleClicked: root.openItem(modelData)
                    onContextMenuRequested: (gx, gy) => root.openItemContextMenu(modelData, gx, gy)
                    onRenameCommitted: newName => root.commitRename(modelData, newName)
                    onRenameCancelled: {
                        root.store.activeRenameInput = null;
                        root.store.setPane({ renaming: "" }, root.paneIndex);
                    }
                    onRenameInputActivated: input => root.store.activeRenameInput = input
                    onDragPrepared: copyMode => root.prepareItemDrag(modelData, copyMode)
                    onDragStarted: copyMode => root.startItemDrag(modelData, copyMode)
                }
            }

            // ── LIST VIEW (Virtualized + Sticky Sort Header) ────────────
            ColumnLayout {
                visible: root.viewMode === "list" && root.visibleItems.length > 0
                anchors.fill: parent
                anchors.leftMargin: root.split ? 12 : 20
                anchors.rightMargin: root.split ? 12 : 20
                spacing: 2

                // Sticky 4-column sortable header
                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 18
                    implicitHeight: 38
                    spacing: 12

                    Repeater {
                        model: [
                            { key: "name", label: Translation.tr("Name"),     w: -1 },
                            { key: "date", label: Translation.tr("Modified"), w: 150 },
                            { key: "type", label: Translation.tr("Type"),     w: 140 },
                            { key: "size", label: Translation.tr("Size"),     w: 90 }
                        ]

                        delegate: Item {
                            id: colHdr
                            required property var modelData
                            readonly property bool isCurrent: root.sortKey === modelData.key
                            Layout.fillWidth: modelData.w < 0
                            Layout.preferredWidth: modelData.w > 0 ? modelData.w : 100
                            implicitHeight: 32

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (root.sortKey === colHdr.modelData.key)
                                        root.store.setPane({ dir: root.sortDir === 1 ? -1 : 1 }, root.paneIndex);
                                    else
                                        root.store.setPane({ sort: colHdr.modelData.key, dir: 1 }, root.paneIndex);
                                }
                            }

                            Row {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.right: colHdr.modelData.key === "size" ? parent.right : undefined
                                anchors.left: colHdr.modelData.key === "size" ? undefined : parent.left
                                spacing: 4

                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: colHdr.modelData.label.toUpperCase()
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                    font.variableAxes: FileManagerStyle.axesCaption
                                    color: colHdr.isCurrent ? FileManagerStyle.colPrimary : FileManagerStyle.colSubtext
                                }

                                MaterialSymbol {
                                    visible: colHdr.isCurrent
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: root.sortDir === 1 ? "arrow_downward" : "arrow_upward"
                                    iconSize: 14
                                    color: FileManagerStyle.colPrimary
                                }
                            }
                        }
                    }
                }

                ListView {
                    id: fileList
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    bottomMargin: 96
                    clip: true
                    cacheBuffer: 180
                    reuseItems: true
                    spacing: 4
                    interactive: false
                    model: root.viewMode === "list" ? root.visibleItems : []

                    TouchpadScrollHandler {
                        id: listScroll
                        flickable: fileList
                        forceEnabled: root.store ? root.store.smoothScroll : true
                        bounce: true
                        scrollAllowed: !root.marqueePressed && fileList.visible
                    }

                    ScrollBar.vertical: StyledScrollBar {}

                    delegate: FileListDelegate {
                        required property var modelData
                        width: fileList.width
                        item: modelData
                        tileSize: root.tileSize
                        selected: !!root.selMap[modelData.path]
                        cut: !!root.cutMap[modelData.path]
                        dropOver: root.overFolderPath === modelData.path
                        renaming: root.renamingPath === modelData.path
                        starred: root.store.isStarred(modelData.path)
                        subText: root.isTrash && modelData.origDir ? ("from " + modelData.origDir.split("/").pop()) : ""
                        customIcon: String(root.store?.folderIcons?.[modelData.path]?.icon ?? "")
                        customHue: String(root.store?.folderIcons?.[modelData.path]?.hue ?? "")
                        gitState: root.searchQuery.length > 0 ? "" : String(root.gitStates[modelData.path] ?? "")
                        fromPhone: {
                            const p = String(modelData.path ?? "");
                            return String(modelData.origin ?? "") === "phone" ||
                                   p.indexOf("/Received/") >= 0 || p.endsWith("/Received") ||
                                   p.indexOf("/gvfs/mtp:") >= 0 || p.indexOf("iilink") >= 0;
                        }
                        tags: root.store.tagsFor(modelData.path)
                        dragSurface: root.dragSurface
                        dragEnabled: !root.isTrash

                        onClicked: mouse => root.selectItem(modelData, mouse)
                        onDoubleClicked: root.openItem(modelData)
                        onContextMenuRequested: (gx, gy) => root.openItemContextMenu(modelData, gx, gy)
                        onRenameCommitted: newName => root.commitRename(modelData, newName)
                        onRenameCancelled: {
                            root.store.activeRenameInput = null;
                            root.store.setPane({ renaming: "" }, root.paneIndex);
                        }
                        onRenameInputActivated: input => root.store.activeRenameInput = input
                        onDragPrepared: copyMode => root.prepareItemDrag(modelData, copyMode)
                        onDragStarted: copyMode => root.startItemDrag(modelData, copyMode)
                    }
                }
            }

            // ── Rubber-band Marquee Selection Box (exact prototype .marquee) ─
            Rectangle {
                visible: root.marqueeActive
                x: root.marqueeX
                y: root.marqueeY
                width: root.marqueeW
                height: root.marqueeH
                radius: 14
                color: Qt.alpha(FileManagerStyle.colPrimary, 0.12)
                z: 30

                DashedBorder {
                    anchors.fill: parent
                    color: FileManagerStyle.colPrimary
                    borderWidth: 2
                    dashLength: 6
                    gapLength: 4
                    radius: 14
                }
            }

            // ── Native Linux / Wayland DropArea (internal & external drops) ─
            DropArea {
                id: externalDropArea
                anchors.fill: parent
                enabled: root.canWrite && !root.isVirtual && root.loc.length > 0
                keys: ["text/uri-list"]
                z: 40

                property string hoverTargetLabel: ""
                property bool showExternalOverlay: false

                function isInternalDrag(ev): bool {
                    if (root.store.dragActive)
                        return true;
                    const fmts = ev?.formats ?? [];
                    return fmts.indexOf("application/x-ii-fm-drag") !== -1;
                }

                function hasUriOffer(ev): bool {
                    if (!ev)
                        return false;
                    if (ev.hasUrls)
                        return true;
                    const fmts = ev.formats ?? [];
                    return fmts.indexOf("text/uri-list") !== -1;
                }

                function _uriToLocalPath(raw: string): string {
                    const s = String(raw ?? "").trim();
                    if (s.length === 0 || s.startsWith("#"))
                        return "";
                    let rest = "";
                    if (s.startsWith("file://localhost/"))
                        rest = s.slice(16);
                    else if (s.startsWith("file:///"))
                        rest = s.slice(7);
                    else if (s.startsWith("file://"))
                        rest = s.slice(7);
                    else
                        return "";
                    try {
                        rest = decodeURIComponent(rest);
                    } catch (e) {}
                    return rest.startsWith("/") ? rest : "";
                }

                function extractDroppedPaths(drop): var {
                    const out = [];
                    const seen = {};
                    const add = raw => {
                        const p = _uriToLocalPath(raw);
                        if (p.length > 0 && !seen[p]) {
                            seen[p] = true;
                            out.push(p);
                        }
                    };
                    const urls = drop.urls ?? [];
                    for (let i = 0; i < urls.length; i++)
                        add(urls[i]);
                    if (out.length === 0 && typeof drop.getDataAsString === "function") {
                        const text = String(drop.getDataAsString("text/uri-list") ?? "");
                        const lines = text.split(/\r?\n/);
                        for (let i = 0; i < lines.length; i++)
                            add(lines[i]);
                    }
                    if (out.length === 0 && root.store.dragActive) {
                        const localPaths = root.store.dragPaths ?? [];
                        for (let i = 0; i < localPaths.length; i++) {
                            const p = String(localPaths[i] ?? "");
                            if (p.length > 0 && !seen[p]) {
                                seen[p] = true;
                                out.push(p);
                            }
                        }
                    }
                    return out;
                }

                function resolveDropTarget(localX: real, localY: real, internal: bool): var {
                    const dragPaths = internal ? (root.store.dragPaths ?? []) : [];
                    let hoverIdx = -1;
                    if (root.viewMode === "grid" && fileGrid.visible) {
                        const gp = externalDropArea.mapToItem(fileGrid, localX, localY);
                        if (gp.x >= 0 && gp.y >= 0 && gp.x <= fileGrid.width && gp.y <= fileGrid.height)
                            hoverIdx = fileGrid.indexAt(gp.x + fileGrid.contentX, gp.y + fileGrid.contentY);
                    } else if (root.viewMode === "list" && fileList.visible) {
                        const lp = externalDropArea.mapToItem(fileList, localX, localY);
                        if (lp.x >= 0 && lp.y >= 0 && lp.x <= fileList.width && lp.y <= fileList.height)
                            hoverIdx = fileList.indexAt(lp.x + fileList.contentX, lp.y + fileList.contentY);
                    }
                    if (hoverIdx >= 0 && hoverIdx < root.visibleItems.length) {
                        const cand = root.visibleItems[hoverIdx];
                        if (cand && (cand.isDir || cand.kind === "folder") && !root.isTrash && dragPaths.indexOf(cand.path) < 0) {
                            root.overFolderPath = cand.path;
                            root.paneDropOver = false;
                            return { kind: "folder", dest: String(cand.path), label: String(cand.name ?? "") };
                        }
                    }
                    root.overFolderPath = "";
                    const samePane = internal && String(root.pane?.id ?? "") === String(root.store.dragSourcePaneId ?? "");
                    if (samePane) {
                        root.paneDropOver = false;
                        return null;
                    }
                    root.paneDropOver = internal;
                    return { kind: "pane", dest: root.loc, label: root.titleText };
                }

                function _handleDragMove(drag): void {
                    if (!externalDropArea.hasUriOffer(drag)) {
                        drag.accepted = false;
                        externalDropArea.showExternalOverlay = false;
                        root.clearDropHover();
                        return;
                    }
                    const internal = externalDropArea.isInternalDrag(drag);
                    const target = externalDropArea.resolveDropTarget(drag.x, drag.y, internal);
                    if (!target) {
                        // Keep drag.accepted = true so onPositionChanged continues firing as pointer moves onto subfolders
                        drag.accepted = true;
                        externalDropArea.showExternalOverlay = false;
                        externalDropArea.hoverTargetLabel = "";
                        return;
                    }
                    externalDropArea.hoverTargetLabel = target.label;
                    externalDropArea.showExternalOverlay = !internal;
                    drag.accept(drag.proposedAction === Qt.MoveAction ? Qt.MoveAction : Qt.CopyAction);
                }
                onEntered: drag => externalDropArea._handleDragMove(drag)
                onPositionChanged: drag => externalDropArea._handleDragMove(drag)
                onExited: {
                    root.clearDropHover();
                    externalDropArea.hoverTargetLabel = "";
                    externalDropArea.showExternalOverlay = false;
                }
                onDropped: drop => {
                    const internal = externalDropArea.isInternalDrag(drop);
                    const target = externalDropArea.resolveDropTarget(drop.x, drop.y, internal);
                    root.clearDropHover();
                    externalDropArea.hoverTargetLabel = "";
                    externalDropArea.showExternalOverlay = false;
                    if (!target) {
                        drop.accepted = false;
                        return;
                    }
                    const paths = externalDropArea.extractDroppedPaths(drop);
                    if (paths.length === 0) {
                        drop.accepted = false;
                        return;
                    }
                    const dest = target.dest;
                    const sameRoot = FileManagerService.rootMountOf(paths[0]) === FileManagerService.rootMountOf(dest);
                    const copyRequested = internal
                        ? (root.store.dragCopyMode || drop.proposedAction === Qt.CopyAction || !sameRoot)
                        : (drop.proposedAction !== Qt.MoveAction);
                    const op = copyRequested ? "copy" : "move";

                    const filtered = [];
                    for (let i = 0; i < paths.length; i++) {
                        const p = paths[i];
                        if (p === dest || dest.startsWith(p + "/"))
                            continue;
                        const sl = p.lastIndexOf("/");
                        const par = sl <= 0 ? "/" : p.slice(0, sl);
                        if (op === "move" && par === dest)
                            continue;
                        filtered.push(p);
                    }
                    if (filtered.length === 0) {
                        drop.accepted = false;
                        return;
                    }

                    if (internal)
                        root.store.internalDropHandled = true;

                    const samePaneImmediate = internal && op === "move" && target.kind === "folder"
                        && String(root.pane?.id ?? "") === String(root.store.dragSourcePaneId ?? "");
                    if (samePaneImmediate) {
                        FileManagerService.moveItems(filtered, dest, res => {
                            if (res && res.ok) {
                                const destPaths = (res && Array.isArray(res.destPaths)) ? res.destPaths : [];
                                root.store.recordMove(filtered, dest, destPaths);
                                root.store.setSel([], "");
                                root.store.showToast(
                                    Translation.tr("Moved %1 %2 to %3")
                                        .arg(filtered.length)
                                        .arg(filtered.length === 1 ? Translation.tr("item") : Translation.tr("items"))
                                        .arg(target.label),
                                    "drive_file_move", Translation.tr("Undo"), () => root.store.undo()
                                );
                            } else {
                                root.store.showToast(String(res?.error ?? Translation.tr("Transfer failed")), "error", "", null);
                            }
                        });
                    } else {
                        if (internal && op === "move")
                            root.store.setSel([], "");
                        TransferService.enqueue(filtered, dest, op);
                    }
                    drop.accept(op === "move" ? Qt.MoveAction : Qt.CopyAction);
                }

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 8
                    radius: 24
                    color: Qt.alpha(FileManagerStyle.colTertiaryContainer, 0.24)
                    visible: externalDropArea.containsDrag && externalDropArea.showExternalOverlay

                    DashedBorder {
                        anchors.fill: parent
                        color: FileManagerStyle.colTertiary
                        borderWidth: 2
                        dashLength: 8
                        gapLength: 6
                        radius: 24
                    }

                    Rectangle {
                        anchors.centerIn: parent
                        implicitWidth: dropLabelRow.implicitWidth + 28
                        implicitHeight: 42
                        radius: 21
                        color: FileManagerStyle.colTertiaryContainer

                        Row {
                            id: dropLabelRow
                            anchors.centerIn: parent
                            spacing: 8
                            MaterialSymbol {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "download"
                                iconSize: 18
                                color: FileManagerStyle.colOnTertiaryContainer
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: Translation.tr("Drop files into %1").arg(externalDropArea.hoverTargetLabel || root.titleText)
                                font.pixelSize: 13
                                font.weight: Font.Bold
                                color: FileManagerStyle.colOnTertiaryContainer
                            }
                        }
                    }
                }
            }
        }
    }

    // ── Cross-Pane Drop Overlay (exact prototype FolderView.tsx) ────────
    Rectangle {
        visible: root.paneDropOver
        anchors.fill: parent
        anchors.margins: 8
        radius: 24
        color: Qt.alpha(FileManagerStyle.colTertiaryContainer, 0.25)
        z: 35

        DashedBorder {
            anchors.fill: parent
            color: FileManagerStyle.colTertiary
            borderWidth: 2
            dashLength: 8
            gapLength: 5
            radius: 24
        }

        Rectangle {
            anchors.centerIn: parent
            implicitHeight: 48
            implicitWidth: dropOverlayRow.implicitWidth + 40
            radius: 24
            color: FileManagerStyle.colTertiaryContainer

            Row {
                id: dropOverlayRow
                anchors.centerIn: parent
                spacing: 12

                MaterialSymbol {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.store?.dragCopyMode ? "content_copy" : "move_down"
                    iconSize: 24
                    color: FileManagerStyle.colOnTertiaryContainer
                }

                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.store?.dragCopyMode
                        ? Translation.tr("Copy into “%1”").arg(Translation.tr(root.store.locationLabel(root.loc)))
                        : Translation.tr("Drop into “%1”").arg(Translation.tr(root.store.locationLabel(root.loc)))
                    font.pixelSize: 15
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesRound
                    color: FileManagerStyle.colOnTertiaryContainer
                }
            }
        }
    }

    // ── Bottom-left status corner pill (when nothing selected) ──────────
    // Opens the folder's space page. Remote and phone folders are left out: `du`
    // walks the whole tree whatever the depth, which is slow over the network.
    RippleButton {
        id: statusPill
        readonly property bool canMeasure: root.canWrite && !root.loc.startsWith("/run/user/")
            && root.loc.indexOf("/gvfs/") < 0 && root.loc.indexOf("/ii-tools/") < 0
        visible: root.selList.length === 0
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.margins: 16
        implicitHeight: 32
        buttonRadius: 16
        // A Control stretches its contentItem, so the padding, not anchors, centres the row.
        horizontalPadding: 12
        verticalPadding: 0
        colBackground: Qt.alpha(FileManagerStyle.colSurfaceHigh, 0.92)
        colBackgroundHover: canMeasure ? Qt.alpha(FileManagerStyle.colSurfaceHighest, 0.92) : colBackground
        rippleEnabled: canMeasure
        pointingHandCursor: canMeasure
        z: 20
        onClicked: if (canMeasure) root.store.navigate("space:" + root.loc, root.paneIndex)

        StyledToolTip {
            extraVisibleCondition: statusPill.canMeasure
            text: Translation.tr("See what takes space here")
        }

        contentItem: Row {
            id: statusRow
            spacing: 8

            MaterialSymbol {
                anchors.verticalCenter: parent.verticalCenter
                text: "inventory_2"
                iconSize: 16
                color: FileManagerStyle.colOnSurfaceVariant
            }

            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                text: {
                    const freeB = Number(root.dirInfo?.freeBytes ?? 0);
                    return `${root.visibleItems.length} ${Translation.tr("items")}` +
                           (freeB > 0 ? ` · ${Fmt.fmtSize(freeB, 0)} ${Translation.tr("free")}` : "") +
                           (root.showLoadingIndicator && root.visibleItems.length > 0 ? ` · ${Translation.tr("Loading…")}` : "");
                }
                font.pixelSize: 12
                font.weight: Font.DemiBold
                font.variableAxes: FileManagerStyle.axesCondensed
                color: FileManagerStyle.colOnSurfaceVariant
            }
        }
    }

    // ── Bottom-center Type-Aware Contextual SelectionBar (lazy-loaded) ──
    Loader {
        id: selBarLoader
        active: root.selList.length > 0
        visible: active
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 16
        z: 25

        sourceComponent: SelectionBar {
            store: root.store
            items: root.selectedItemObjects()
            selList: root.selList
            isTrash: root.isTrash
            compact: root.split || root.width < 760
            paneIndex: root.paneIndex
            canCopyOther: root.split && root.otherIndex >= 0
            maxWidth: Math.max(280, root.width - 24)

            onCopyOtherRequested: root.copySelectionToOtherPane()
            onTrashRequested: root.trashSelection(root.selList)
            onRestoreRequested: root.restoreSelectedTrash(root.selectedItemObjects())
            onDeleteForeverRequested: root.deleteSelectedTrash(root.selectedItemObjects())
            onClearRequested: root.store.setSel([], "", root.paneIndex)
        }
    }

    // ── Type-ahead mini pill (clears after 1.2s) ───────────────────────
    // Root-level so it can sit over the status pill: inside the content area its z could
    // not lift it above it. A match selects an item, which hides the status pill, so the
    // corner is then free unless a narrow pane's centred SelectionBar reaches it.
    Rectangle {
        id: typeAheadPill
        visible: root.typeAheadQuery.length > 0
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.leftMargin: 16
        anchors.bottomMargin: 16 + (statusPill.visible ? statusPill.height + 8
            : (selBarLoader.active && selBarLoader.x < typeAheadPill.x + typeAheadPill.width + 8)
                ? selBarLoader.height + 8 : 0)
        z: 30
        implicitHeight: 34
        implicitWidth: taRow.implicitWidth + 24
        radius: 17
        color: FileManagerStyle.colInverseSurface

        Row {
            id: taRow
            anchors.centerIn: parent
            spacing: 6
            MaterialSymbol {
                anchors.verticalCenter: parent.verticalCenter
                text: "keyboard"
                iconSize: 15
                color: FileManagerStyle.colInverseOnSurface
            }
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                text: root.typeAheadQuery
                font.pixelSize: 12
                font.weight: Font.Bold
                color: FileManagerStyle.colInverseOnSurface
            }
        }
    }

    // ── Bottom-right "New" FAB menu (Actions.tsx:FabMenu) ──────────────
    // Replaces the old single-action folder FAB: hover label, staggered action
    // pills, primary paste pill and real file/folder creation via the service.
    M3EFabMenu {
        id: newFabMenu
        visible: root.canWrite
        enabled: root.canWrite
        hidden: root.selList.length > 0
        label: Translation.tr("New")
        labelAxes: FileManagerStyle.axesRoundBold

        colFab: FileManagerStyle.colTertiaryContainer
        colFabHover: FileManagerStyle.colTertiaryContainerHover
        colOnFab: FileManagerStyle.colOnTertiaryContainer
        colFabOpen: FileManagerStyle.colTertiary
        colOnFabOpen: FileManagerStyle.colOnTertiary
        colPill: FileManagerStyle.colTertiaryContainer
        colPillHover: FileManagerStyle.colTertiaryContainerHover
        colOnPill: FileManagerStyle.colOnTertiaryContainer
        colPrimaryPill: FileManagerStyle.colPrimary
        colPrimaryPillHover: FileManagerStyle.colPrimaryHover
        colOnPrimaryPill: FileManagerStyle.colOnPrimary

        readonly property bool hasClip: !!(root.store?.clip && root.store.clip.paths && root.store.clip.paths.length > 0)

        actions: {
            const list = [];
            if (root.hasClip) {
                const n = root.store.clip.paths.length;
                list.push({
                    icon: "content_paste",
                    label: Translation.tr("Paste %1 %2").arg(n).arg(n === 1 ? Translation.tr("item") : Translation.tr("items")),
                    primary: true,
                    onClick: () => root.pasteHere("")
                });
            }
            list.push({ icon: "create_new_folder", label: Translation.tr("Folder"), onClick: () => root.createNewFolder() });
            list.push({ icon: "note_add", label: Translation.tr("Text file"), onClick: () => root.createNewFile("New file.txt") });
            list.push({ icon: "markdown", label: Translation.tr("Markdown note"), onClick: () => root.createNewFile("Note.md") });
            list.push({ icon: "code", label: Translation.tr("Python script"), onClick: () => root.createNewFile("script.py") });
            list.push({ icon: "description", label: Translation.tr("Document"), onClick: () => root.createNewFile("Untitled document.docx") });
            list.push({ icon: "table_chart", label: Translation.tr("Spreadsheet"), onClick: () => root.createNewFile("Untitled spreadsheet.xlsx") });
            list.push({ icon: "slideshow", label: Translation.tr("Presentation"), onClick: () => root.createNewFile("Untitled presentation.pptx") });
            return list;
        }
    }
}
