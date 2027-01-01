pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.functions
import "FileManagerFormat.js" as Fmt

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
    // Width the side sheets and the rail take beside the panes now, and where their slides end
    // (changes when any of them starts sliding).
    property real panesPushOccupied: 0
    property real panesPushTarget: 0
    property bool showHidden: false
    property string defaultView: "grid"       // "grid" | "list"
    property string spaceChart: "rings"       // "rings" | "tiles" on the space:<path> page
    property int defaultTileSize: 146
    property var homeBlocks: defaultHomeBlocks()
    property var trackedRepos: []             // array of absolute folder paths
    property var starredPaths: []             // array of absolute paths
    property var fileTags: ({})               // { path: [tagName, ...] }
    property var folderIcons: ({})            // { path: { icon: "...", hue: "..." } }
    property var savedServers: []             // [{ uri, label, protocol, username, domain, anonymous, pinnedToSidebar }]
    property int windowWidth: 0
    property int windowHeight: 0
    property bool detailsWide: false
    property var sidebarSections: ({ places: true, drives: true, network: true })
    property string defaultSort: "name"       // "name" | "size" | "mtime" | "kind"
    property int defaultSortDir: 1            // 1 (asc) | -1 (desc)
    property bool smoothScroll: true
    property real uiScale: 1.0                // 0.75 .. 1.30 (multiplier over ScreenFitScale auto-fit)
    property real sidebarScale: 1.0           // 0.85 .. 1.35 (proportion/scale for left rail & right details panel)
    property real sidebarWidth: 276           // 200 .. 480, before the scale; dragged by its edge
    property string sidebarDensity: "comfortable" // "comfortable" | "compact" | "dense"
    property bool sidebarClipboard: true      // what is ready to paste, over the trash
    property var dateGroups: ({})             // { path: bool }, the folders where it was chosen
    property var foldedGroups: ({})           // { "path|group": true }, until the app closes
    property bool simpleIcons: false
    onSimpleIconsChanged: FileManagerStyle.simpleIcons = store.simpleIcons
    property bool packIcons: false
    onPackIconsChanged: FileManagerStyle.packIcons = store.packIcons
    property bool searchOnType: false

    function setUiScale(val: real): void {
        const clamped = Math.max(0.75, Math.min(1.30, Math.round(Number(val) * 100) / 100));
        if (Math.abs(store.uiScale - clamped) < 0.001)
            return;
        store.uiScale = clamped;
        store.scheduleSave();
    }

    function setSidebarScale(val: real): void {
        const clamped = Math.max(0.85, Math.min(1.35, Math.round(Number(val) * 100) / 100));
        if (Math.abs(store.sidebarScale - clamped) < 0.001)
            return;
        store.sidebarScale = clamped;
        store.scheduleSave();
    }
    function setSidebarWidth(val: real): void {
        store.sidebarWidth = Math.max(200, Math.min(480, Math.round(val)));
        store.scheduleSave();
    }

    /// Under a header for each date: only the folders where it was turned on.
    function groupsByDate(loc: string): bool {
        return store.dateGroups[loc] ?? false;
    }
    function setGroupsByDate(loc: string, on: bool): void {
        store.dateGroups = Object.assign({}, store.dateGroups, { [loc]: on });
        store.scheduleSave();
    }
    function foldGroup(loc: string, key: string, folded: bool): void {
        store.foldedGroups = Object.assign({}, store.foldedGroups, { [`${loc}|${key}`]: folded });
    }

    /// The view of every folder that has none chosen for itself, the open ones included.
    function setDefaultView(view: string): void {
        const old = store.defaultView;
        store.defaultView = view;
        // Older versions wrote the view down with any other choice about a folder (its order, the
        // size of its tiles), so one equal to the old default was not chosen: let it follow.
        const prefs = {};
        for (const path in store.folderPrefs ?? {}) {
            const pref = Object.assign({}, store.folderPrefs[path]);
            if (pref.view === old)
                delete pref.view;
            if (Object.keys(pref).length > 0)
                prefs[path] = pref;
        }
        store.folderPrefs = prefs;
        store.tabs = (store.tabs ?? []).map(t => Object.assign({}, t, {
            panes: t.panes.map(p => Object.assign({}, p, { view: store._folderPrefPatch(p.history[p.idx]).view ?? view }))
        }));
        store.scheduleSave();
    }
    signal typeToSearchRequested(string ch)
    property string startupBehavior: "home"   // "home" | "restore"
    property bool continueLastLocation: false
    property string lastLocation: ""
    property var savedTabs: []                // array of paths for startup restore
    property bool rememberFolderView: false   // per-folder view/sort/dir/tile memory
    property var folderPrefs: ({})            // { path: { view, sort, dir, tile } }
    property var pinnedFolders: []            // array of absolute folder paths
    property var placesOrder: []              // custom order of Places IDs/paths
    property var recentSearches: []           // up to 10 recent search strings
    property var savedTabHistory: []          // [{ history: [...], idx: n }] per saved tab (session restore)
    property var sidebarGroups: defaultSidebarGroups() // [{ id, title, hidden, custom, order:[], hiddenRows:[], pins:[] }]
    property var sideCollapsedRows: [] // keys of sidebar tree rows (drives, partitions) folded shut
    property var smartFolders: defaultSmartFolders()   // [{ id: "smart:...", name, icon, hue, scope, recursive, includeFolders, conds: [{ id, field, op, value }] }]
    property var workspaces: defaultWorkspaces()       // [{ id, name, desc, icon, hue, items:[], columns:[], notes }]
    property var rules: defaultRules()                 // [{ id, name, enabled, event, schedule, folder, recursive, conds:[], actions:[], runsToday, total, last, history:[], hue }]
    property var games: []                             // [{ id, title, source, platform, runner, file, folder, size, playtime, last, hue, genre, appid, launch, fav }]
    property bool onboardingSeen: false                // First-run welcome card & guided tour (opens once)

    // ── Live session UI state ───────────────────────────────────────────
    property string onboardingMode: ""                 // "" | "welcome" | "tour"
    property var tabs: []
    property string activeTabId: ""
    property var activeItems: []              // current active FolderView's visible items
    property var clip: null                   // { paths: [...], op: "copy" | "cut" } | null
    property bool editHome: false
    property bool sideEdit: false
    property string repoSel: ""               // selected repo path/id when loc === "repos"
    property string wsSel: ""                 // selected workspace id when loc === "workspaces"
    property string ruleSel: ""               // selected rule id when loc === "rules"
    property string gameSel: ""               // selected game id when loc === "games"
    property var playingGame: null            // { id, title, since, pid } | null
    property string lensRoot: ""              // selected drive mount when loc === "spacelens"
    property var toast: null                  // { id, text, icon, undoLabel, undoFn } | null
    property bool prefsLoaded: false
    property bool connectServerOpen: false
    property var serverRetry: null              // { uri, username, domain, error } the connect sheet opens filled with
    property string renamingServerUri: ""      // saved server whose name is being edited in the connect sheet
    onConnectServerOpenChanged: {
        if (!store.connectServerOpen)
            store.renamingServerUri = "";
    }
    property bool settingsOpen: false
    property bool openWithOpen: false
    property var openWithItem: null
    property var openWithPaths: []

    function openOpenWith(item, paths): void {
        if (!item && (!Array.isArray(paths) || paths.length === 0))
            return;
        const list = Array.isArray(paths) && paths.length > 0
            ? paths.filter(Boolean)
            : (item && item.path ? [String(item.path)] : []);
        if (list.length === 0)
            return;
        store.openWithItem = item || ({ path: list[0] });
        store.openWithPaths = list;
        store.openWithOpen = true;
    }

    function closeOpenWith(): void {
        store.openWithOpen = false;
        store.openWithItem = null;
        store.openWithPaths = [];
    }
    property var activeRenameInput: null   // live TextInput of the open inline rename
    property string pendingRevealPath: ""  // Phase 14A: select & scroll to item after folder loads
    property bool pendingOpenDetails: false

    // Undo stack for reversible file operations (rename / trash / move / copy / duplicate / create).
    // Session-only by design: an undo callback cannot survive the process that performed the action.
    property var undoStack: []             // [{ label, icon, run }]
    signal undoHistoryChanged()

    // ── Native Linux / Wayland Drag-and-Drop state ──────────────────────
    property bool dragActive: false
    property var dragPaths: []
    property var dragFolderPaths: []
    property string dragLabel: ""
    property string dragSourcePaneId: ""
    property bool dragCopyMode: false
    property bool internalDropHandled: false

    signal dragChipPrepared(int count, string label, bool copyMode)
    signal nativeDragRequested(var paths, string label, string sourcePaneId, bool copyMode, var folderPaths)

    function prepareDragChip(count: int, label: string, copyMode: bool): void {
        store.dragChipPrepared(Math.max(1, count), String(label ?? ""), !!copyMode);
    }

    function startNativeDrag(paths, label: string, sourcePaneId: string, copyMode: bool, folderPaths): void {
        const list = Array.isArray(paths) ? paths.filter(Boolean) : [];
        if (list.length === 0 || store.dragActive)
            return;
        const dirs = Array.isArray(folderPaths) ? folderPaths.filter(Boolean) : [];
        store.nativeDragRequested(list, String(label ?? ""), String(sourcePaneId ?? ""), !!copyMode, dirs);
    }

    // Sequence counter for unique tab/pane/toast IDs
    property int _seq: 1

    signal navigationChanged()
    signal tabSwitched()
    signal detailsVisibilityChanged()
    signal revealRequested(string path)

    // ── Virtual location metadata ───────────────────────────────────────
    readonly property var virtualLocations: ({
        home: { name: "Home", icon: "space_dashboard" },
        recent: { name: "Recent", icon: "schedule" },
        starred: { name: "Starred", icon: "star" },
        trash: { name: "Trash", icon: "delete" },
        repos: { name: "Repositories", icon: "commit" },
        games: { name: "Games", icon: "sports_esports" },
        rules: { name: "Rules", icon: "automation" },
        spacelens: { name: "Space Lens", icon: "donut_large" },
        workspaces: { name: "Workspaces", icon: "workspaces" },
        settings: { name: "Settings", icon: "tune" }
    })

    function defaultSmartFolders(): var {
        const home = FileUtils.trimFileProtocol(Directories.home) || "/home";
        const dl = FileUtils.trimFileProtocol(Directories.downloads) || (home + "/Downloads");
        return [
            {
                id: "smart:recent-downloads",
                name: Translation.tr("Recent downloads · 7d"),
                icon: "download",
                hue: "blue",
                scope: dl,
                recursive: true,
                includeFolders: false,
                conds: [
                    { id: "cd-dl-age", field: "age", op: "newer than", value: "7" }
                ]
            },
            {
                id: "smart:large-files",
                name: Translation.tr("Large files · >100 MB"),
                icon: "weight",
                hue: "amber",
                scope: "everywhere",
                recursive: true,
                includeFolders: false,
                conds: [
                    { id: "cd-lg-sz", field: "size", op: "larger than", value: "100" }
                ]
            },
            {
                id: "smart:recent-docs",
                name: Translation.tr("Documents & PDFs · 30d"),
                icon: "description",
                hue: "rose",
                scope: "everywhere",
                recursive: true,
                includeFolders: false,
                conds: [
                    { id: "cd-doc-type", field: "type", op: "is", value: "Document" },
                    { id: "cd-doc-age", field: "age", op: "newer than", value: "30" }
                ]
            },
            {
                id: "smart:images",
                name: Translation.tr("Images & screenshots"),
                icon: "image",
                hue: "tertiary",
                scope: "everywhere",
                recursive: true,
                includeFolders: false,
                conds: [
                    { id: "cd-img-type", field: "type", op: "is", value: "Image" }
                ]
            }
        ];
    }

    function defaultWorkspaces(): var {
        const home = FileUtils.trimFileProtocol(Directories.home) || "/home";
        const dl = FileUtils.trimFileProtocol(Directories.downloads) || (home + "/Downloads");
        const docs = FileUtils.trimFileProtocol(Directories.documents) || (home + "/Documents");
        return [
            {
                id: "ws-projects",
                name: Translation.tr("Active Projects"),
                desc: Translation.tr("Repositories, specs & assets linked from Projects"),
                icon: "code_blocks",
                hue: "blue",
                items: [home + "/Projects"],
                columns: [
                    { id: "c-p-todo", title: Translation.tr("To do"), cards: [{ id: "k-p-1", title: Translation.tr("Link key project files here"), files: [], due: "", done: false }] },
                    { id: "c-p-doing", title: Translation.tr("In progress"), cards: [] },
                    { id: "c-p-done", title: Translation.tr("Done"), cards: [] }
                ],
                notes: Translation.tr("Files linked here stay in their original folders. Click “Add files” to link any file or folder.")
            },
            {
                id: "ws-downloads",
                name: Translation.tr("Downloads Triage"),
                desc: Translation.tr("Sort incoming files, receipts & archives"),
                icon: "inbox",
                hue: "amber",
                items: [dl],
                columns: [
                    { id: "c-d-todo", title: Translation.tr("To sort"), cards: [{ id: "k-d-1", title: Translation.tr("Review recent downloads"), files: [], due: "", done: false }] },
                    { id: "c-d-doing", title: Translation.tr("In progress"), cards: [] },
                    { id: "c-d-done", title: Translation.tr("Filed"), cards: [] }
                ],
                notes: ""
            },
            {
                id: "ws-docs",
                name: Translation.tr("Documents & Study"),
                desc: Translation.tr("PDFs, notes & references in one context"),
                icon: "school",
                hue: "violet",
                items: [docs],
                columns: [
                    { id: "c-s-todo", title: Translation.tr("Reading"), cards: [] },
                    { id: "c-s-doing", title: Translation.tr("Writing"), cards: [] },
                    { id: "c-s-done", title: Translation.tr("Completed"), cards: [] }
                ],
                notes: ""
            }
        ];
    }

    function defaultRules(): var {
        const home = FileUtils.trimFileProtocol(Directories.home) || "/home";
        const dl = FileUtils.trimFileProtocol(Directories.downloads) || (home + "/Downloads");
        const pics = FileUtils.trimFileProtocol(Directories.pictures) || (home + "/Pictures");
        const docs = FileUtils.trimFileProtocol(Directories.documents) || (home + "/Documents");
        return [
            {
                id: "rule-sort-images",
                name: Translation.tr("Sort downloaded images → Pictures"),
                enabled: false,
                event: "added",
                schedule: { freq: "daily", day: "Mon", time: "21:00" },
                folder: dl,
                recursive: false,
                conds: [{ id: "rc-img-1", field: "type", op: "is", value: "Image" }],
                actions: [{ id: "ac-img-1", kind: "move", arg: pics }],
                runsToday: 0,
                total: 0,
                last: 0,
                history: [],
                hue: "tertiary"
            },
            {
                id: "rule-sort-docs",
                name: Translation.tr("Organize PDFs & Docs → Documents"),
                enabled: false,
                event: "added",
                schedule: { freq: "daily", day: "Mon", time: "21:00" },
                folder: dl,
                recursive: false,
                conds: [{ id: "rc-doc-1", field: "type", op: "is", value: "Document" }],
                actions: [{ id: "ac-doc-1", kind: "move", arg: docs }],
                runsToday: 0,
                total: 0,
                last: 0,
                history: [],
                hue: "blue"
            },
            {
                id: "rule-clean-screenshots",
                name: Translation.tr("Auto-delete old screenshots (>15d)"),
                enabled: false,
                event: "schedule",
                schedule: { freq: "daily", day: "Mon", time: "22:00" },
                folder: pics + "/Screenshots",
                recursive: false,
                conds: [
                    { id: "rc-shot-1", field: "type", op: "is", value: "Image" },
                    { id: "rc-shot-2", field: "age", op: "older than", value: "15" }
                ],
                actions: [{ id: "ac-shot-1", kind: "trash", arg: "" }],
                runsToday: 0,
                total: 0,
                last: 0,
                history: [],
                hue: "rose"
            },
            {
                id: "rule-clean-installers",
                name: Translation.tr("Clean old installers (>14d)"),
                enabled: false,
                event: "schedule",
                schedule: { freq: "weekly", day: "Sun", time: "22:00" },
                folder: dl,
                recursive: false,
                conds: [
                    { id: "rc-inst-1", field: "ext", op: "is", value: "appimage, deb, rpm, iso, exe" },
                    { id: "rc-inst-2", field: "age", op: "older than", value: "14" }
                ],
                actions: [{ id: "ac-inst-1", kind: "trash", arg: "" }],
                runsToday: 0,
                total: 0,
                last: 0,
                history: [],
                hue: "rose"
            },
            {
                id: "rule-tag-large",
                name: Translation.tr("Tag large downloads (>100 MB)"),
                enabled: false,
                event: "manual",
                schedule: { freq: "daily", day: "Mon", time: "21:00" },
                folder: dl,
                recursive: true,
                conds: [{ id: "rc-lg-1", field: "size", op: "larger than", value: "100" }],
                actions: [
                    { id: "ac-lg-1", kind: "tag", arg: "Large" },
                    { id: "ac-lg-2", kind: "notify", arg: "Large files tagged in Downloads" }
                ],
                runsToday: 0,
                total: 0,
                last: 0,
                history: [],
                hue: "amber"
            }
        ];
    }

    function defaultSidebarGroups(): var {
        return [
            { id: "quick", title: "Quick", hidden: true, custom: false, order: [], hiddenRows: [], pins: [] },
            { id: "hubs", title: "Hubs", hidden: true, custom: false, order: [], hiddenRows: [], pins: [] },
            { id: "workspaces", title: "Workspaces", hidden: true, custom: false, order: [], hiddenRows: [], pins: [] },
            { id: "smart", title: "Smart folders", hidden: true, custom: false, order: [], hiddenRows: [], pins: [] },
            { id: "github", title: "GitHub", hidden: true, custom: false, order: [], hiddenRows: [], pins: [] },
            { id: "places", title: "Places", hidden: false, custom: false, order: [], hiddenRows: [], pins: [] },
            { id: "drives", title: "Drives", hidden: false, custom: false, order: [], hiddenRows: [], pins: [] },
            { id: "devices", title: "Devices", hidden: false, custom: false, order: [], hiddenRows: [], pins: [] },
            { id: "network", title: "Network & cloud", hidden: false, custom: false, order: [], hiddenRows: [], pins: [] }
        ];
    }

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
        const base = {
            id: store._newId("p"),
            history: [target],
            idx: 0,
            sel: [],
            anchor: "",
            view: store.defaultView,
            tile: store.defaultTileSize,
            sort: store.defaultSort || "name",
            dir: store.defaultSortDir === -1 ? -1 : 1,
            filter: "all",
            query: "",
            renaming: "",
            scrollY: 0
        };
        return Object.assign(base, store._folderPrefPatch(target));
    }

    function _makeTab(loc: string): var {
        return {
            id: store._newId("t"),
            panes: [store._makePane(loc)],
            active: 0
        };
    }

    // Rebuild tabs from persisted per-pane history so Back/Forward still work after a restart.
    function _restoreTabsFromHistory(entries): var {
        const out = [];
        const arr = Array.isArray(entries) ? entries : [];
        for (let i = 0; i < arr.length && out.length < 12; i++) {
            const e = arr[i];
            let hist = (e && Array.isArray(e.history)) ? e.history.slice() : [];
            const clean = [];
            for (let j = 0; j < hist.length; j++) {
                const h = String(hist[j] ?? "");
                if (h.length > 0)
                    clean.push(h);
            }
            hist = clean.slice(-50);
            if (hist.length === 0)
                hist = ["home"];
            let idx = Number(e && e.idx);
            if (!isFinite(idx))
                idx = hist.length - 1;
            idx = Math.max(0, Math.min(Math.round(idx), hist.length - 1));
            const t = store._makeTab(hist[idx]);
            t.panes[0].history = hist;
            t.panes[0].idx = idx;
            out.push(t);
        }
        return out;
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
        return key.startsWith("tag:") || key.startsWith("smart:") || key.startsWith("space:") || !!store.virtualLocations[key];
    }

    function findSmartFolder(id: string): var {
        const key = String(id ?? "");
        const list = store.smartFolders ?? [];
        for (let i = 0; i < list.length; i++) {
            if (list[i] && list[i].id === key)
                return list[i];
        }
        return null;
    }

    /// Mount -> the name of the drive, phone or server there, as the sidebar shows it: the folder
    /// itself is often a number or an address. A server the user renamed goes by that name.
    readonly property var rootNames: {
        const named = {};
        for (const srv of Fmt.asList(store.savedServers))
            if (srv?.uri && srv.renamed && srv.label)
                named[Fmt.serverKey(srv.uri)] = srv;
        const out = {};
        for (const r of FileManagerService.roots ?? []) {
            const mount = String(r.mount ?? "").replace(/\/+$/, "");
            if (!mount)
                continue;
            const srv = r.type === "network" && r.uri ? named[Fmt.serverKey(r.uri)] : undefined;
            out[mount] = String(srv?.label || r.label || mount.split("/").pop());
            // An address with a folder in it opens there, not at the top of the server.
            const inside = srv && !/^smb:/i.test(srv.uri) ? String(srv.uri).replace(/^\w+:\/\/[^\/]+\/*|\/+$/g, "") : "";
            if (inside)
                out[`${mount}/${decodeURIComponent(inside)}`] = out[mount];
        }
        return out;
    }

    function locationLabel(loc: string): string {
        const key = String(loc ?? "");
        if (key.startsWith("tag:"))
            return `${key.slice(4)} · tagged`;
        if (key.startsWith("smart:")) {
            const sf = store.findSmartFolder(key);
            return sf ? String(sf.name || "Smart folder") : "Smart folder";
        }
        if (key.startsWith("space:"))
            return Translation.tr("Space in %1").arg(store.locationLabel(key.slice(6)));
        if (store.virtualLocations[key])
            return store.virtualLocations[key].name;
        if (key === "/" || key.length === 0)
            return "/";
        if (key === store.homePath)
            return "Home folder";
        const trimmed = key.replace(/\/+$/, "");
        if (store.rootNames[trimmed])
            return store.rootNames[trimmed];
        const slash = trimmed.lastIndexOf("/");
        return slash >= 0 ? trimmed.slice(slash + 1) : trimmed;
    }

    function locationIcon(loc: string): string {
        const key = String(loc ?? "");
        if (key.startsWith("smart:")) {
            const sf = store.findSmartFolder(key);
            return sf ? String(sf.icon || "folder_special") : "folder_special";
        }
        if (key.startsWith("space:"))
            return "donut_large";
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
        const prefs = store.folderPrefs?.[loc] ?? {};
        const patch = {
            view: store.defaultView,
            sort: store.defaultSort,
            dir: store.defaultSortDir,
            tile: store.defaultTileSize
        };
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

    // ── Path helpers & reversible operation stack ───────────────────────
    function _baseName(path: string): string {
        const s = String(path ?? "").replace(/\/+$/, "");
        if (!s || s === "/")
            return "/";
        const idx = s.lastIndexOf("/");
        return idx >= 0 ? s.slice(idx + 1) : s;
    }

    function _parentDir(path: string): string {
        const s = String(path ?? "").replace(/\/+$/, "");
        const idx = s.lastIndexOf("/");
        return idx <= 0 ? "/" : s.slice(0, idx);
    }

    function _notifyParents(paths): void {
        const seen = {};
        const list = Array.isArray(paths) ? paths : [];
        for (let i = 0; i < list.length; i++) {
            const par = store._parentDir(list[i]);
            if (!seen[par]) {
                seen[par] = true;
                FileManagerService.directoryMutated(par);
            }
        }
    }

    function pushUndo(label: string, icon: string, runFn): void {
        if (typeof runFn !== "function")
            return;
        const stack = (store.undoStack ?? []).slice();
        stack.push({ label: String(label ?? ""), icon: String(icon ?? ""), run: runFn });
        store.undoStack = stack.slice(-24);
        store.undoHistoryChanged();
    }

    function undo(): void {
        const stack = (store.undoStack ?? []).slice();
        if (stack.length === 0) {
            store.showToast(Translation.tr("Nothing to undo"), "undo", "", null);
            return;
        }
        const entry = stack.pop();
        store.undoStack = stack;
        store.undoHistoryChanged();
        try {
            entry.run();
        } catch (e) {
            store.showToast(Translation.tr("Undo failed"), "error", "", null);
        }
    }

    function recordRename(oldPath: string, newPath: string, oldName: string): void {
        const op = String(oldPath ?? "");
        const np = String(newPath ?? "");
        const nm = String(oldName ?? "");
        if (!op || !np)
            return;
        store.pushUndo(Translation.tr("Rename"), "drive_file_rename_outline", () => {
            FileManagerService.renameItem(np, nm, res => {
                if (res && res.ok) {
                    store._notifyParents([op, np]);
                    store.showToast(Translation.tr("Rename undone"), "undo", "", null);
                } else {
                    store.showToast(String(res?.error ?? Translation.tr("Undo failed")), "error", "", null);
                }
            });
        });
    }

    function recordBatchRename(renamedPairs): void {
        const list = Array.isArray(renamedPairs) ? renamedPairs.slice() : [];
        if (list.length === 0)
            return;
        store.pushUndo(Translation.tr("Batch rename"), "drive_file_rename_outline", () => {
            const reversePairs = [];
            for (let i = list.length - 1; i >= 0; i--) {
                if (list[i]?.to && list[i]?.from)
                    reversePairs.push({ from: list[i].to, to: list[i].from });
            }
            FileManagerService.batchRename(reversePairs, res => {
                if (res && res.ok) {
                    store.showToast(Translation.tr("Batch rename undone"), "undo", "", null);
                } else {
                    store.showToast(String(res?.error ?? Translation.tr("Undo failed")), "error", "", null);
                }
            });
        });
    }

    function recordTrash(paths): void {
        const list = [];
        const src = Array.isArray(paths) ? paths : [];
        for (let i = 0; i < src.length; i++) {
            const p = String(src[i] ?? "");
            if (p.length > 0)
                list.push(p);
        }
        if (list.length === 0)
            return;
        store.pushUndo(Translation.tr("Move to trash"), "delete", () => {
            // Resolve current XDG Trash names at undo time — never fabricated.
            FileManagerService.loadTrash(res => {
                const items = (res && Array.isArray(res.items)) ? res.items : [];
                const names = [];
                for (let i = 0; i < items.length; i++) {
                    const orig = String(items[i]?.origPath ?? "");
                    const tn = String(items[i]?.trashName ?? "");
                    if (tn.length > 0 && list.indexOf(orig) >= 0)
                        names.push(tn);
                }
                if (names.length === 0) {
                    store.showToast(Translation.tr("Undo unavailable: item is no longer in trash"), "error", "", null);
                    return;
                }
                FileManagerService.restoreTrash(names, rr => {
                    if (rr && rr.ok) {
                        store._notifyParents(list);
                        FileManagerService.directoryMutated("trash");
                        store.showToast(Translation.tr("Trash undone"), "restore_from_trash", "", null);
                    } else {
                        store.showToast(String(rr?.error ?? Translation.tr("Undo failed")), "error", "", null);
                    }
                });
            });
        });
    }

    function recordCreated(paths, label: string): void {
        const list = [];
        const src = Array.isArray(paths) ? paths : [];
        for (let i = 0; i < src.length; i++) {
            const p = String(src[i] ?? "");
            if (p.length > 0)
                list.push(p);
        }
        if (list.length === 0)
            return;
        store.pushUndo(String(label || Translation.tr("Create")), "file_copy", () => {
            // Undo of a create/copy/duplicate is a real, reversible move to XDG Trash.
            FileManagerService.trashItems(list, res => {
                if (res && res.ok) {
                    store._notifyParents(list);
                    FileManagerService.directoryMutated("trash");
                    store.showToast(Translation.tr("Creation undone"), "undo", "", null);
                } else {
                    store.showToast(String(res?.error ?? Translation.tr("Undo failed")), "error", "", null);
                }
            });
        });
    }

    function recordMove(sourcePaths, destDir: string, destPaths): void {
        const src = Array.isArray(sourcePaths) ? sourcePaths : [];
        const created = Array.isArray(destPaths) ? destPaths : [];
        if (created.length === 0)
            return;
        store.pushUndo(Translation.tr("Move"), "drive_file_move", () => {
            const groups = {};
            for (let i = 0; i < created.length; i++) {
                const dp = String(created[i] ?? "");
                if (!dp)
                    continue;
                const base = store._baseName(dp);
                let back = "";
                for (let j = 0; j < src.length; j++) {
                    if (store._baseName(src[j]) === base) {
                        back = store._parentDir(src[j]);
                        break;
                    }
                }
                if (!back)
                    back = src.length > 0 ? store._parentDir(src[0]) : "/";
                if (!groups[back])
                    groups[back] = [];
                groups[back].push(dp);
            }
            const dests = [];
            for (const key in groups)
                dests.push(key);
            let pending = dests.length;
            let failed = false;
            const notify = [];
            for (let i = 0; i < dests.length; i++) {
                const backDir = dests[i];
                const paths = groups[backDir];
                for (let j = 0; j < paths.length; j++)
                    notify.push(paths[j]);
                FileManagerService.moveItems(paths, backDir, res => {
                    if (!(res && res.ok))
                        failed = true;
                    pending -= 1;
                    if (pending === 0) {
                        if (failed) {
                            store.showToast(Translation.tr("Undo failed"), "error", "", null);
                        } else {
                            store._notifyParents(notify);
                            store.showToast(Translation.tr("Move undone"), "undo", "", null);
                        }
                    }
                });
            }
        });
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

    function _parentOfPath(p: string): string {
        const clean = store.normalizePath(p);
        if (clean.length === 0 || store.isVirtual(clean))
            return clean || "home";
        if (clean === "/")
            return "/";
        const trimmed = clean.endsWith("/") ? clean.slice(0, -1) : clean;
        const sl = trimmed.lastIndexOf("/");
        return sl <= 0 ? "/" : trimmed.slice(0, sl);
    }

    function revealItem(targetPath: string, openDetails: bool): void {
        const clean = store.normalizePath(targetPath);
        if (clean.length === 0)
            return;
        if (store.isVirtual(clean)) {
            store.navigate(clean);
            if (openDetails) {
                store.detailsMode = "pinned";
                store.detailsVisibilityChanged();
            }
            return;
        }
        const parentDir = store._parentOfPath(clean);
        store.pendingRevealPath = clean;
        store.pendingOpenDetails = !!openDetails;
        if (openDetails && store.detailsMode !== "pinned") {
            store.detailsMode = "pinned";
            store.detailsVisibilityChanged();
        }
        const curLoc = store.activeLoc;
        if (curLoc === parentDir) {
            store.revealRequested(clean);
        } else {
            store.navigate(parentDir);
        }
    }

    function back(paneIndex): void {
        store._updatePane(p => {
            if (p.idx <= 0)
                return p;
            const nextIdx = p.idx - 1;
            const target = p.history[nextIdx] || "home";
            const prefPatch = store._folderPrefPatch(target);
            return Object.assign({}, p, prefPatch, { idx: nextIdx, sel: [], query: "", renaming: "" });
        }, paneIndex);
        store.navigationChanged();
    }

    function forward(paneIndex): void {
        store._updatePane(p => {
            if (p.idx >= p.history.length - 1)
                return p;
            const nextIdx = p.idx + 1;
            const target = p.history[nextIdx] || "home";
            const prefPatch = store._folderPrefPatch(target);
            return Object.assign({}, p, prefPatch, { idx: nextIdx, sel: [], query: "", renaming: "" });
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
            const prefPatch = store._folderPrefPatch(parent);
            return Object.assign({}, p, prefPatch, {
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
            if (patch.query !== undefined && String(patch.query ?? "").trim() !== String(p.query ?? "").trim()) {
                merged.sel = [];
                merged.anchor = "";
            }
            targetLoc = merged.history[merged.idx] ?? "";
            nextPaneState = merged;
            return merged;
        }, paneIndex);
        let dirty = false;
        const hasViewPatch = !!(patch && (patch.view !== undefined || patch.sort !== undefined || patch.dir !== undefined || patch.tile !== undefined));
        const savePerFolder = store.rememberFolderView && targetLoc && !store.isVirtual(targetLoc) && nextPaneState && hasViewPatch;
        if (savePerFolder) {
            const copy = Object.assign({}, store.folderPrefs ?? {});
            // Only what was chosen: the rest goes on following the defaults.
            const pref = Object.assign({}, copy[targetLoc]);
            for (const key of ["view", "sort", "dir", "tile"])
                if (patch[key] !== undefined)
                    pref[key] = patch[key];
            copy[targetLoc] = pref;
            store.folderPrefs = copy;
            dirty = true;
        } else if (hasViewPatch) {
            if (patch.view !== undefined)
                store.defaultView = patch.view;
            if (patch.tile !== undefined)
                store.defaultTileSize = patch.tile;
            if (patch.sort !== undefined)
                store.defaultSort = patch.sort;
            if (patch.dir !== undefined)
                store.defaultSortDir = patch.dir;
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

    property var _closedTabs: []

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
            if (list[i].id === tabId) {
                idx = i;
                const p = list[i].panes?.[list[i].active ?? 0];
                const loc = p ? p.history?.[p.idx ?? 0] : "";
                if (loc)
                    store._closedTabs = (store._closedTabs ?? []).concat([loc]).slice(-12);
            } else {
                next.push(list[i]);
            }
        }
        store.tabs = next;
        if (store.activeTabId === tabId)
            store.activeTabId = next[Math.max(0, idx - 1)].id;
        store.tabSwitched();
    }

    function reopenClosedTab(): void {
        const stack = (store._closedTabs ?? []).slice();
        if (stack.length === 0)
            return;
        const loc = stack.pop();
        store._closedTabs = stack;
        store.newTab(String(loc || "home"));
    }

    function switchTab(tabId: string): void {
        if (store.activeTabId === tabId)
            return;
        store.activeTabId = tabId;
        store.tabSwitched();
    }

    function cycleTab(delta: int): void {
        const list = store.tabs ?? [];
        if (list.length <= 1)
            return;
        let cur = 0;
        for (let i = 0; i < list.length; i++) {
            if (list[i].id === store.activeTabId) { cur = i; break; }
        }
        const nextIdx = (cur + delta + list.length) % list.length;
        store.switchTab(list[nextIdx].id);
    }

    function switchTabIndex(oneBasedIdx: int): void {
        const list = store.tabs ?? [];
        if (list.length === 0)
            return;
        const idx = oneBasedIdx === 9 ? (list.length - 1) : Math.min(list.length - 1, Math.max(0, oneBasedIdx - 1));
        if (idx >= 0 && idx < list.length)
            store.switchTab(list[idx].id);
    }

    function toggleFocusOtherPane(): void {
        const tab = store.activeTab;
        if (!tab || !tab.panes || tab.panes.length < 2)
            return;
        store.focusPane(tab.active === 0 ? 1 : 0);
        store.navigationChanged();
    }

    function toggleSidebar(): void {
        store.railCollapsed = !store.railCollapsed;
        store.scheduleSave();
    }

    function toggleDetailsPanel(): void {
        store.setDetails(store.detailsVisible ? "off" : "pinned");
    }

    function adjustTileSize(delta: int): void {
        const p = store.activePane;
        if (!p) return;
        const cur = Number(p.tile ?? store.defaultTileSize ?? 144);
        const next = delta === 0 ? (store.defaultTileSize || 144) : Math.max(88, Math.min(240, cur + delta));
        store.setPane({ tile: next });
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

    // Phase 15 lazy modal / sheet states (0 RAM when closed)
    property bool batchRenameOpen: false
    property var batchRenameItems: []

    function openBatchRename(items): void {
        const list = Array.isArray(items) ? items.slice() : [];
        if (list.length < 2)
            return;
        store.batchRenameItems = list;
        store.batchRenameOpen = true;
    }

    function closeBatchRename(): void {
        store.batchRenameOpen = false;
        store.batchRenameItems = [];
    }

    function setClip(paths, op: string): void {
        const list = Array.isArray(paths) ? paths.filter(Boolean) : [];
        if (list.length === 0)
            return;
        const mode = op === "cut" ? "cut" : "copy";
        store.clip = { paths: list, op: mode, at: Date.now() };
        FileManagerService.syncSystemClipboard(list, mode);
        store.showToast(
            `${list.length} ${list.length === 1 ? "item" : "items"} ${mode === "cut" ? "cut" : "copied"}`,
            mode === "cut" ? "content_cut" : "content_copy",
            "",
            null
        );
    }

    /// Takes what another app put on the clipboard since, files or not. Called when the window is
    /// back in front, so Paste and the sidebar never offer something that is no longer there.
    function refreshClip(): void {
        if (Date.now() - (store.clip?.at ?? 0) < 1500)
            return; // ours is still on its way there
        FileManagerService.readSystemClipboard("", res => {
            const paths = res?.ok && res.kind === "files" ? Fmt.asList(res.paths).map(String) : [];
            const mine = Fmt.asList(store.clip?.paths);
            if (paths.join("\n") === mine.join("\n"))
                return;
            store.clip = paths.length > 0 ? { paths: paths, op: res.op === "cut" ? "cut" : "copy", at: 0 } : null;
        });
    }

    function clearClip(): void {
        store.clip = null;
    }

    // Open a storage root, mounting it first when needed (block device or ii-link phone).
    function openOrMountRoot(entry, paneIndex): void {
        if (!entry)
            return;
        const isMounted = entry.mounted !== false && String(entry.mount ?? "").length > 0;
        if (isMounted) {
            store.navigate(String(entry.mount ?? "/"), paneIndex);
        } else if (entry.iiLinkDev) {
            const dev = String(entry.iiLinkDev);
            const lbl = String(entry.label ?? dev);
            store.showToast(Translation.tr("Connecting to %1…").arg(lbl), "smartphone", "", null);
            FileManagerService.mountIiLinkPhone(dev, res => {
                if (res && res.ok && res.mount) {
                    store.navigate(String(res.mount), paneIndex);
                    store.showToast(Translation.tr("Connected to %1").arg(lbl), "smartphone", "", null);
                } else {
                    store.showToast(String(res?.error ?? Translation.tr("Could not connect to %1").arg(lbl)), "error", "", null);
                }
            });
        } else if (entry.device) {
            const dev = String(entry.device);
            const lbl = String(entry.label ?? dev);
            store.showToast(Translation.tr("Mounting %1…").arg(lbl), "hard_drive", "", null);
            FileManagerService.mountDevice(dev, res => {
                if (res && res.ok && res.mount) {
                    store.navigate(String(res.mount), paneIndex);
                    store.showToast(Translation.tr("Mounted %1").arg(lbl), "check_circle", "", null);
                } else {
                    store.showToast(String(res?.error ?? Translation.tr("Failed to mount %1").arg(lbl)), "error", "", null);
                }
            });
        }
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
        if (parsed.spaceChart === "rings" || parsed.spaceChart === "tiles")
            store.spaceChart = parsed.spaceChart;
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
        if (typeof parsed.uiScale === "number" && parsed.uiScale >= 0.75 && parsed.uiScale <= 1.30)
            store.uiScale = Math.round(parsed.uiScale * 100) / 100;
        if (typeof parsed.sidebarScale === "number" && parsed.sidebarScale >= 0.85 && parsed.sidebarScale <= 1.35)
            store.sidebarScale = Math.round(parsed.sidebarScale * 100) / 100;
        if (parsed.sidebarWidth >= 200 && parsed.sidebarWidth <= 480)
            store.sidebarWidth = parsed.sidebarWidth;
        if (["comfortable", "compact", "dense"].includes(parsed.sidebarDensity))
            store.sidebarDensity = parsed.sidebarDensity;
        if (typeof parsed.sidebarClipboard === "boolean")
            store.sidebarClipboard = parsed.sidebarClipboard;
        if (parsed.dateGroups && typeof parsed.dateGroups === "object")
            store.dateGroups = parsed.dateGroups;
        if (typeof parsed.simpleIcons === "boolean")
            store.simpleIcons = parsed.simpleIcons;
        if (typeof parsed.packIcons === "boolean")
            store.packIcons = parsed.packIcons;
        if (typeof parsed.searchOnType === "boolean")
            store.searchOnType = parsed.searchOnType;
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
        if (Array.isArray(parsed.savedTabHistory))
            store.savedTabHistory = parsed.savedTabHistory;
        if (Array.isArray(parsed.sidebarGroups) && parsed.sidebarGroups.length > 0)
            store.sidebarGroups = store._mergeSidebarGroups(parsed.sidebarGroups);
        if (Array.isArray(parsed.sideCollapsedRows))
            store.sideCollapsedRows = parsed.sideCollapsedRows.map(k => String(k));
        if (Array.isArray(parsed.smartFolders) && parsed.smartFolders.length > 0) {
            const dl = FileUtils.trimFileProtocol(Directories.downloads) || ((FileUtils.trimFileProtocol(Directories.home) || "/home") + "/Downloads");
            store.smartFolders = parsed.smartFolders.map(sf => {
                if (sf && sf.id === "smart:recent-downloads" && (!sf.scope || sf.scope === "everywhere"))
                    return Object.assign({}, sf, { scope: dl });
                return sf;
            });
        } else {
            store.smartFolders = store.defaultSmartFolders();
        }
        if (Array.isArray(parsed.workspaces) && parsed.workspaces.length > 0)
            store.workspaces = parsed.workspaces;
        else
            store.workspaces = store.defaultWorkspaces();
        if (Array.isArray(parsed.rules) && parsed.rules.length > 0)
            store.rules = parsed.rules;
        else
            store.rules = store.defaultRules();
        if (Array.isArray(parsed.games))
            store.games = parsed.games;
        if (Array.isArray(parsed.hiddenGames))
            store.hiddenGames = parsed.hiddenGames;
        if (typeof parsed.onboardingSeen === "boolean")
            store.onboardingSeen = parsed.onboardingSeen;
        store.prefsLoaded = true;
        if (!store.onboardingSeen && store.onboardingMode === "")
            store.onboardingMode = "welcome";

        // If Component.onCompleted already mounted the default "home" tab before FileView loaded,
        // apply continueLastLocation now so the app reopens in the last visited folder/page,
        // including its previously saved pages (Back/Forward history).
        const initialEnv = String(Quickshell.env("II_FM_INITIAL_PATH") ?? Quickshell.env("II_FILEMANAGER_INITIAL_PATH") ?? "").trim();
        const selectEnv = String(Quickshell.env("II_FM_SELECT_PATH") ?? "").trim();
        if (initialEnv.length === 0 && selectEnv.length === 0 && store.continueLastLocation && store.lastLocation.length > 0 && store.lastLocation !== "settings") {
            const list = store.tabs ?? [];
            if (list.length === 1 && list[0].panes && list[0].panes.length === 1) {
                const p0 = list[0].panes[0];
                if (p0.history && p0.history.length === 1 && p0.history[0] === "home") {
                    const entries = (store.savedTabHistory ?? []).length > 0
                        ? store.savedTabHistory
                        : [{ history: [store.normalizePath(store.lastLocation)], idx: 0 }];
                    const restored = store._restoreTabsFromHistory(entries);
                    if (restored.length > 0) {
                        store.tabs = restored;
                        store.activeTabId = restored[0].id;
                        store.navigationChanged();
                        return;
                    }
                }
            }
        }

        // Apply saved per-folder preferences to any already-mounted real folder panes (e.g. launched via II_FM_INITIAL_PATH).
        if ((store.tabs ?? []).length > 0) {
            const list = store.tabs;
            let changed = false;
            const nextTabs = [];
            for (let i = 0; i < list.length; i++) {
                const t = list[i];
                const nextPanes = [];
                for (let j = 0; j < (t.panes ?? []).length; j++) {
                    const p = t.panes[j];
                    const curLoc = (p.history && p.history.length > 0)
                        ? p.history[Math.max(0, Math.min(p.idx ?? 0, p.history.length - 1))]
                        : "home";
                    // The tab was made before the preferences were read, with the built-in ones.
                    const patch = Object.assign({ view: store.defaultView, tile: store.defaultTileSize, sort: store.defaultSort, dir: store.defaultSortDir }, store._folderPrefPatch(curLoc));
                    if (Object.keys(patch).length > 0) {
                        nextPanes.push(Object.assign({}, p, patch));
                        changed = true;
                    } else {
                        nextPanes.push(p);
                    }
                }
                nextTabs.push({ id: t.id, panes: nextPanes, active: t.active });
            }
            if (changed)
                store.tabs = nextTabs;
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
            spaceChart: store.spaceChart,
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
            uiScale: store.uiScale,
            sidebarScale: store.sidebarScale,
            sidebarWidth: store.sidebarWidth,
            sidebarDensity: store.sidebarDensity,
            sidebarClipboard: store.sidebarClipboard,
            dateGroups: store.dateGroups,
            simpleIcons: store.simpleIcons,
            packIcons: store.packIcons,
            searchOnType: store.searchOnType,
            startupBehavior: store.startupBehavior,
            savedTabs: store.savedTabs,
            continueLastLocation: store.continueLastLocation,
            lastLocation: store.lastLocation,
            rememberFolderView: store.rememberFolderView,
            folderPrefs: store.folderPrefs,
            pinnedFolders: store.pinnedFolders,
            placesOrder: store.placesOrder,
            recentSearches: store.recentSearches,
            savedTabHistory: store.savedTabHistory,
            sidebarGroups: store.sidebarGroups,
            sideCollapsedRows: store.sideCollapsedRows,
            smartFolders: store.smartFolders,
            workspaces: store.workspaces,
            rules: store.rules,
            games: store.games,
            hiddenGames: store.hiddenGames,
            onboardingSeen: store.onboardingSeen
        }, null, 2);
        Quickshell.execDetached([
            "sh", "-c",
            'mkdir -p "$(dirname "$1")" && printf %s "$2" > "$1.tmp" && mv -f "$1.tmp" "$1"',
            "sh", store.stateFilePath, payload
        ]);
    }

    function _detectServerProtocol(uri: string): string {
        const low = String(uri ?? "").trim().toLowerCase();
        if (low.startsWith("ftps://") || low.startsWith("ftpis://"))
            return "ftps";
        if (low.startsWith("ftp://"))
            return "ftp";
        if (low.startsWith("sftp://"))
            return "sftp";
        return "smb";
    }

    function addSavedServer(uri: string, label: string, protocol: string, username: string, domain: string, pinnedToSidebar, anonymous): void {
        const clean = String(uri ?? "").trim();
        if (!clean)
            return;
        const cur = store.savedServers ?? [];
        let prev = null;
        for (let i = 0; i < cur.length; i++) {
            if (cur[i] && cur[i].uri === clean) {
                prev = cur[i];
                break;
            }
        }
        const next = [];
        // A name the user gave the server survives reconnecting through it.
        const renamed = Boolean(prev?.renamed) && String(prev?.label ?? "").length > 0;
        next.push({
            uri: clean,
            label: renamed ? String(prev.label) : String(label || clean),
            renamed: renamed,
            protocol: String(protocol || store._detectServerProtocol(clean)),
            username: String(username ?? ""),
            domain: String(domain ?? ""),
            anonymous: anonymous !== undefined ? Boolean(anonymous) : Boolean(prev?.anonymous),
            pinnedToSidebar: pinnedToSidebar !== undefined ? Boolean(pinnedToSidebar) : Boolean(prev?.pinnedToSidebar)
        });
        for (let i = 0; i < cur.length; i++) {
            if (cur[i] && cur[i].uri !== clean)
                next.push(cur[i]);
        }
        store.savedServers = next.slice(0, 20);
        store.scheduleSave();
    }

    function toggleSavedServerSidebar(uri: string): bool {
        const cur = store.savedServers ?? [];
        const next = [];
        let pinnedNow = false;
        for (let i = 0; i < cur.length; i++) {
            const s = cur[i];
            if (!s)
                continue;
            if (s.uri === uri) {
                pinnedNow = !Boolean(s.pinnedToSidebar);
                next.push(Object.assign({}, s, { pinnedToSidebar: pinnedNow }));
            } else {
                next.push(s);
            }
        }
        store.savedServers = next;
        store.scheduleSave();
        return pinnedNow;
    }

    /**
     * Gives a saved server the user's own name. An empty name goes back to the address,
     * which is what the file manager picks on its own. A server that was never saved
     * (mounted without "Remember") is saved, unpinned, so the name has somewhere to live.
     */
    function renameSavedServer(uri: string, label: string): void {
        const clean = String(uri ?? "").trim();
        if (!clean)
            return;
        const name = String(label ?? "").trim();
        const fallback = clean.replace(/^(smb|sftp|ftps|ftpis|ftp):\/\//i, "");
        const cur = store.savedServers ?? [];
        const next = [];
        let found = false;
        for (let i = 0; i < cur.length; i++) {
            const s = cur[i];
            if (!s)
                continue;
            if (s.uri === clean) {
                found = true;
                next.push(Object.assign({}, s, { label: name || fallback, renamed: name.length > 0 }));
            } else {
                next.push(s);
            }
        }
        if (!found) {
            next.unshift({
                uri: clean,
                label: name || fallback,
                renamed: name.length > 0,
                protocol: store._detectServerProtocol(clean),
                username: "",
                domain: "",
                anonymous: false,
                pinnedToSidebar: false
            });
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
        const history = [];
        for (let i = 0; i < list.length; i++) {
            const t = list[i];
            const activeIdx = Math.max(0, Math.min(t?.active ?? 0, (t?.panes?.length ?? 1) - 1));
            const p = t && t.panes ? t.panes[activeIdx] : null;
            const h = (p && Array.isArray(p.history)) ? p.history.slice(-50) : [];
            const loc = h.length > 0 ? String(h[Math.max(0, Math.min(p.idx ?? 0, h.length - 1))] ?? "home") : "home";
            if (loc)
                locs.push(loc);
            history.push({
                history: h.length > 0 ? h : ["home"],
                idx: h.length > 0 ? Math.max(0, Math.min(p.idx ?? 0, h.length - 1)) : 0
            });
        }
        store.savedTabs = locs.slice(0, 12);
        store.savedTabHistory = history.slice(0, 12);
        store.scheduleSave();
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

    // ── Sidebar Customization (Phase 13A) ───────────────────────────────
    function _mergeSidebarGroups(saved): var {
        const defs = store.defaultSidebarGroups();
        const defMap = {};
        for (let i = 0; i < defs.length; i++)
            defMap[defs[i].id] = defs[i];
        const out = [];
        const seen = {};
        for (let i = 0; i < saved.length; i++) {
            const g = saved[i];
            if (!g || !g.id)
                continue;
            const id = String(g.id);
            seen[id] = true;
            out.push({
                id: id,
                title: String(g.title || (defMap[id] ? defMap[id].title : "Group")),
                hidden: !!g.hidden,
                custom: !!g.custom,
                order: Fmt.asList(g.order).map(k => String(k)),
                hiddenRows: Fmt.asList(g.hiddenRows).map(k => String(k)),
                pins: Fmt.asList(g.pins).map(p => String(p))
            });
        }
        // Ensure any newly introduced built-in groups exist
        for (let i = 0; i < defs.length; i++) {
            if (!seen[defs[i].id])
                out.splice(Math.min(i, out.length), 0, defs[i]);
        }
        return out;
    }

    function setSideEdit(on: bool): void {
        store.sideEdit = !!on;
        if (store.sideEdit && store.railCollapsed)
            store.setRail(false);
    }

    function openOnboardingWelcome(): void {
        store.onboardingMode = "welcome";
    }

    function startOnboardingTour(): void {
        if (!store.onboardingSeen) {
            store.onboardingSeen = true;
            store.savePrefs();
        }
        store.onboardingMode = "tour";
    }

    function dismissOnboarding(returnHome: bool): void {
        const wasTour = store.onboardingMode === "tour";
        store.onboardingSeen = true;
        store.onboardingMode = "";
        if (store.sideEdit)
            store.setSideEdit(false);
        if (wasTour && returnHome)
            store.navigate("home");
        store.savePrefs();
    }

    function patchSideGroup(id: string, patch): void {
        const list = store.sidebarGroups ?? [];
        const next = [];
        for (let i = 0; i < list.length; i++) {
            const g = list[i];
            if (g.id === id)
                next.push(Object.assign({}, g, patch));
            else
                next.push(g);
        }
        store.sidebarGroups = next;
        store.scheduleSave();
    }

    function moveSideGroup(fromId: string, toId: string): void {
        if (!fromId || !toId || fromId === toId)
            return;
        const next = (store.sidebarGroups ?? []).slice();
        let fi = -1;
        let ti = -1;
        for (let i = 0; i < next.length; i++) {
            if (next[i].id === fromId) fi = i;
            if (next[i].id === toId) ti = i;
        }
        if (fi < 0 || ti < 0)
            return;
        const moved = next.splice(fi, 1)[0];
        next.splice(ti, 0, moved);
        store.sidebarGroups = next;
        store.scheduleSave();
    }

    function nudgeSideGroup(id: string, delta: int): void {
        const next = (store.sidebarGroups ?? []).slice();
        let fi = -1;
        for (let i = 0; i < next.length; i++) {
            if (next[i].id === id) {
                fi = i;
                break;
            }
        }
        const ti = fi + delta;
        if (fi < 0 || ti < 0 || ti >= next.length)
            return;
        const moved = next.splice(fi, 1)[0];
        next.splice(ti, 0, moved);
        store.sidebarGroups = next;
        store.scheduleSave();
    }

    function setSideGroupOrder(orderedIds): void {
        orderedIds = Fmt.asList(orderedIds);
        if (orderedIds.length === 0)
            return;
        const cur = (store.sidebarGroups ?? []).slice();
        const byId = {};
        for (let i = 0; i < cur.length; i++)
            byId[String(cur[i].id ?? "")] = cur[i];
        const next = [];
        const seen = {};
        for (let i = 0; i < orderedIds.length; i++) {
            const id = String(orderedIds[i] ?? "");
            if (id && byId[id] && !seen[id]) {
                seen[id] = true;
                next.push(byId[id]);
            }
        }
        for (let i = 0; i < cur.length; i++) {
            const id = String(cur[i].id ?? "");
            if (!seen[id])
                next.push(cur[i]);
        }
        store.sidebarGroups = next;
        store.scheduleSave();
    }

    function addSideGroup(): void {
        const next = (store.sidebarGroups ?? []).slice();
        next.push({
            id: store._newId("sg"),
            title: Translation.tr("New group"),
            hidden: false,
            custom: true,
            order: [],
            hiddenRows: [],
            pins: []
        });
        store.sidebarGroups = next;
        store.scheduleSave();
    }

    function removeSideGroup(id: string): void {
        const next = (store.sidebarGroups ?? []).filter(g => g.id !== id || !g.custom);
        store.sidebarGroups = next;
        store.scheduleSave();
    }

    function toggleSideRow(groupId: string, rowKey: string): void {
        const list = store.sidebarGroups ?? [];
        for (let i = 0; i < list.length; i++) {
            const g = list[i];
            if (g.id !== groupId)
                continue;
            const hr = Fmt.asList(g.hiddenRows).map(k => String(k));
            const idx = hr.indexOf(rowKey);
            if (idx >= 0)
                hr.splice(idx, 1);
            else
                hr.push(rowKey);
            store.patchSideGroup(groupId, { hiddenRows: hr });
            return;
        }
    }

    function toggleSideRowExpanded(rowKey: string): void {
        const next = (store.sideCollapsedRows ?? []).slice();
        const idx = next.indexOf(rowKey);
        if (idx >= 0)
            next.splice(idx, 1);
        else
            next.push(rowKey);
        store.sideCollapsedRows = next;
        store.scheduleSave();
    }

    function nudgeSideRow(groupId: string, rowKey: string, currentKeys, delta: int): void {
        const keys = Array.isArray(currentKeys) ? currentKeys.slice() : [];
        const fi = keys.indexOf(rowKey);
        const ti = fi + delta;
        if (fi < 0 || ti < 0 || ti >= keys.length)
            return;
        const moved = keys.splice(fi, 1)[0];
        keys.splice(ti, 0, moved);
        store.patchSideGroup(groupId, { order: keys });
    }

    function pinFolderToGroup(path: string, groupId: string): void {
        const clean = store.normalizePath(path);
        if (!clean || store.isVirtual(clean))
            return;
        const targetId = String(groupId || "places");
        const list = store.sidebarGroups ?? [];
        for (let i = 0; i < list.length; i++) {
            const g = list[i];
            if (g.id !== targetId)
                continue;
            const pins = Fmt.asList(g.pins).map(p => String(p));
            if (pins.indexOf(clean) < 0) {
                pins.push(clean);
                store.patchSideGroup(targetId, { pins: pins });
            }
            if (targetId === "places")
                store.pinFolder(clean);
            store.showToast(Translation.tr("Pinned %1 to sidebar").arg(store.locationLabel(clean)), "push_pin", "", null);
            return;
        }
    }

    function unpinFolderFromGroup(path: string, groupId: string): void {
        const clean = store.normalizePath(path);
        const targetId = String(groupId || "places");
        const list = store.sidebarGroups ?? [];
        for (let i = 0; i < list.length; i++) {
            const g = list[i];
            if (g.id !== targetId)
                continue;
            const pins = Fmt.asList(g.pins).filter(p => store.normalizePath(p) !== clean);
            store.patchSideGroup(targetId, { pins: pins });
            break;
        }
        if (targetId === "places")
            store.unpinFolder(clean);
        store.showToast(Translation.tr("Unpinned %1").arg(store.locationLabel(clean)), "keep_off", "", null);
    }

    function resetSidebar(): void {
        store.sidebarGroups = store.defaultSidebarGroups();
        store.pinnedFolders = [];
        store.placesOrder = [];
        store.scheduleSave();
        store.showToast(Translation.tr("Sidebar reset to defaults"), "restart_alt", "", null);
    }

    // ── Smart Folders (Phase 13B) ───────────────────────────────────────
    function addSmartFolder(spec, paneIndex): string {
        const id = "smart:" + store._newId("sf").replace(/^sf-/, "");
        const item = {
            id: id,
            name: String(spec?.name || Translation.tr("New smart folder")),
            icon: String(spec?.icon || "folder_special"),
            hue: String(spec?.hue || "violet"),
            scope: String(spec?.scope || "everywhere"),
            conds: Array.isArray(spec?.conds) ? spec.conds.slice() : [
                { id: store._newId("cd"), field: "type", op: "is", value: "Image" }
            ]
        };
        const next = (store.smartFolders ?? []).slice();
        next.push(item);
        store.smartFolders = next;
        store.scheduleSave();
        store.navigate(id, paneIndex);
        return id;
    }

    function patchSmartFolder(id: string, patch): void {
        const list = store.smartFolders ?? [];
        const next = [];
        for (let i = 0; i < list.length; i++) {
            const sf = list[i];
            if (sf && sf.id === id)
                next.push(Object.assign({}, sf, patch));
            else
                next.push(sf);
        }
        store.smartFolders = next;
        store.scheduleSave();
    }

    function deleteSmartFolder(id: string): void {
        store.smartFolders = (store.smartFolders ?? []).filter(sf => sf && sf.id !== id);
        store.scheduleSave();
        if (store.currentLocation === id)
            store.navigate("home");
        store.showToast(Translation.tr("Smart folder deleted"), "delete", "", null);
    }

    // ── Space Lens (Phase 13C) ──────────────────────────────────────────
    function setLensRoot(mountPath: string): void {
        store.lensRoot = String(mountPath ?? "");
    }

    // ── Workspaces (Phase 13D) ──────────────────────────────────────────
    function openWs(id: string, paneIndex): void {
        store.wsSel = String(id ?? "");
        store.navigate("workspaces", paneIndex);
    }

    function addWs(paneIndex): string {
        const hues = ["blue", "amber", "violet", "tertiary", "rose", "primary"];
        const idx = (store.workspaces ?? []).length;
        const id = store._newId("ws");
        const ws = {
            id: id,
            name: Translation.tr("New workspace"),
            desc: Translation.tr("Files, board & notes"),
            icon: "workspaces",
            hue: hues[idx % hues.length],
            items: [],
            columns: [
                { id: store._newId("col"), title: Translation.tr("To do"), cards: [] },
                { id: store._newId("col"), title: Translation.tr("Doing"), cards: [] },
                { id: store._newId("col"), title: Translation.tr("Done"), cards: [] }
            ],
            notes: ""
        };
        store.workspaces = (store.workspaces ?? []).concat([ws]);
        store.scheduleSave();
        store.openWs(id, paneIndex);
        return id;
    }

    function addWsPreset(presetId: string, paneIndex): string {
        const presets = store.defaultWorkspaces();
        let found = null;
        for (let i = 0; i < presets.length; i++) {
            if (presets[i].id === presetId) {
                found = presets[i];
                break;
            }
        }
        if (!found)
            return store.addWs(paneIndex);
        const id = store._newId("ws");
        const ws = Object.assign({}, found, { id: id });
        store.workspaces = (store.workspaces ?? []).concat([ws]);
        store.scheduleSave();
        store.openWs(id, paneIndex);
        return id;
    }

    function patchWs(id: string, patch): void {
        const list = store.workspaces ?? [];
        const next = [];
        for (let i = 0; i < list.length; i++) {
            if (list[i].id === id)
                next.push(Object.assign({}, list[i], patch));
            else
                next.push(list[i]);
        }
        store.workspaces = next;
        store.scheduleSave();
    }

    function deleteWs(id: string): void {
        store.workspaces = (store.workspaces ?? []).filter(w => w && w.id !== id);
        if (store.wsSel === id)
            store.wsSel = "";
        store.scheduleSave();
        store.showToast(Translation.tr("Workspace deleted"), "delete", "", null);
    }

    function addToWs(wsId: string, paths): void {
        const arr = Array.isArray(paths) ? paths.filter(Boolean) : [];
        if (arr.length === 0)
            return;
        const list = store.workspaces ?? [];
        for (let i = 0; i < list.length; i++) {
            if (list[i].id !== wsId)
                continue;
            const cur = (list[i].items ?? []).slice();
            let added = 0;
            for (let j = 0; j < arr.length; j++) {
                const p = store.normalizePath(arr[j]);
                if (p && cur.indexOf(p) < 0) {
                    cur.push(p);
                    added++;
                }
            }
            if (added > 0) {
                store.patchWs(wsId, { items: cur });
                store.showToast(Translation.tr("Linked %1 %2 to workspace").arg(added).arg(added === 1 ? Translation.tr("item") : Translation.tr("items")), "link", "", null);
            }
            return;
        }
    }

    function removeFromWs(wsId: string, path: string): void {
        const list = store.workspaces ?? [];
        for (let i = 0; i < list.length; i++) {
            if (list[i].id !== wsId)
                continue;
            store.patchWs(wsId, { items: (list[i].items ?? []).filter(p => p !== path) });
            return;
        }
    }

    function addWsCard(wsId: string, colId: string, title: string): void {
        const t = String(title ?? "").trim();
        if (!t)
            return;
        const list = store.workspaces ?? [];
        for (let i = 0; i < list.length; i++) {
            if (list[i].id !== wsId)
                continue;
            const cols = (list[i].columns ?? []).map(c => {
                if (c.id !== colId)
                    return c;
                const cards = (c.cards ?? []).concat([{ id: store._newId("card"), title: t, files: [], due: "", done: false }]);
                return Object.assign({}, c, { cards: cards });
            });
            store.patchWs(wsId, { columns: cols });
            return;
        }
    }

    function patchWsCard(wsId: string, cardId: string, patch): void {
        const list = store.workspaces ?? [];
        for (let i = 0; i < list.length; i++) {
            if (list[i].id !== wsId)
                continue;
            const cols = (list[i].columns ?? []).map(c => {
                const cards = (c.cards ?? []).map(k => k.id === cardId ? Object.assign({}, k, patch) : k);
                return Object.assign({}, c, { cards: cards });
            });
            store.patchWs(wsId, { columns: cols });
            return;
        }
    }

    function moveWsCard(wsId: string, cardId: string, targetColId: string): void {
        const list = store.workspaces ?? [];
        for (let i = 0; i < list.length; i++) {
            if (list[i].id !== wsId)
                continue;
            let moved = null;
            const stripped = (list[i].columns ?? []).map(c => {
                const rem = [];
                const cs = c.cards ?? [];
                for (let j = 0; j < cs.length; j++) {
                    if (cs[j].id === cardId)
                        moved = cs[j];
                    else
                        rem.push(cs[j]);
                }
                return Object.assign({}, c, { cards: rem });
            });
            if (!moved)
                return;
            const lastCol = stripped.length > 0 ? stripped[stripped.length - 1] : null;
            const lastColId = lastCol ? lastCol.id : "";
            const lastTitle = String(lastCol?.title ?? "").toLowerCase();
            const isDoneCol = /(done|filed|completed|conclu|finaliz|pronto)/.test(lastTitle);
            const updatedCard = Object.assign({}, moved, { done: (targetColId === lastColId && isDoneCol) ? true : moved.done });
            const cols = stripped.map(c => c.id === targetColId ? Object.assign({}, c, { cards: c.cards.concat([updatedCard]) }) : c);
            store.patchWs(wsId, { columns: cols });
            return;
        }
    }

    function addWsColumn(wsId: string, title: string): void {
        const clean = String(title ?? "").trim();
        if (!clean)
            return;
        const list = store.workspaces ?? [];
        for (let i = 0; i < list.length; i++) {
            if (list[i].id !== wsId)
                continue;
            const nextCol = { id: store._newId("col"), title: clean, cards: [] };
            const cols = (list[i].columns ?? []).concat([nextCol]);
            store.patchWs(wsId, { columns: cols });
            return;
        }
    }

    function deleteWsColumn(wsId: string, colId: string): void {
        const list = store.workspaces ?? [];
        for (let i = 0; i < list.length; i++) {
            if (list[i].id !== wsId)
                continue;
            const cur = list[i].columns ?? [];
            if (cur.length <= 1)
                return;
            const cols = cur.filter(c => c && c.id !== colId);
            store.patchWs(wsId, { columns: cols });
            return;
        }
    }

    function renameWsColumn(wsId: string, colId: string, title: string): void {
        const clean = String(title ?? "").trim();
        if (!clean)
            return;
        const list = store.workspaces ?? [];
        for (let i = 0; i < list.length; i++) {
            if (list[i].id !== wsId)
                continue;
            const cols = (list[i].columns ?? []).map(c => c && c.id === colId ? Object.assign({}, c, { title: clean }) : c);
            store.patchWs(wsId, { columns: cols });
            return;
        }
    }

    function attachFilesToWsCard(wsId: string, cardId: string, paths): void {
        const add = Array.isArray(paths) ? paths.map(p => String(p ?? "")).filter(Boolean) : [];
        if (add.length === 0)
            return;
        const list = store.workspaces ?? [];
        for (let i = 0; i < list.length; i++) {
            if (list[i].id !== wsId)
                continue;
            const cols = (list[i].columns ?? []).map(c => {
                const cards = (c.cards ?? []).map(k => {
                    if (!k || k.id !== cardId) return k;
                    const cur = Array.isArray(k.files) ? k.files.slice() : [];
                    for (let j = 0; j < add.length; j++) {
                        if (cur.indexOf(add[j]) < 0)
                            cur.push(add[j]);
                    }
                    return Object.assign({}, k, { files: cur });
                });
                return Object.assign({}, c, { cards: cards });
            });
            store.patchWs(wsId, { columns: cols });
            store.addToWs(wsId, add);
            return;
        }
    }

    function detachFileFromWsCard(wsId: string, cardId: string, path: string): void {
        const target = String(path ?? "");
        const list = store.workspaces ?? [];
        for (let i = 0; i < list.length; i++) {
            if (list[i].id !== wsId)
                continue;
            const cols = (list[i].columns ?? []).map(c => {
                const cards = (c.cards ?? []).map(k => {
                    if (!k || k.id !== cardId) return k;
                    const cur = (Array.isArray(k.files) ? k.files : []).filter(p => String(p) !== target);
                    return Object.assign({}, k, { files: cur });
                });
                return Object.assign({}, c, { cards: cards });
            });
            store.patchWs(wsId, { columns: cols });
            return;
        }
    }

    function addWsCardWithFiles(wsId: string, colId: string, title: string, files): void {
        const clean = String(title ?? "").trim();
        if (!clean)
            return;
        const list = store.workspaces ?? [];
        const fileList = Array.isArray(files) ? files.map(p => String(p ?? "")).filter(Boolean) : [];
        for (let i = 0; i < list.length; i++) {
            if (list[i].id !== wsId)
                continue;
            const cols = (list[i].columns ?? []).map(c => {
                if (!c || c.id !== colId) return c;
                const card = { id: store._newId("card"), title: clean, files: fileList, due: "", done: false };
                return Object.assign({}, c, { cards: (c.cards ?? []).concat([card]) });
            });
            store.patchWs(wsId, { columns: cols });
            if (fileList.length > 0)
                store.addToWs(wsId, fileList);
            return;
        }
    }

    function openWorkspaceFoldersInTabs(wsId: string): void {
        const list = store.workspaces ?? [];
        let ws = null;
        for (let i = 0; i < list.length; i++) {
            if (list[i] && list[i].id === wsId) { ws = list[i]; break; }
        }
        if (!ws) return;
        const dirs = [];
        const seen = {};
        const items = ws.items ?? [];
        for (let i = 0; i < items.length; i++) {
            const p = String(items[i] ?? "");
            if (!p) continue;
            const base = p.split("/").pop() || "";
            const isLikelyFile = base.indexOf(".") > 0;
            const dir = isLikelyFile ? store._parentOfPath(p) : p;
            if (dir && !seen[dir]) {
                seen[dir] = true;
                dirs.push(dir);
            }
            if (dirs.length >= 5) break;
        }
        if (dirs.length === 0) {
            store.showToast(Translation.tr("No linked folders to open"), "info", "", null);
            return;
        }
        for (let i = 0; i < dirs.length; i++)
            store.newTab(dirs[i]);
        store.showToast(Translation.tr("Opened %1 workspace tabs").arg(dirs.length), "tab", "", null);
    }

    function deleteWsCard(wsId: string, cardId: string): void {
        const list = store.workspaces ?? [];
        for (let i = 0; i < list.length; i++) {
            if (list[i].id !== wsId)
                continue;
            const cols = (list[i].columns ?? []).map(c => Object.assign({}, c, { cards: (c.cards ?? []).filter(k => k.id !== cardId) }));
            store.patchWs(wsId, { columns: cols });
            return;
        }
    }

    // ── Automation Rules (Phase 13E, synced with Modes & Routines) ──────
    function selectRule(id: string): void {
        store.ruleSel = String(id ?? "");
    }

    function addRule(spec): string {
        const id = store._newId("rl");
        const r = Object.assign({
            id: id,
            name: Translation.tr("New rule"),
            enabled: true,
            event: "added",
            folder: FileUtils.trimFileProtocol(Directories.downloads),
            conds: [],
            actions: [{ id: store._newId("ac"), kind: "notify", arg: "This PC" }],
            runsToday: 0,
            total: 0,
            last: 0,
            history: [],
            hue: "violet"
        }, spec || {}, { id: id });
        store.rules = [r].concat(store.rules ?? []);
        store.ruleSel = id;
        store.scheduleSave();
        store.syncRuleToModes(r);
        return id;
    }

    function patchRule(id: string, patch): void {
        const list = store.rules ?? [];
        let updated = null;
        const next = [];
        for (let i = 0; i < list.length; i++) {
            if (list[i].id === id) {
                updated = Object.assign({}, list[i], patch);
                next.push(updated);
            } else {
                next.push(list[i]);
            }
        }
        store.rules = next;
        store.scheduleSave();
        if (updated)
            store.syncRuleToModes(updated);
    }

    function deleteRule(id: string): void {
        store.rules = (store.rules ?? []).filter(r => r && r.id !== id);
        if (store.ruleSel === id)
            store.ruleSel = store.rules.length > 0 ? store.rules[0].id : "";
        store.scheduleSave();
        store.removeRuleFromModes(id);
        store.showToast(Translation.tr("Rule deleted"), "delete", "", null);
    }

    function syncRuleToModes(rule): void {
        if (!rule || !rule.id)
            return;
        const script = `${Directories.scriptPath}/filemanager/rules_engine.py`;
        const routineId = "fm-rule-" + String(rule.id).replace(/[^a-zA-Z0-9_-]/g, "");
        const triggers = [];
        if (rule.event === "schedule") {
            triggers.push({ type: "schedule", from: "09:00", to: "09:05", days: [0, 1, 2, 3, 4, 5, 6] });
        }
        const payload = JSON.stringify({
            id: routineId,
            name: `[Files] ${rule.name}`,
            icon: "automation",
            enabled: !!rule.enabled,
            kind: "once",
            match: "all",
            cooldownSec: 60,
            triggers: triggers,
            actions: [
                {
                    type: "shell",
                    command: `python3 "${script}" run "${rule.id}"`,
                    track: true
                }
            ]
        });
        if (FileManagerService.iiShellRunning)
            FileManagerService.callShellIpc(["modes", "upsertRoutine", payload]);
    }

    function removeRuleFromModes(ruleId: string): void {
        const routineId = "fm-rule-" + String(ruleId).replace(/[^a-zA-Z0-9_-]/g, "");
        if (FileManagerService.iiShellRunning)
            FileManagerService.callShellIpc(["modes", "removeRoutine", routineId]);
    }

    // ── Games Hub (Phase 13F) ───────────────────────────────────────────
    function selectGame(id: string): void {
        store.gameSel = String(id ?? "");
    }

    function addGame(gameObj): void {
        if (!gameObj || !gameObj.id)
            return;
        const cur = (store.games ?? []).slice();
        for (let i = 0; i < cur.length; i++) {
            if (cur[i].id === gameObj.id)
                return;
        }
        cur.unshift(gameObj);
        store.games = cur;
        store.scheduleSave();
    }

    property var hiddenGames: []              // ids of found games that were removed from the library
    /// The library as it was read from this machine (games_helper.py): what is new comes in, what is
    /// gone leaves, and what was set here stays. Returns how many are new.
    function mergeImportedGames(found, reach): int {
        const incoming = Fmt.asList(found).filter(g => g?.id);
        const ids = new Set(incoming.map(g => String(g.id)));
        const old = {};
        for (const g of store.games ?? [])
            old[g.id] = g;
        const next = (store.games ?? []).filter(g => !ids.has(g.id) && !store._gameGone(g, reach));
        let added = 0;
        for (const g of incoming) {
            if (store.hiddenGames.includes(g.id))
                continue;
            // The same game may have been known by another launcher's id.
            const before = old[g.id] ?? Fmt.asList(g.aka).map(id => old[id]).find(Boolean);
            if (!before) {
                next.push(g);
                added++;
                continue;
            }
            // Versions before this wrote the file's date as when it was played.
            const played = Number(before.last || 0) === Number(g.added || -1) ? 0 : Number(before.last || 0);
            next.push(Object.assign({}, g, {
                fav: !!before.fav,
                hue: before.hue || g.hue,
                last: Math.max(played, Number(g.last || 0)),
                playtime: Math.max(Number(before.playtime || 0), Number(g.playtime || 0)),
                cover: g.cover || before.cover || ""
            }));
        }
        store._setGames(next);
        return added;
    }
    function _gameGone(g, reach): bool {
        const [kind, rest] = [String(g?.id ?? "").split(":")[0], String(g?.id ?? "").split(":").slice(1).join(":")];
        if (kind === "steam")
            return !!reach?.steam?.complete && !Fmt.asList(reach.steam.elsewhere).includes(rest);
        if (kind === "lutris")
            return !!reach?.lutris;
        if (kind === "emu" && rest.startsWith("/"))
            return !!reach?.emu?.complete && Fmt.asList(reach.emu.roots).some(root => rest.startsWith(`${root}/`));
        return false; // added by hand
    }
    /// `covers` is { id: path }, "" for a game that has none.
    function setGameCovers(covers): void {
        store._setGames((store.games ?? []).map(g => covers?.[g.id] === undefined || covers[g.id] === (g.cover ?? "") ? g : Object.assign({}, g, { cover: covers[g.id] })));
    }
    function _setGames(next): void {
        if (JSON.stringify(next) === JSON.stringify(store.games))
            return;
        store.games = next;
        store.scheduleSave();
    }
    function restoreGames(): void {
        store.hiddenGames = [];
        store.scheduleSave();
    }

    function patchGame(id: string, patch): void {
        const list = store.games ?? [];
        const next = [];
        for (let i = 0; i < list.length; i++) {
            if (list[i].id === id)
                next.push(Object.assign({}, list[i], patch));
            else
                next.push(list[i]);
        }
        store.games = next;
        store.scheduleSave();
    }

    function removeGame(id: string): void {
        const at = (store.games ?? []).findIndex(g => g?.id === id);
        if (at < 0)
            return;
        const game = store.games[at];
        store.games = store.games.filter(g => g && g.id !== id);
        // One that was found here would be back at the next look.
        store.hiddenGames = store.hiddenGames.filter(x => x !== id).concat([id]);
        if (store.gameSel === id)
            store.gameSel = "";
        store.scheduleSave();
        store.showToast(Translation.tr("Removed from library"), "bookmark_remove", Translation.tr("Undo"), () => {
            store.hiddenGames = store.hiddenGames.filter(x => x !== id);
            const next = store.games.slice();
            next.splice(at, 0, game);
            store._setGames(next);
        });
    }

    function launchGame(gameObj): void {
        if (!gameObj)
            return;
        if (_gameLaunchProc.running)
            return;
        const script = `${Directories.scriptPath}/filemanager/games_helper.py`;
        _gameLaunchProc._buf = "";
        _gameLaunchProc._game = gameObj;
        _gameLaunchProc.command = ["python3", script, "launch", JSON.stringify(gameObj)];
        _gameLaunchProc.running = true;
    }

    property Process _gameLaunchProc: Process {
        id: gameLaunchProc
        property string _buf: ""
        property var _game: null
        stdout: SplitParser {
            splitMarker: ""
            onRead: chunk => { gameLaunchProc._buf += chunk; }
        }
        onExited: (code, status) => {
            const g = gameLaunchProc._game;
            let parsed = null;
            try { parsed = JSON.parse(gameLaunchProc._buf); } catch (e) {}
            gameLaunchProc._buf = "";
            gameLaunchProc._game = null;
            if (code === 0 && parsed && parsed.ok) {
                if (g && g.id)
                    store.patchGame(g.id, { last: Date.now() });
                store.showToast(Translation.tr("Launching %1…").arg(String(g?.title || "game")), "sports_esports", "", null);
            } else {
                const reason = String(parsed?.error || Translation.tr("Failed to launch game"));
                store.showToast(reason, "error", "", null);
            }
        }
    }

    // ── Internal children ───────────────────────────────────────────────
    property FileView _prefsFile: FileView {
        id: prefsFile
        path: store.stateFilePath
        blockLoading: true
        printErrors: false
        onLoaded: store._applyLoadedJson(text())
        onLoadFailed: {
            store.prefsLoaded = true;
            if (!store.onboardingSeen && store.onboardingMode === "")
                store.onboardingMode = "welcome";
        }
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
        const initialEnv = String(Quickshell.env("II_FM_INITIAL_PATH") ?? Quickshell.env("II_FILEMANAGER_INITIAL_PATH") ?? "").trim();
        const selectEnv = String(Quickshell.env("II_FM_SELECT_PATH") ?? "").trim();
        const openDetailsEnv = String(Quickshell.env("II_FM_OPEN_DETAILS") ?? "").trim() === "1";
        const hasHistory = Array.isArray(store.savedTabHistory) && store.savedTabHistory.length > 0;
        if (selectEnv.length > 0) {
            const cleanSel = store.normalizePath(selectEnv);
            const parentDir = store._parentOfPath(cleanSel);
            store.pendingRevealPath = cleanSel;
            store.pendingOpenDetails = openDetailsEnv;
            if (openDetailsEnv)
                store.detailsMode = "pinned";
            const firstTab = store._makeTab(parentDir);
            store.tabs = [firstTab];
            store.activeTabId = firstTab.id;
        } else if (/^ii-workspace:\/\/[a-zA-Z0-9_-]+$/.test(initialEnv)) {
            store.wsSel = initialEnv.slice("ii-workspace://".length);
            const firstTab = store._makeTab("workspaces");
            store.tabs = [firstTab];
            store.activeTabId = firstTab.id;
        } else if (initialEnv.length > 0) {
            if (openDetailsEnv)
                store.detailsMode = "pinned";
            const firstTab = store._makeTab(store.normalizePath(initialEnv));
            store.tabs = [firstTab];
            store.activeTabId = firstTab.id;
        } else if (hasHistory && store.continueLastLocation && store.lastLocation.length > 0 && store.lastLocation !== "settings") {
            const restored = store._restoreTabsFromHistory(store.savedTabHistory);
            store.tabs = restored;
            store.activeTabId = restored[0].id;
        } else if (hasHistory && store.startupBehavior === "restore") {
            const restored = store._restoreTabsFromHistory(store.savedTabHistory);
            store.tabs = restored;
            store.activeTabId = restored[0].id;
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
