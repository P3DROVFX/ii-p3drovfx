pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions

/**
 * Central state & persistence for the standalone File Manager app.
 *
 * Persists user preferences and app state to `${Directories.appsState}/filemanager.json`
 * (never to the shell's `config.json`). Background tabs keep lightweight JS metadata here
 * so only the active tab's QML view tree is mounted in memory.
 */
QtObject {
    id: store

    readonly property string stateFilePath: `${Directories.appsState}/filemanager.json`
    readonly property string homePath: FileUtils.trimFileProtocol(Directories.home)

    // ── Persisted preferences ───────────────────────────────────────────
    property bool railCollapsed: false
    property string detailsMode: "pinned"     // "pinned" | "auto" | "off"
    property bool showHidden: false
    property string defaultView: "grid"       // "grid" | "list"
    property int defaultTileSize: 146
    property var homeBlocks: defaultHomeBlocks()
    property var trackedRepos: []             // array of absolute folder paths
    property var starredPaths: []             // array of absolute paths
    property var fileTags: ({})               // { path: [tagName, ...] }
    property var folderIcons: ({})            // { path: { icon: "...", hue: "..." } }
    property var savedServers: []             // [{ uri, label, protocol, username, domain }]
    property int windowWidth: 0
    property int windowHeight: 0
    property bool detailsWide: false
    property var sidebarSections: ({ places: true, drives: true, network: true })
    property string defaultSort: "name"       // "name" | "size" | "mtime" | "kind"
    property int defaultSortDir: 1            // 1 (asc) | -1 (desc)
    property bool smoothScroll: true
    property string startupBehavior: "home"   // "home" | "restore"
    property bool continueLastLocation: false
    property string lastLocation: ""
    property var savedTabs: []                // array of paths for startup restore
    property bool rememberFolderView: false   // per-folder view/sort/dir/tile memory
    property var folderPrefs: ({})            // { path: { view, sort, dir, tile } }
    property var pinnedFolders: []            // array of absolute folder paths
    property var placesOrder: []              // custom order of Places IDs/paths
    property var recentSearches: []           // up to 10 recent search strings

    // ── Live session UI state ───────────────────────────────────────────
    property var tabs: []
    property string activeTabId: ""
    property var activeItems: []              // current active FolderView's visible items
    property var clip: null                   // { paths: [...], op: "copy" | "cut" } | null
    property bool editHome: false
    property string repoSel: ""               // selected repo path/id when loc === "repos"
    property var toast: null                  // { id, text, icon, undoLabel, undoFn } | null
    property bool prefsLoaded: false
    property bool connectServerOpen: false
    property bool settingsOpen: false

    // ── In-window drag-and-drop state (Phase 5) ─────────────────────────
    property bool dragActive: false
    property var dragPaths: []
    property string dragLabel: ""
    property string dragSourcePaneId: ""
    property real dragWindowX: 0
    property real dragWindowY: 0
    property bool dragCopyMode: false
    property string dragTargetLabel: ""

    signal dragMoved(real winX, real winY, bool copyMode)
    signal dragDropped(real winX, real winY, bool copyMode)
    signal dragEnded()

    function startDrag(paths, label: string, sourcePaneId: string, winX: real, winY: real, copyMode: bool): void {
        const list = Array.isArray(paths) ? paths.filter(Boolean) : [];
        if (list.length === 0)
            return;
        store.dragPaths = list;
        store.dragLabel = String(label ?? "");
        store.dragSourcePaneId = String(sourcePaneId ?? "");
        store.dragWindowX = winX;
        store.dragWindowY = winY;
        store.dragCopyMode = !!copyMode;
        store.dragTargetLabel = "";
        store.dragActive = true;
        store.dragMoved(winX, winY, !!copyMode);
    }

    function updateDrag(winX: real, winY: real, copyMode: bool): void {
        if (!store.dragActive)
            return;
        store.dragWindowX = winX;
        store.dragWindowY = winY;
        store.dragCopyMode = !!copyMode;
        store.dragMoved(winX, winY, !!copyMode);
    }

    function finishDrag(winX: real, winY: real, copyMode: bool): void {
        if (!store.dragActive)
            return;
        store.dragWindowX = winX;
        store.dragWindowY = winY;
        store.dragCopyMode = !!copyMode;
        store.dragDropped(winX, winY, !!copyMode);
        store.cancelDrag();
    }

    function cancelDrag(): void {
        if (!store.dragActive && store.dragPaths.length === 0)
            return;
        store.dragActive = false;
        store.dragPaths = [];
        store.dragLabel = "";
        store.dragSourcePaneId = "";
        store.dragCopyMode = false;
        store.dragTargetLabel = "";
        store.dragEnded();
    }

    // Sequence counter for unique tab/pane/toast IDs
    property int _seq: 1

    signal navigationChanged()
    signal tabSwitched()
    signal detailsVisibilityChanged()

    // ── Virtual location metadata ───────────────────────────────────────
    readonly property var virtualLocations: ({
        home: { name: "Home", icon: "space_dashboard" },
        recent: { name: "Recent", icon: "schedule" },
        starred: { name: "Starred", icon: "star" },
        trash: { name: "Trash", icon: "delete" },
        repos: { name: "Repositories", icon: "commit" },
        settings: { name: "Settings", icon: "tune" }
    })

    function defaultHomeBlocks(): var {
        return [
            { id: "hero", size: "M", hidden: false },
            { id: "phone", size: "S", hidden: false },
            { id: "gallery", size: "M", hidden: false },
            { id: "contrib", size: "L", hidden: false },
            { id: "disks", size: "M", hidden: false },
            { id: "recent", size: "M", hidden: false },
            { id: "favorites", size: "S", hidden: false },
            { id: "activity", size: "S", hidden: false },
            { id: "types", size: "M", hidden: false },
            { id: "continue", size: "S", hidden: false },
            { id: "memory", size: "S", hidden: false },
            { id: "cleanup", size: "S", hidden: false },
            { id: "quick", size: "M", hidden: false },
            { id: "cloud", size: "S", hidden: false },
            { id: "tags", size: "M", hidden: false },
            { id: "clipboard", size: "S", hidden: false },
            { id: "trash", size: "S", hidden: false }
        ];
    }

    function _newId(prefix: string): string {
        store._seq += 1;
        return `${prefix}-${Date.now().toString(36)}-${store._seq.toString(36)}`;
    }

    function _makePane(loc: string): var {
        const target = String(loc ?? "").trim() || "home";
        return {
            id: store._newId("p"),
            history: [target],
            idx: 0,
            sel: [],
            anchor: "",
            view: store.defaultView,
            tile: store.defaultTileSize,
            sort: "name",
            dir: 1,
            filter: "all",
            query: "",
            renaming: "",
            scrollY: 0
        };
    }

    function _makeTab(loc: string): var {
        return {
            id: store._newId("t"),
            panes: [store._makePane(loc)],
            active: 0
        };
    }

    // ── Derived active tab / pane accessors ─────────────────────────────
    readonly property var activeTab: {
        const list = store.tabs ?? [];
        for (let i = 0; i < list.length; i++) {
            if (list[i].id === store.activeTabId)
                return list[i];
        }
        return list.length > 0 ? list[0] : null;
    }

    readonly property var activePane: {
        const t = store.activeTab;
        if (!t || !t.panes || t.panes.length === 0)
            return null;
        const idx = Math.max(0, Math.min(t.active ?? 0, t.panes.length - 1));
        return t.panes[idx];
    }

    readonly property string currentLocation: {
        const p = store.activePane;
        if (!p || !p.history || p.history.length === 0)
            return "home";
        return p.history[Math.max(0, Math.min(p.idx ?? 0, p.history.length - 1))] || "home";
    }

    readonly property bool splitActive: (store.activeTab?.panes?.length ?? 1) === 2

    readonly property bool detailsVisible: {
        if (store.detailsMode === "pinned")
            return true;
        if (store.detailsMode === "auto")
            return (store.activePane?.sel?.length ?? 0) > 0;
        return false;
    }

    function isVirtual(loc: string): bool {
        const key = String(loc ?? "");
        return key.startsWith("tag:") || !!store.virtualLocations[key];
    }

    function locationLabel(loc: string): string {
        const key = String(loc ?? "");
        if (key.startsWith("tag:"))
            return `${key.slice(4)} · tagged`;
        if (store.virtualLocations[key])
            return store.virtualLocations[key].name;
        if (key === "/" || key.length === 0)
            return "/";
        if (key === store.homePath)
            return "Home folder";
        const trimmed = key.replace(/\/+$/, "");
        const slash = trimmed.lastIndexOf("/");
        return slash >= 0 ? trimmed.slice(slash + 1) : trimmed;
    }

    function locationIcon(loc: string): string {
        const key = String(loc ?? "");
        if (store.virtualLocations[key])
            return store.virtualLocations[key].icon;
        if (key === store.homePath)
            return "home";
        return "folder";
    }

    // ── Tab & Pane mutations ────────────────────────────────────────────
    function _updatePane(fn, paneIndex): void {
        const list = store.tabs ?? [];
        const nextTabs = [];
        for (let i = 0; i < list.length; i++) {
            const t = list[i];
            if (t.id !== store.activeTabId) {
                nextTabs.push(t);
                continue;
            }
            const targetIdx = (paneIndex !== undefined && paneIndex !== null) ? paneIndex : (t.active ?? 0);
            const nextPanes = [];
            for (let j = 0; j < t.panes.length; j++) {
                nextPanes.push(j === targetIdx ? fn(t.panes[j]) : t.panes[j]);
            }
            nextTabs.push({ id: t.id, panes: nextPanes, active: t.active });
        }
        store.tabs = nextTabs;
    }

    function normalizePath(rawPath: string): string {
        let p = String(rawPath ?? "").trim();
        if (p.length === 0)
            return "home";
        if (store.isVirtual(p))
            return p;
        if (p.startsWith("file://"))
            p = FileUtils.trimFileProtocol(p);
        if (p === "~")
            return store.homePath;
        if (p.startsWith("~/"))
            return store.homePath + p.slice(1);
        if (p.length > 1 && p.endsWith("/"))
            p = p.replace(/\/+$/, "");
        return p;
    }

    function _folderPrefPatch(loc: string): var {
        if (!store.rememberFolderView || store.isVirtual(loc))
            return {};
        const prefs = (store.folderPrefs && store.folderPrefs[loc]) ? store.folderPrefs[loc] : null;
        if (!prefs)
            return {
                view: store.defaultView,
                sort: store.defaultSort,
                dir: store.defaultSortDir,
                tile: store.defaultTileSize
            };
        const patch = {};
        if (prefs.view === "grid" || prefs.view === "list")
            patch.view = prefs.view;
        if (prefs.sort)
            patch.sort = prefs.sort;
        if (prefs.dir === 1 || prefs.dir === -1)
            patch.dir = prefs.dir;
        if (typeof prefs.tile === "number" && prefs.tile >= 88 && prefs.tile <= 240)
            patch.tile = prefs.tile;
        return patch;
    }

    function navigate(loc: string, paneIndex): void {
        const target = store.normalizePath(loc);
        const prefPatch = store._folderPrefPatch(target);
        store._updatePane(p => {
            const cur = p.history[p.idx];
            if (cur === target)
                return Object.assign({}, p, { sel: [], query: "", renaming: "" });
            const nextHistory = p.history.slice(0, p.idx + 1).concat([target]);
            return Object.assign({}, p, prefPatch, {
                history: nextHistory,
                idx: nextHistory.length - 1,
                sel: [],
                anchor: "",
                query: "",
                filter: "all",
                renaming: "",
                scrollY: 0
            });
        }, paneIndex);
        if (target !== "settings") {
            store.lastLocation = target;
            if (store.continueLastLocation)
                store.scheduleSave();
        }
        store.navigationChanged();
    }

    function back(paneIndex): void {
        store._updatePane(p => {
            if (p.idx <= 0)
                return p;
            return Object.assign({}, p, { idx: p.idx - 1, sel: [], query: "", renaming: "" });
        }, paneIndex);
        store.navigationChanged();
    }

    function forward(paneIndex): void {
        store._updatePane(p => {
            if (p.idx >= p.history.length - 1)
                return p;
            return Object.assign({}, p, { idx: p.idx + 1, sel: [], query: "", renaming: "" });
        }, paneIndex);
        store.navigationChanged();
    }

    function up(paneIndex): void {
        store._updatePane(p => {
            const cur = p.history[p.idx];
            if (cur === "home")
                return p;
            let parent = "home";
            if (!store.isVirtual(cur)) {
                if (cur === "/") {
                    parent = "home";
                } else {
                    const idx = cur.lastIndexOf("/");
                    parent = idx <= 0 ? "/" : cur.slice(0, idx);
                }
            }
            const nextHistory = p.history.slice(0, p.idx + 1).concat([parent]);
            return Object.assign({}, p, {
                history: nextHistory,
                idx: nextHistory.length - 1,
                sel: store.isVirtual(cur) ? [] : [cur],
                anchor: store.isVirtual(cur) ? "" : cur,
                query: "",
                renaming: ""
            });
        }, paneIndex);
        store.navigationChanged();
    }

    function setSel(paths, anchor, paneIndex): void {
        store._updatePane(p => Object.assign({}, p, {
            sel: Array.isArray(paths) ? paths.slice() : [],
            anchor: anchor === undefined ? p.anchor : String(anchor ?? "")
        }), paneIndex);
    }

    function setPane(patch, paneIndex): void {
        let targetLoc = "";
        let nextPaneState = null;
        store._updatePane(p => {
            const merged = Object.assign({}, p, patch);
            targetLoc = merged.history[merged.idx] ?? "";
            nextPaneState = merged;
            return merged;
        }, paneIndex);
        let dirty = false;
        if (patch && patch.view !== undefined) {
            store.defaultView = patch.view;
            dirty = true;
        }
        if (patch && patch.tile !== undefined) {
            store.defaultTileSize = patch.tile;
            dirty = true;
        }
        if (patch && patch.sort !== undefined) {
            store.defaultSort = patch.sort;
            dirty = true;
        }
        if (patch && patch.dir !== undefined) {
            store.defaultSortDir = patch.dir;
            dirty = true;
        }
        if (store.rememberFolderView && targetLoc && !store.isVirtual(targetLoc) && nextPaneState
                && (patch.view !== undefined || patch.sort !== undefined || patch.dir !== undefined || patch.tile !== undefined)) {
            const copy = Object.assign({}, store.folderPrefs ?? {});
            copy[targetLoc] = {
                view: nextPaneState.view,
                sort: nextPaneState.sort,
                dir: nextPaneState.dir,
                tile: nextPaneState.tile
            };
            store.folderPrefs = copy;
            dirty = true;
        }
        if (dirty)
            store.scheduleSave();
    }

    function newTab(loc: string): void {
        const target = store.normalizePath(loc || "home");
        const t = store._makeTab(target);
        store.tabs = (store.tabs ?? []).concat([t]);
        store.activeTabId = t.id;
        store.tabSwitched();
    }

    function closeTab(tabId: string): void {
        const list = store.tabs ?? [];
        if (list.length <= 1) {
            const fresh = store._makeTab("home");
            store.tabs = [fresh];
            store.activeTabId = fresh.id;
            store.tabSwitched();
            return;
        }
        let idx = 0;
        const next = [];
        for (let i = 0; i < list.length; i++) {
            if (list[i].id === tabId)
                idx = i;
            else
                next.push(list[i]);
        }
        store.tabs = next;
        if (store.activeTabId === tabId)
            store.activeTabId = next[Math.max(0, idx - 1)].id;
        store.tabSwitched();
    }

    function switchTab(tabId: string): void {
        if (store.activeTabId === tabId)
            return;
        store.activeTabId = tabId;
        store.tabSwitched();
    }

    function toggleSplit(): void {
        const list = store.tabs ?? [];
        const nextTabs = [];
        for (let i = 0; i < list.length; i++) {
            const t = list[i];
            if (t.id !== store.activeTabId) {
                nextTabs.push(t);
                continue;
            }
            if (t.panes.length === 2) {
                nextTabs.push({ id: t.id, panes: [t.panes[t.active]], active: 0 });
            } else {
                const cur = t.panes[0].history[t.panes[0].idx];
                const downloads = FileUtils.trimFileProtocol(Directories.downloads);
                const pictures = FileUtils.trimFileProtocol(Directories.pictures);
                const other = cur === downloads ? pictures : downloads;
                nextTabs.push({ id: t.id, panes: [t.panes[0], store._makePane(other)], active: 1 });
            }
        }
        store.tabs = nextTabs;
        store.navigationChanged();
    }

    function focusPane(paneIndex: int): void {
        const list = store.tabs ?? [];
        const nextTabs = [];
        for (let i = 0; i < list.length; i++) {
            const t = list[i];
            if (t.id === store.activeTabId && t.active !== paneIndex)
                nextTabs.push({ id: t.id, panes: t.panes, active: paneIndex });
            else
                nextTabs.push(t);
        }
        store.tabs = nextTabs;
    }

    function closePane(paneIndex: int): void {
        const list = store.tabs ?? [];
        const nextTabs = [];
        for (let i = 0; i < list.length; i++) {
            const t = list[i];
            if (t.id !== store.activeTabId || t.panes.length <= 1) {
                nextTabs.push(t);
                continue;
            }
            const remaining = [];
            for (let j = 0; j < t.panes.length; j++) {
                if (j !== paneIndex)
                    remaining.push(t.panes[j]);
            }
            nextTabs.push({ id: t.id, panes: remaining, active: 0 });
        }
        store.tabs = nextTabs;
        store.navigationChanged();
    }

    function swapPanes(): void {
        const list = store.tabs ?? [];
        const nextTabs = [];
        for (let i = 0; i < list.length; i++) {
            const t = list[i];
            if (t.id === store.activeTabId && t.panes.length === 2)
                nextTabs.push({ id: t.id, panes: [t.panes[1], t.panes[0]], active: t.active === 0 ? 1 : 0 });
            else
                nextTabs.push(t);
        }
        store.tabs = nextTabs;
    }

    function setDetails(mode: string): void {
        if (store.detailsMode === mode)
            return;
        store.detailsMode = mode;
        store.detailsVisibilityChanged();
        store.scheduleSave();
    }

    function setRail(collapsed: bool): void {
        if (store.railCollapsed === collapsed)
            return;
        store.railCollapsed = collapsed;
        store.scheduleSave();
    }

    function setEditHome(on: bool): void {
        store.editHome = !!on;
    }

    function sizeBlock(blockId: string, newSize: string): void {
        const list = store.homeBlocks ?? [];
        const next = [];
        for (let i = 0; i < list.length; i++) {
            const b = list[i];
            next.push(b.id === blockId ? Object.assign({}, b, { size: newSize }) : b);
        }
        store.homeBlocks = next;
        store.scheduleSave();
    }

    function hideBlock(blockId: string, hidden: bool): void {
        const list = store.homeBlocks ?? [];
        const next = [];
        for (let i = 0; i < list.length; i++) {
            const b = list[i];
            next.push(b.id === blockId ? Object.assign({}, b, { hidden: !!hidden }) : b);
        }
        store.homeBlocks = next;
        store.scheduleSave();
    }

    function moveBlock(fromId: string, toId: string): void {
        if (!fromId || !toId || fromId === toId)
            return;
        const list = (store.homeBlocks ?? []).slice();
        let fi = -1, ti = -1;
        for (let i = 0; i < list.length; i++) {
            if (list[i].id === fromId) fi = i;
            if (list[i].id === toId) ti = i;
        }
        if (fi < 0 || ti < 0 || fi === ti)
            return;
        const item = list.splice(fi, 1)[0];
        list.splice(ti, 0, item);
        store.homeBlocks = list;
        store.scheduleSave();
    }

    function nudgeBlock(blockId: string, delta: int): void {
        const list = (store.homeBlocks ?? []).slice();
        const visIdx = [];
        for (let i = 0; i < list.length; i++) {
            if (!list[i].hidden)
                visIdx.push(i);
        }
        let pos = -1;
        for (let i = 0; i < visIdx.length; i++) {
            if (list[visIdx[i]].id === blockId) { pos = i; break; }
        }
        const targetPos = pos + delta;
        if (pos < 0 || targetPos < 0 || targetPos >= visIdx.length)
            return;
        const a = visIdx[pos];
        const b = visIdx[targetPos];
        const tmp = list[a];
        list[a] = list[b];
        list[b] = tmp;
        store.homeBlocks = list;
        store.scheduleSave();
    }

    function resetHomeBlocks(): void {
        store.homeBlocks = store.defaultHomeBlocks();
        store.scheduleSave();
    }

    function setShowHidden(show: bool): void {
        if (store.showHidden === show)
            return;
        store.showHidden = show;
        store.scheduleSave();
    }

    function folderAppearance(path: string): var {
        const map = store.folderIcons ?? {};
        return map[String(path ?? "")] || null;
    }

    function setFolderAppearance(path: string, icon: string, hue: string): void {
        const key = String(path ?? "");
        if (!key)
            return;
        const next = Object.assign({}, store.folderIcons ?? {});
        next[key] = { icon: String(icon || "folder"), hue: String(hue || "primary") };
        store.folderIcons = next;
        store.scheduleSave();
    }

    function resetFolderAppearance(path: string): void {
        const key = String(path ?? "");
        if (!key || !store.folderIcons || !store.folderIcons[key])
            return;
        const next = Object.assign({}, store.folderIcons);
        delete next[key];
        store.folderIcons = next;
        store.scheduleSave();
    }

    function tagsFor(path: string): var {
        const map = store.fileTags ?? {};
        const arr = map[String(path ?? "")];
        return Array.isArray(arr) ? arr : [];
    }

    function addTag(path: string, tag: string): void {
        const key = String(path ?? "");
        const clean = String(tag ?? "").trim();
        if (!key || !clean)
            return;
        const cur = store.tagsFor(key).slice();
        if (cur.indexOf(clean) >= 0)
            return;
        cur.push(clean);
        const next = Object.assign({}, store.fileTags ?? {});
        next[key] = cur;
        store.fileTags = next;
        store.scheduleSave();
    }

    function removeTag(path: string, tag: string): void {
        const key = String(path ?? "");
        const clean = String(tag ?? "").trim();
        if (!key || !clean)
            return;
        const cur = store.tagsFor(key).filter(t => t !== clean);
        const next = Object.assign({}, store.fileTags ?? {});
        if (cur.length > 0)
            next[key] = cur;
        else
            delete next[key];
        store.fileTags = next;
        store.scheduleSave();
    }

    function isStarred(path: string): bool {
        const list = store.starredPaths ?? [];
        return list.indexOf(String(path ?? "")) >= 0;
    }

    function toggleStar(paths): void {
        const list = Array.isArray(paths) ? paths.filter(Boolean) : [];
        if (list.length === 0)
            return;
        const cur = (store.starredPaths ?? []).slice();
        let allOn = true;
        for (let i = 0; i < list.length; i++) {
            if (cur.indexOf(list[i]) < 0) {
                allOn = false;
                break;
            }
        }
        let next;
        if (allOn) {
            next = cur.filter(p => list.indexOf(p) < 0);
            store.showToast(list.length > 1 ? `Removed ${list.length} items from starred` : "Removed from starred", "star", "", null);
        } else {
            next = cur.slice();
            for (let i = 0; i < list.length; i++) {
                if (next.indexOf(list[i]) < 0)
                    next.push(list[i]);
            }
            store.showToast(list.length > 1 ? `Added ${list.length} items to starred` : "Added to starred", "star", "", null);
        }
        store.starredPaths = next;
        store.scheduleSave();
    }

    function setClip(paths, op: string): void {
        const list = Array.isArray(paths) ? paths.filter(Boolean) : [];
        if (list.length === 0)
            return;
        const mode = op === "cut" ? "cut" : "copy";
        store.clip = { paths: list, op: mode };
        store.showToast(
            `${list.length} ${list.length === 1 ? "item" : "items"} ${mode === "cut" ? "cut" : "copied"}`,
            mode === "cut" ? "content_cut" : "content_copy",
            "",
            null
        );
    }

    function clearClip(): void {
        store.clip = null;
    }

    function showToast(text: string, icon: string, undoLabel: string, undoFn): void {
        store.toast = {
            id: store._newId("toast"),
            text: String(text ?? ""),
            icon: String(icon ?? ""),
            undoLabel: String(undoLabel ?? ""),
            undoFn: undoFn || null
        };
        toastTimer.restart();
    }

    function dismissToast(): void {
        toastTimer.stop();
        store.toast = null;
    }

    // ── Persistence (`${Directories.appsState}/filemanager.json`) ───────
    function _applyLoadedJson(raw: string): void {
        if (!raw || raw.trim().length === 0) {
            store.prefsLoaded = true;
            return;
        }
        let parsed;
        try {
            parsed = JSON.parse(raw);
        } catch (e) {
            store.prefsLoaded = true;
            return;
        }
        if (!parsed || typeof parsed !== "object") {
            store.prefsLoaded = true;
            return;
        }
        if (typeof parsed.railCollapsed === "boolean")
            store.railCollapsed = parsed.railCollapsed;
        if (parsed.detailsMode === "pinned" || parsed.detailsMode === "auto" || parsed.detailsMode === "off")
            store.detailsMode = parsed.detailsMode;
        if (typeof parsed.showHidden === "boolean")
            store.showHidden = parsed.showHidden;
        if (parsed.defaultView === "grid" || parsed.defaultView === "list")
            store.defaultView = parsed.defaultView;
        if (typeof parsed.defaultTileSize === "number" && parsed.defaultTileSize >= 88 && parsed.defaultTileSize <= 240)
            store.defaultTileSize = Math.round(parsed.defaultTileSize);
        if (Array.isArray(parsed.homeBlocks) && parsed.homeBlocks.length > 0)
            store.homeBlocks = parsed.homeBlocks;
        if (Array.isArray(parsed.trackedRepos))
            store.trackedRepos = parsed.trackedRepos;
        if (Array.isArray(parsed.starredPaths))
            store.starredPaths = parsed.starredPaths;
        if (parsed.fileTags && typeof parsed.fileTags === "object")
            store.fileTags = parsed.fileTags;
        if (parsed.folderIcons && typeof parsed.folderIcons === "object")
            store.folderIcons = parsed.folderIcons;
        if (Array.isArray(parsed.savedServers))
            store.savedServers = parsed.savedServers;
        if (typeof parsed.windowWidth === "number" && parsed.windowWidth >= 880)
            store.windowWidth = Math.round(parsed.windowWidth);
        if (typeof parsed.windowHeight === "number" && parsed.windowHeight >= 560)
            store.windowHeight = Math.round(parsed.windowHeight);
        if (typeof parsed.detailsWide === "boolean")
            store.detailsWide = parsed.detailsWide;
        if (parsed.sidebarSections && typeof parsed.sidebarSections === "object")
            store.sidebarSections = Object.assign({ places: true, drives: true, network: true }, parsed.sidebarSections);
        if (typeof parsed.defaultSort === "string" && parsed.defaultSort.length > 0)
            store.defaultSort = parsed.defaultSort;
        if (parsed.defaultSortDir === 1 || parsed.defaultSortDir === -1)
            store.defaultSortDir = parsed.defaultSortDir;
        if (typeof parsed.smoothScroll === "boolean")
            store.smoothScroll = parsed.smoothScroll;
        if (parsed.startupBehavior === "home" || parsed.startupBehavior === "restore")
            store.startupBehavior = parsed.startupBehavior;
        if (Array.isArray(parsed.savedTabs))
            store.savedTabs = parsed.savedTabs;
        if (typeof parsed.continueLastLocation === "boolean")
            store.continueLastLocation = parsed.continueLastLocation;
        if (typeof parsed.lastLocation === "string")
            store.lastLocation = parsed.lastLocation;
        if (typeof parsed.rememberFolderView === "boolean")
            store.rememberFolderView = parsed.rememberFolderView;
        if (parsed.folderPrefs && typeof parsed.folderPrefs === "object")
            store.folderPrefs = parsed.folderPrefs;
        if (Array.isArray(parsed.pinnedFolders))
            store.pinnedFolders = parsed.pinnedFolders;
        if (Array.isArray(parsed.placesOrder))
            store.placesOrder = parsed.placesOrder;
        if (Array.isArray(parsed.recentSearches))
            store.recentSearches = parsed.recentSearches;
        store.prefsLoaded = true;

        // If Component.onCompleted already mounted the default "home" tab before FileView loaded,
        // apply continueLastLocation now so the app reopens in the last visited folder/page.
        const initialEnv = String(Quickshell.env("II_FILEMANAGER_INITIAL_PATH") ?? "").trim();
        if (initialEnv.length === 0 && store.continueLastLocation && store.lastLocation.length > 0 && store.lastLocation !== "settings") {
            const list = store.tabs ?? [];
            if (list.length === 1 && list[0].panes && list[0].panes.length === 1) {
                const p0 = list[0].panes[0];
                if (p0.history && p0.history.length === 1 && p0.history[0] === "home") {
                    const restored = store._makeTab(store.normalizePath(store.lastLocation));
                    store.tabs = [restored];
                    store.activeTabId = restored.id;
                    store.navigationChanged();
                }
            }
        }
    }

    function scheduleSave(): void {
        saveDebounce.restart();
    }

    function savePrefs(): void {
        const payload = JSON.stringify({
            railCollapsed: store.railCollapsed,
            detailsMode: store.detailsMode,
            showHidden: store.showHidden,
            defaultView: store.defaultView,
            defaultTileSize: store.defaultTileSize,
            homeBlocks: store.homeBlocks,
            trackedRepos: store.trackedRepos,
            starredPaths: store.starredPaths,
            fileTags: store.fileTags,
            folderIcons: store.folderIcons,
            savedServers: store.savedServers,
            windowWidth: store.windowWidth,
            windowHeight: store.windowHeight,
            detailsWide: store.detailsWide,
            sidebarSections: store.sidebarSections,
            defaultSort: store.defaultSort,
            defaultSortDir: store.defaultSortDir,
            smoothScroll: store.smoothScroll,
            startupBehavior: store.startupBehavior,
            savedTabs: store.savedTabs,
            continueLastLocation: store.continueLastLocation,
            lastLocation: store.lastLocation,
            rememberFolderView: store.rememberFolderView,
            folderPrefs: store.folderPrefs,
            pinnedFolders: store.pinnedFolders,
            placesOrder: store.placesOrder,
            recentSearches: store.recentSearches
        }, null, 2);
        Quickshell.execDetached([
            "sh", "-c",
            'mkdir -p "$(dirname "$1")" && printf %s "$2" > "$1.tmp" && mv -f "$1.tmp" "$1"',
            "sh", store.stateFilePath, payload
        ]);
    }

    function addSavedServer(uri: string, label: string, protocol: string, username: string, domain: string): void {
        const clean = String(uri ?? "").trim();
        if (!clean)
            return;
        const next = [];
        next.push({
            uri: clean,
            label: String(label || clean),
            protocol: String(protocol || (clean.startsWith("sftp://") ? "sftp" : "smb")),
            username: String(username ?? ""),
            domain: String(domain ?? "")
        });
        const cur = store.savedServers ?? [];
        for (let i = 0; i < cur.length; i++) {
            if (cur[i] && cur[i].uri !== clean)
                next.push(cur[i]);
        }
        store.savedServers = next.slice(0, 20);
        store.scheduleSave();
    }

    function removeSavedServer(uri: string): void {
        const cur = store.savedServers ?? [];
        const next = [];
        for (let i = 0; i < cur.length; i++) {
            if (cur[i] && cur[i].uri !== uri)
                next.push(cur[i]);
        }
        store.savedServers = next;
        store.scheduleSave();
    }

    function setSidebarSectionOpen(key: string, open: bool): void {
        const next = Object.assign({ places: true, drives: true, network: true }, store.sidebarSections ?? {});
        next[key] = !!open;
        store.sidebarSections = next;
        store.scheduleSave();
    }

    function saveWindowGeometry(w: int, h: int): void {
        if (w < 880 || h < 560)
            return;
        if (store.windowWidth === w && store.windowHeight === h)
            return;
        store.windowWidth = w;
        store.windowHeight = h;
        store.scheduleSave();
    }

    function captureOpenTabs(): void {
        const list = store.tabs ?? [];
        const locs = [];
        for (let i = 0; i < list.length; i++) {
            const t = list[i];
            const p = t && t.panes ? t.panes[t.activePane ?? 0] : null;
            const loc = p && p.history ? p.history[p.idx] : "home";
            if (loc)
                locs.push(String(loc));
        }
        store.savedTabs = locs.slice(0, 12);
    }

    function isPinnedFolder(path: string): bool {
        const clean = store.normalizePath(path);
        return (store.pinnedFolders ?? []).indexOf(clean) >= 0;
    }

    function pinFolder(path: string): void {
        const clean = store.normalizePath(path);
        if (!clean || store.isVirtual(clean))
            return;
        const cur = (store.pinnedFolders ?? []).slice();
        if (cur.indexOf(clean) >= 0)
            return;
        cur.push(clean);
        store.pinnedFolders = cur;
        store.scheduleSave();
    }

    function unpinFolder(path: string): void {
        const clean = store.normalizePath(path);
        const cur = (store.pinnedFolders ?? []).filter(p => p !== clean);
        store.pinnedFolders = cur;
        store.scheduleSave();
    }

    function reorderPlaces(fromId: string, toId: string, currentIds): void {
        if (!fromId || !toId || fromId === toId)
            return;
        const arr = Array.isArray(currentIds) ? currentIds.slice() : [];
        const fi = arr.indexOf(fromId);
        const ti = arr.indexOf(toId);
        if (fi < 0 || ti < 0)
            return;
        const moved = arr.splice(fi, 1)[0];
        arr.splice(ti, 0, moved);
        store.placesOrder = arr;
        store.scheduleSave();
    }

    function addRecentSearch(q: string): void {
        const clean = String(q ?? "").trim();
        if (clean.length < 2)
            return;
        const next = [clean].concat((store.recentSearches ?? []).filter(s => s !== clean)).slice(0, 10);
        store.recentSearches = next;
        store.scheduleSave();
    }

    function clearRecentSearches(): void {
        store.recentSearches = [];
        store.scheduleSave();
    }

    // ── Internal children ───────────────────────────────────────────────
    property FileView _prefsFile: FileView {
        id: prefsFile
        path: store.stateFilePath
        blockLoading: true
        printErrors: false
        onLoaded: store._applyLoadedJson(text())
        onLoadFailed: store.prefsLoaded = true
    }

    property Timer _saveDebounce: Timer {
        id: saveDebounce
        interval: 250
        repeat: false
        onTriggered: store.savePrefs()
    }

    property Timer _toastTimer: Timer {
        id: toastTimer
        interval: 4200
        repeat: false
        onTriggered: store.toast = null
    }

    Component.onCompleted: {
        const initialEnv = String(Quickshell.env("II_FILEMANAGER_INITIAL_PATH") ?? "").trim();
        if (initialEnv.length > 0) {
            const firstTab = store._makeTab(store.normalizePath(initialEnv));
            store.tabs = [firstTab];
            store.activeTabId = firstTab.id;
        } else if (store.continueLastLocation && store.lastLocation.length > 0 && store.lastLocation !== "settings") {
            const firstTab = store._makeTab(store.normalizePath(store.lastLocation));
            store.tabs = [firstTab];
            store.activeTabId = firstTab.id;
        } else if (store.startupBehavior === "restore" && Array.isArray(store.savedTabs) && store.savedTabs.length > 0) {
            const restored = [];
            for (let i = 0; i < store.savedTabs.length; i++)
                restored.push(store._makeTab(store.normalizePath(store.savedTabs[i])));
            store.tabs = restored;
            store.activeTabId = restored[0].id;
        } else {
            const firstTab = store._makeTab("home");
            store.tabs = [firstTab];
            store.activeTabId = firstTab.id;
        }
    }
}
