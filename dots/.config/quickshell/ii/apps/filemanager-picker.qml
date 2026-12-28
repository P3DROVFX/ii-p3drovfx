//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

// Lightweight XDG Desktop Portal FileChooser window (Phase 14C).
// Runs in its own qs -p process without mounting Home/Repos/Hubs/Git/Transfer services,
// writes structured JSON to II_FM_PICKER_RESPONSE, and calls Qt.quit() immediately so 0 RAM remains.

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import "./filemanager"
import "./filemanager/views"
import "./filemanager/FileManagerFormat.js" as Fmt

ApplicationWindow {
    id: root

    visible: true
    width: Math.min(1120, Math.round((Screen.width || 1920) * 0.64))
    height: Math.min(720, Math.round((Screen.height || 1080) * 0.70))
    minimumWidth: 720
    minimumHeight: 480
    // Stable window title so Hyprland floating/center rules always match cleanly.
    title: "File Chooser — Files"
    color: Appearance.windowColor(FileManagerStyle.colSurface)

    readonly property string requestFilePath: String(Quickshell.env("II_FM_PICKER_REQUEST") ?? "").trim()
    readonly property string responseFilePath: String(Quickshell.env("II_FM_PICKER_RESPONSE") ?? "").trim()
    readonly property string homePath: FileUtils.trimFileProtocol(Directories.home) || "/home"

    // ── Portal request state ────────────────────────────────────────────
    property string mode: "open"            // "open" | "save" | "save_files"
    property string dialogTitle: ""
    property string acceptLabel: ""
    property bool multiple: false
    property bool directoryMode: false
    property var filters: []                // [{ name, patterns: [{ type: 0|1, pattern }] }]
    property int currentFilterIndex: 0
    property var choices: []                // [{ id, label, options: [[id, label]], selected }]
    property var saveFilesList: []          // for SaveFiles mode

    // ── Navigation & view state ─────────────────────────────────────────
    property var history: [homePath]
    property int historyIdx: 0
    readonly property string currentDir: {
        const h = root.history ?? [];
        if (h.length === 0) return root.homePath;
        return String(h[Math.max(0, Math.min(root.historyIdx, h.length - 1))] || root.homePath);
    }
    property bool showHidden: false
    property string viewMode: "grid"        // "grid" | "list"
    property string sortKey: "name"         // "name" | "date" | "size" | "type"
    property int sortDir: 1                 // 1 = ascending, -1 = descending
    property bool sortMenuOpen: false
    property var fmState: null              // the file manager's filemanager.json (places, pins, defaults)
    property int tileSize: 152
    property string searchQuery: ""
    property bool editingPath: false
    property bool creatingFolder: false
    property bool _submitted: false

    property var rawItems: []
    property string _shownListing: ""
    property bool loading: false
    property int _loadSeq: 0
    property var selectedPaths: []
    property string anchorPath: ""

    readonly property var selectedMap: {
        const m = {};
        const list = root.selectedPaths ?? [];
        for (let i = 0; i < list.length; i++)
            m[list[i]] = true;
        return m;
    }

    readonly property var activeFilterObj: {
        const list = root.filters ?? [];
        if (list.length === 0) return null;
        return list[Math.max(0, Math.min(root.currentFilterIndex, list.length - 1))] || null;
    }

    // ── MIME & Glob filter matching ─────────────────────────────────────
    readonly property var extMimeMap: ({
        png: "image/png", jpg: "image/jpeg", jpeg: "image/jpeg", webp: "image/webp",
        gif: "image/gif", bmp: "image/bmp", svg: "image/svg+xml", avif: "image/avif",
        ico: "image/x-icon", tiff: "image/tiff", tif: "image/tiff",
        mp4: "video/mp4", mkv: "video/x-matroska", webm: "video/webm", mov: "video/quicktime", avi: "video/x-msvideo",
        mp3: "audio/mpeg", wav: "audio/wav", flac: "audio/flac", ogg: "audio/ogg", opus: "audio/opus", m4a: "audio/mp4",
        pdf: "application/pdf", txt: "text/plain", md: "text/markdown", html: "text/html", htm: "text/html",
        css: "text/css", js: "text/javascript", ts: "text/typescript", json: "application/json", xml: "application/xml",
        yaml: "application/x-yaml", yml: "application/x-yaml", csv: "text/csv",
        py: "text/x-python", sh: "application/x-shellscript", c: "text/x-csrc", cpp: "text/x-c++src",
        rs: "text/x-rust", go: "text/x-go", qml: "text/x-qml",
        zip: "application/zip", tar: "application/x-tar", gz: "application/gzip", xz: "application/x-xz",
        zst: "application/zstd", "7z": "application/x-7z-compressed", rar: "application/vnd.rar",
        doc: "application/msword", docx: "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
        xls: "application/vnd.ms-excel", xlsx: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        ppt: "application/vnd.ms-powerpoint", pptx: "application/vnd.openxmlformats-officedocument.presentationml.presentation",
        odt: "application/vnd.oasis.opendocument.text", ods: "application/vnd.oasis.opendocument.spreadsheet",
        iso: "application/x-iso9660-image", epub: "application/epub+zip",
        ttf: "font/ttf", otf: "font/otf", woff: "font/woff", woff2: "font/woff2"
    })

    function _globToRegex(glob: string): var {
        // Browsers send case-insensitive globs as classes: "*.[pP][nN][gG]".
        const escaped = String(glob || "*").replace(/\[[^\]]+\]|[.+^${}()|[\]\\*?]/g, m => {
            if (m === "*") return ".*";
            if (m === "?") return ".";
            if (m.length > 2)
                return "[" + m.slice(1, -1).replace(/^!/, "^").replace(/\\/g, "\\\\") + "]";
            return "\\" + m;
        });
        try {
            return new RegExp("^" + escaped + "$", "i");
        } catch (e) {
            return null;
        }
    }

    function _guessMime(item): string {
        const ext = String(item?.ext ?? "").toLowerCase().replace(/^\./, "");
        if (ext && root.extMimeMap[ext])
            return root.extMimeMap[ext];
        const k = String(item?.kind ?? "");
        if (k === "image") return "image/unknown";
        if (k === "video") return "video/unknown";
        if (k === "audio") return "audio/unknown";
        if (k === "pdf") return "application/pdf";
        if (k === "text" || k === "code" || k === "markdown" || k === "log") return "text/plain";
        if (k === "archive") return "application/octet-stream";
        return "application/octet-stream";
    }

    // The backend expands every filter (MIME types included, via shared-mime-info) into
    // lowercase globs. "*.ext" globs go into a lookup table, the rest into regexes.
    readonly property var activeMatcher: {
        const filt = root.activeFilterObj;
        if (!filt || filt.match_all || !Array.isArray(filt.match_globs))
            return null;
        const exts = {};
        const regexes = [];
        for (let i = 0; i < filt.match_globs.length; i++) {
            const g = String(filt.match_globs[i] ?? "");
            if (/^\*\.[^*?\[\]]+$/.test(g)) {
                exts[g.slice(1)] = true;
            } else {
                const re = root._globToRegex(g);
                if (re) regexes.push(re);
            }
        }
        return { exts: exts, regexes: regexes, mimes: Array.isArray(filt.match_mimes) ? filt.match_mimes : [] };
    }

    function matchesPortalFilter(item): bool {
        if (!item) return false;
        const isDir = !!(item.isDir || item.kind === "folder");
        // Always show directories so the user can navigate
        if (isDir)
            return true;
        if (root.directoryMode)
            return false;
        const filt = root.activeFilterObj;
        if (!filt || filt.match_all || !Array.isArray(filt.patterns) || filt.patterns.length === 0)
            return true;
        const name = String(item.name ?? "");
        const m = root.activeMatcher;
        if (m) {
            const lower = name.toLowerCase();
            for (let i = lower.indexOf("."); i >= 0; i = lower.indexOf(".", i + 1)) {
                if (m.exts[lower.slice(i)])
                    return true;
            }
            for (let i = 0; i < m.regexes.length; i++) {
                if (m.regexes[i].test(name))
                    return true;
            }
            // Last resort: the file's coarse kind against a MIME family (image/* etc.)
            const guess = root._guessMime(item);
            for (let i = 0; i < m.mimes.length; i++) {
                const mm = String(m.mimes[i]);
                if (mm === guess || (mm.endsWith("/*") && guess.startsWith(mm.slice(0, -1))))
                    return true;
            }
            return false;
        }
        const mime = root._guessMime(item);
        for (let i = 0; i < filt.patterns.length; i++) {
            const p = filt.patterns[i];
            if (!p) continue;
            const pat = String(p.pattern ?? "").trim();
            if (pat === "*" || pat === "*.*" || pat === "*/*")
                return true;
            if (Number(p.type) === 0) {
                const re = root._globToRegex(pat);
                if (re && re.test(name))
                    return true;
            } else {
                const lowPat = pat.toLowerCase();
                if (lowPat === mime)
                    return true;
                if (lowPat.endsWith("/*") && mime.startsWith(lowPat.slice(0, -1)))
                    return true;
            }
        }
        return false;
    }

    readonly property var visibleItems: {
        const list = root.rawItems ?? [];
        const q = String(root.searchQuery ?? "").trim().toLowerCase();
        const out = [];
        for (let i = 0; i < list.length; i++) {
            const it = list[i];
            if (!root.matchesPortalFilter(it))
                continue;
            if (q.length > 0 && String(it.name ?? "").toLowerCase().indexOf(q) < 0)
                continue;
            out.push(it);
        }
        // Same ordering as the file manager's FolderView.
        const sk = root.sortKey;
        const sd = root.sortDir;
        out.sort((a, b) => {
            const aDir = !!(a.isDir || a.kind === "folder");
            const bDir = !!(b.isDir || b.kind === "folder");
            if (sk !== "date" && aDir !== bDir) return aDir ? -1 : 1;
            let r = 0;
            if (sk === "date")
                r = Number(b.mtime ?? 0) - Number(a.mtime ?? 0);
            else if (sk === "size")
                r = Number(b.size ?? 0) - Number(a.size ?? 0);
            else if (sk === "type")
                r = String(a.kind ?? "").localeCompare(String(b.kind ?? ""));
            if (r === 0)
                r = String(a.name ?? "").localeCompare(String(b.name ?? ""), undefined, { numeric: true, sensitivity: "base" });
            return r * sd;
        });
        return out;
    }

    // ── Save targets and name conflicts ────────────────────────────────────
    readonly property string resolvedSavePath: {
        if (root.mode !== "save") return "";
        const raw = String(saveNameInput.text ?? "").trim();
        if (raw.length === 0) return "";
        if (raw.startsWith("/")) return raw;
        const base = root.currentDir === "/" ? "" : root.currentDir;
        let finalName = raw;
        // Auto-append extension if active filter has a single concrete glob like *.png and user typed no dot
        if (finalName.indexOf(".") < 0 && root.activeFilterObj && Array.isArray(root.activeFilterObj.patterns)) {
            for (let i = 0; i < root.activeFilterObj.patterns.length; i++) {
                const p = root.activeFilterObj.patterns[i];
                if (Number(p?.type) === 0 && /^\*\.[A-Za-z0-9]{1,8}$/.test(String(p?.pattern ?? ""))) {
                    finalName += String(p.pattern).slice(1);
                    break;
                }
            }
        }
        return base + "/" + finalName;
    }

    // Paths the app asked for: one in "save", one per file in "save_files".
    readonly property var saveTargets: {
        if (root.mode === "save")
            return root.resolvedSavePath.length > 0 ? [root.resolvedSavePath] : [];
        if (root.mode !== "save_files")
            return [];
        const base = root.currentDir === "/" ? "" : root.currentDir;
        return (root.saveFilesList ?? [])
            .map(f => String(f ?? "").replace(/^.*\//, ""))
            .filter(fn => fn.length > 0)
            .map(fn => base + "/" + fn);
    }
    readonly property string saveTargetsKey: JSON.stringify(root.saveTargets)
    onSaveTargetsKeyChanged: saveProbeTimer.restart()

    // Last disk check (scripts/filemanager/save_target.py), used only while it still
    // describes the current targets.
    property var saveProbe: ({ key: "", targets: [] })
    readonly property var saveConflicts: root.saveProbe.key === root.saveTargetsKey
        ? root.saveProbe.targets.filter(t => t.exists) : []
    readonly property bool canOverwrite: root.saveConflicts.length > 0
        && !root.saveConflicts.some(t => t.isDir)

    readonly property string saveTargetScript: `${Directories.scriptPath}/filemanager/save_target.py`

    Timer {
        id: saveProbeTimer
        interval: 120
        onTriggered: {
            if (root.saveTargets.length === 0)
                return;
            if (saveProbeProc.running) {
                saveProbeTimer.restart();
                return;
            }
            saveProbeProc.key = root.saveTargetsKey;
            saveProbeProc.command = ["python3", root.saveTargetScript].concat(root.saveTargets);
            saveProbeProc.running = true;
        }
    }

    Process {
        id: saveProbeProc
        property string key: ""
        stdout: StdioCollector {
            onStreamFinished: root.saveProbe = { key: saveProbeProc.key, targets: root._parseTargets(text) }
        }
    }

    // Runs once more on accept, so the name handed to the app is free at that moment
    // even when the check above is stale or still pending.
    Process {
        id: saveResolveProc
        property bool overwrite: false
        stdout: StdioCollector {
            onStreamFinished: root._finishSave(root._parseTargets(text), saveResolveProc.overwrite)
        }
    }

    function _parseTargets(text: string): var {
        try {
            const targets = JSON.parse(text).targets;
            return Array.isArray(targets) ? targets : [];
        } catch (e) {
            return [];
        }
    }

    // Save keeps existing files and numbers the new one; replacing them is only ever
    // the explicit Overwrite entry of the split button.
    function submitSave(overwrite: bool): void {
        if (!root.canAccept || root._submitted || saveResolveProc.running)
            return;
        saveResolveProc.overwrite = overwrite;
        saveResolveProc.command = ["python3", root.saveTargetScript].concat(root.saveTargets);
        saveResolveProc.running = true;
    }

    function _finishSave(targets, overwrite: bool): void {
        if (targets.length === 0) {
            console.warn("[FilePicker] could not check the save target; nothing was saved");
            return;
        }
        // A folder can't be replaced by a file.
        if (overwrite && targets.some(t => t.isDir)) {
            saveProbeTimer.restart();
            return;
        }
        root._writeResponseAndQuit({
            response: 0,
            paths: targets.map(t => overwrite ? t.path : t.free),
            current_filter_index: root.currentFilterIndex,
            choices: root._buildChoicesResult()
        });
    }

    readonly property bool canAccept: {
        if (root.mode === "save")
            return String(saveNameInput.text ?? "").trim().length > 0;
        if (root.mode === "save_files")
            return root.currentDir.length > 0;
        if (root.directoryMode)
            return true; // either selected folder(s) or current directory
        // OpenFile: require at least one non-directory selected item
        const sel = root.selectedPaths ?? [];
        if (sel.length === 0) return false;
        const list = root.visibleItems ?? [];
        for (let i = 0; i < list.length; i++) {
            if (root.selectedMap[list[i].path] && !(list[i].isDir || list[i].kind === "folder"))
                return true;
        }
        return false;
    }

    readonly property string effectiveTitle: {
        if (root.dialogTitle.length > 0) return root.dialogTitle;
        if (root.mode === "save") return Translation.tr("Save File");
        if (root.mode === "save_files") return Translation.tr("Save Files");
        if (root.directoryMode) return Translation.tr("Select Folder");
        return root.multiple ? Translation.tr("Open Files") : Translation.tr("Open File");
    }

    readonly property string effectiveAcceptLabel: {
        if (root.acceptLabel.length > 0) return root.acceptLabel;
        if (root.mode === "save" || root.mode === "save_files") return Translation.tr("Save");
        if (root.directoryMode) return Translation.tr("Select Folder");
        return Translation.tr("Open");
    }

    // Places like the file manager's sidebar: the built-in folders plus the user's pins
    // (pinnedFolders and group pins), in the user's order, minus rows they hid; then
    // starred folders.
    readonly property var placesList: {
        const home = root.homePath;
        const dirOr = (d, fb) => FileUtils.trimFileProtocol(d) || (home + "/" + fb);
        const base = [
            { key: "home-dir",  label: Translation.tr("Home"),      icon: "home",            path: home },
            { key: "desktop",   label: Translation.tr("Desktop"),   icon: "desktop_windows", path: home + "/Desktop" },
            { key: "documents", label: Translation.tr("Documents"), icon: "description",     path: dirOr(Directories.documents, "Documents") },
            { key: "downloads", label: Translation.tr("Downloads"), icon: "download",        path: dirOr(Directories.downloads, "Downloads") },
            { key: "pictures",  label: Translation.tr("Pictures"),  icon: "image",           path: dirOr(Directories.pictures, "Pictures") },
            { key: "music",     label: Translation.tr("Music"),     icon: "music_note",      path: dirOr(Directories.music, "Music") },
            { key: "videos",    label: Translation.tr("Videos"),    icon: "movie",           path: dirOr(Directories.videos, "Videos") },
            { key: "projects",  label: Translation.tr("Projects"),  icon: "code_blocks",     path: home + "/Projects" }
        ];
        const st = root.fmState ?? {};
        const icons = st.folderIcons ?? {};
        const groups = Array.isArray(st.sidebarGroups) ? st.sidebarGroups : [];
        const placesGroup = groups.find(g => g && g.id === "places") ?? null;
        const seen = {};
        const rows = [];
        const add = (key, label, icon, path) => {
            const p = String(path ?? "");
            if (!p || seen[p]) return;
            seen[p] = true;
            const custom = String(icons[p]?.icon ?? "");
            rows.push({ key: key, label: label, icon: custom.length > 0 ? custom : icon, path: p });
        };
        const baseName = p => { const parts = String(p).split("/").filter(Boolean); return parts.length > 0 ? parts[parts.length - 1] : "/"; };

        const candidates = base.slice();
        const pins = (Array.isArray(st.pinnedFolders) ? st.pinnedFolders : [])
            .concat(placesGroup && Array.isArray(placesGroup.pins) ? placesGroup.pins : []);
        for (let i = 0; i < pins.length; i++) {
            const p = String(pins[i] ?? "");
            if (p) candidates.push({ key: "pin:" + p, label: baseName(p), icon: "push_pin", path: p });
        }
        const hidden = placesGroup && Array.isArray(placesGroup.hiddenRows) ? placesGroup.hiddenRows : [];
        const order = placesGroup && Array.isArray(placesGroup.order) ? placesGroup.order : [];
        const visible = candidates.filter(r => hidden.indexOf(r.key) < 0);
        const rank = r => { const i = order.indexOf(r.key); return i < 0 ? 1e6 : i; };
        visible.map((r, i) => ({ r: r, i: i }))
            .sort((a, b) => (rank(a.r) - rank(b.r)) || (a.i - b.i))
            .forEach(x => add(x.r.key, x.r.label, x.r.icon, x.r.path));

        // Pins in the user's custom sidebar groups
        for (let g = 0; g < groups.length; g++) {
            const grp = groups[g];
            if (!grp || grp.id === "places" || !Array.isArray(grp.pins)) continue;
            for (let i = 0; i < grp.pins.length; i++) {
                const p = String(grp.pins[i] ?? "");
                if (p) add("pin:" + p, baseName(p), "push_pin", p);
            }
        }
        return rows;
    }

    // Starred folders (files can't be navigated to, so the list is filtered by the helper)
    property var starredFolders: []

    readonly property var breadcrumbSegments: {
        const p = root.currentDir || "/";
        if (p === "/") return [{ label: "/", path: "/" }];
        const parts = p.split("/").filter(Boolean);
        const out = [{ label: "/", path: "/" }];
        let acc = "";
        for (let i = 0; i < parts.length; i++) {
            acc += "/" + parts[i];
            out.push({ label: parts[i], path: acc });
        }
        return out;
    }

    // ── Navigation & FS loading ─────────────────────────────────────────
    function navigateTo(dirPath: string): void {
        let clean = String(dirPath ?? "").trim();
        if (clean.length === 0) clean = root.homePath;
        if (clean === "~") clean = root.homePath;
        else if (clean.startsWith("~/")) clean = root.homePath + clean.slice(1);
        if (clean.length > 1 && clean.endsWith("/")) clean = clean.slice(0, -1);
        if (clean === root.currentDir) {
            root.reloadDir();
            return;
        }
        const nextHist = (root.history ?? []).slice(0, root.historyIdx + 1).concat([clean]);
        root.history = nextHist;
        root.historyIdx = nextHist.length - 1;
        root.selectedPaths = [];
        root.anchorPath = "";
        root.searchQuery = "";
        root.reloadDir();
    }

    function goBack(): void {
        if (root.historyIdx <= 0) return;
        root.historyIdx -= 1;
        root.selectedPaths = [];
        root.reloadDir();
    }

    function goForward(): void {
        if (root.historyIdx >= (root.history ?? []).length - 1) return;
        root.historyIdx += 1;
        root.selectedPaths = [];
        root.reloadDir();
    }

    function goUp(): void {
        const cur = root.currentDir;
        if (cur === "/" || cur.length === 0) return;
        const sl = cur.lastIndexOf("/");
        root.navigateTo(sl <= 0 ? "/" : cur.slice(0, sl));
    }

    // The same listing arriving again (kept, then confirmed) leaves the tiles alone.
    function _showListing(res): void {
        const key = res.rev ? `${root.currentDir}|${res.rev}` : "";
        if (key.length > 0 && key === root._shownListing)
            return;
        root._shownListing = key;
        root.rawItems = res.items;
    }

    function reloadDir(): void {
        const seq = ++root._loadSeq;
        root.loading = true;
        FileManagerService.cancelPendingThumbs();
        FileManagerService.listDir(root.currentDir, root.showHidden, res => {
            if (seq !== root._loadSeq) return;
            root.loading = false;
            saveProbeTimer.restart();
            if (res && res.ok && Array.isArray(res.items)) {
                root._showListing(res);
                FileManagerService.requestThumbs(root.rawItems);
            } else {
                root._shownListing = "";
                root.rawItems = [];
            }
        }, {
            owner: root,
            partial: res => {
                if (seq === root._loadSeq && Array.isArray(res.items))
                    root._showListing(res);
            }
        });
    }

    function selectItem(item, mods): void {
        if (!item) return;
        const p = String(item.path ?? "");
        const isDir = !!(item.isDir || item.kind === "folder");
        if (root.mode === "save" && !isDir) {
            saveNameInput.text = String(item.name ?? "");
        }
        const ctrl = !!(mods & Qt.ControlModifier);
        const shift = !!(mods & Qt.ShiftModifier);
        if (root.multiple && shift && root.anchorPath.length > 0) {
            const list = root.visibleItems ?? [];
            let a = -1, b = -1;
            for (let i = 0; i < list.length; i++) {
                if (list[i].path === root.anchorPath) a = i;
                if (list[i].path === p) b = i;
            }
            if (a >= 0 && b >= 0) {
                const lo = Math.min(a, b), hi = Math.max(a, b);
                const range = [];
                for (let i = lo; i <= hi; i++)
                    range.push(list[i].path);
                root.selectedPaths = range;
                return;
            }
        }
        if (root.multiple && ctrl) {
            const cur = (root.selectedPaths ?? []).slice();
            const idx = cur.indexOf(p);
            if (idx >= 0) cur.splice(idx, 1);
            else cur.push(p);
            root.selectedPaths = cur;
            root.anchorPath = p;
            return;
        }
        root.selectedPaths = [p];
        root.anchorPath = p;
    }

    function activateItem(item): void {
        if (!item) return;
        const isDir = !!(item.isDir || item.kind === "folder");
        if (isDir) {
            root.navigateTo(String(item.path ?? ""));
            return;
        }
        if (root.mode === "save") {
            saveNameInput.text = String(item.name ?? "");
            return;
        }
        if (!root.directoryMode) {
            root.selectedPaths = [String(item.path ?? "")];
            root.acceptAndQuit();
        }
    }

    // ── Response writing & clean exit ───────────────────────────────────
    function _buildChoicesResult(): var {
        const out = [];
        const list = root.choices ?? [];
        for (let i = 0; i < list.length; i++) {
            const c = list[i];
            if (c && c.id)
                out.push([String(c.id), String(c.selected ?? "")]);
        }
        return out;
    }

    function _writeResponseAndQuit(payload): void {
        if (root._submitted)
            return;
        root._submitted = true;
        const jsonStr = JSON.stringify(payload);
        if (root.responseFilePath.length > 0) {
            writeRespProc.command = [
                "python3", "-c",
                "import os, sys; dst=sys.argv[1]; tmp=dst+'.tmp'; open(tmp,'w',encoding='utf-8').write(sys.argv[2]); os.replace(tmp,dst)",
                root.responseFilePath, jsonStr
            ];
            writeRespProc.running = true;
        } else {
            console.log(jsonStr);
            Qt.quit();
        }
    }

    function acceptAndQuit(): void {
        if (!root.canAccept)
            return;
        if (root.saveTargets.length > 0) {
            root.submitSave(false);
            return;
        }
        if (root.mode === "save_files") {
            root._writeResponseAndQuit({
                response: 0,
                paths: [root.currentDir],
                current_filter_index: root.currentFilterIndex,
                choices: root._buildChoicesResult()
            });
            return;
        }
        if (root.directoryMode) {
            const list = root.visibleItems ?? [];
            const pickedDirs = [];
            for (let i = 0; i < list.length; i++) {
                if (root.selectedMap[list[i].path] && (list[i].isDir || list[i].kind === "folder"))
                    pickedDirs.push(list[i].path);
            }
            const finalDirs = pickedDirs.length > 0 ? pickedDirs : [root.currentDir];
            root._writeResponseAndQuit({
                response: 0,
                paths: root.multiple ? finalDirs : [finalDirs[0]],
                current_filter_index: root.currentFilterIndex,
                choices: root._buildChoicesResult()
            });
            return;
        }
        // OpenFile
        const list = root.visibleItems ?? [];
        const pickedFiles = [];
        for (let i = 0; i < list.length; i++) {
            if (root.selectedMap[list[i].path] && !(list[i].isDir || list[i].kind === "folder"))
                pickedFiles.push(list[i].path);
        }
        if (pickedFiles.length === 0) {
            // If user selected a single directory and pressed Enter, navigate into it instead
            if (root.selectedPaths.length === 1) {
                for (let i = 0; i < list.length; i++) {
                    if (list[i].path === root.selectedPaths[0] && (list[i].isDir || list[i].kind === "folder")) {
                        root.navigateTo(list[i].path);
                        return;
                    }
                }
            }
            return;
        }
        root._writeResponseAndQuit({
            response: 0,
            paths: root.multiple ? pickedFiles : [pickedFiles[0]],
            current_filter_index: root.currentFilterIndex,
            choices: root._buildChoicesResult()
        });
    }

    function cancelAndQuit(): void {
        root._writeResponseAndQuit({ response: 1, paths: [] });
    }

    onClosing: close => {
        if (!root._submitted) {
            close.accepted = false;
            root.cancelAndQuit();
        }
    }

    Process {
        id: writeRespProc
        onExited: Qt.quit()
    }

    // Load request JSON on startup
    FileView {
        id: reqFileView
        path: root.requestFilePath
        blockLoading: true
        printErrors: false
        onLoaded: {
            try {
                const req = JSON.parse(text());
                if (req && typeof req === "object") {
                    if (req.mode === "open" || req.mode === "save" || req.mode === "save_files")
                        root.mode = req.mode;
                    root.dialogTitle = String(req.title ?? "");
                    root.acceptLabel = String(req.accept_label ?? "");
                    root.multiple = !!req.multiple;
                    root.directoryMode = !!req.directory;
                    root.filters = Array.isArray(req.filters) ? req.filters : [];
                    root.currentFilterIndex = Math.max(0, Number(req.current_filter_index ?? 0));
                    root.choices = Array.isArray(req.choices) ? req.choices : [];
                    root.saveFilesList = Array.isArray(req.files) ? req.files : [];
                    if (typeof req.current_name === "string" && req.current_name.length > 0)
                        saveNameInput.text = req.current_name;
                    const startDir = String(req.current_folder ?? "").trim();
                    if (startDir.length > 0) {
                        root.history = [startDir];
                        root.historyIdx = 0;
                    }
                }
            } catch (e) {}
            root.reloadDir();
        }
        onLoadFailed: root.reloadDir()
    }

    FileView {
        id: fmStateView
        path: `${Directories.appsState}/filemanager.json`
        blockLoading: true
        printErrors: false
        onLoaded: {
            let st = null;
            try {
                st = JSON.parse(text());
            } catch (e) {}
            if (!st || typeof st !== "object")
                return;
            root.fmState = st;
            if (["name", "date", "size", "type"].indexOf(st.defaultSort) >= 0)
                root.sortKey = st.defaultSort;
            if (st.defaultSortDir === 1 || st.defaultSortDir === -1)
                root.sortDir = st.defaultSortDir;
            if (st.defaultView === "grid" || st.defaultView === "list")
                root.viewMode = st.defaultView;
            const starred = Array.isArray(st.starredPaths) ? st.starredPaths.map(p => String(p ?? "")).filter(Boolean) : [];
            if (starred.length > 0) {
                starredDirsProc.command = ["sh", "-c", 'for p; do [ -d "$p" ] && printf "%s\\n" "$p"; done', "sh"].concat(starred);
                starredDirsProc.running = true;
            }
        }
    }

    Process {
        id: starredDirsProc
        stdout: StdioCollector {
            onStreamFinished: {
                const known = {};
                root.placesList.forEach(r => { known[r.path] = true; });
                const out = [];
                text.split("\n").filter(Boolean).forEach(p => {
                    if (known[p]) return;
                    known[p] = true;
                    const parts = p.split("/").filter(Boolean);
                    out.push({ key: "star:" + p, label: parts.length > 0 ? parts[parts.length - 1] : "/", icon: "star", path: p });
                });
                root.starredFolders = out;
            }
        }
    }

    Component.onCompleted: {
        FileManagerService.loadRoots(null);
        if (root.requestFilePath.length === 0)
            root.reloadDir();
    }

    // ── Keyboard shortcuts (Portal spec + File Manager conventions) ─────
    Shortcut {
        sequence: "Escape"
        onActivated: {
            if (pickerMenu.opened) { pickerMenu.close(); return; }
            if (root.editingPath) { root.editingPath = false; return; }
            if (root.creatingFolder) { root.creatingFolder = false; return; }
            if (root.searchQuery.length > 0) { root.searchQuery = ""; return; }
            root.cancelAndQuit();
        }
    }
    Shortcut {
        sequence: "Ctrl+L"
        onActivated: {
            root.editingPath = true;
            pathInput.text = root.currentDir;
            pathInput.forceActiveFocus();
            pathInput.selectAll();
        }
    }
    Shortcut {
        sequence: "Ctrl+F"
        onActivated: {
            searchInput.forceActiveFocus();
            searchInput.selectAll();
        }
    }
    Shortcut {
        sequence: "Ctrl+H"
        onActivated: {
            root.showHidden = !root.showHidden;
            root.reloadDir();
        }
    }
    Shortcut {
        sequence: "Ctrl+Shift+N"
        onActivated: {
            root.creatingFolder = true;
            newFolderInput.text = "";
            newFolderInput.forceActiveFocus();
        }
    }
    Shortcut { sequence: "Alt+Left"; onActivated: root.goBack() }
    Shortcut { sequence: "Alt+Right"; onActivated: root.goForward() }
    Shortcut { sequence: "Alt+Up"; onActivated: root.goUp() }
    Shortcut {
        sequence: "Return"
        enabled: !pickerMenu.opened && !pathInput.activeFocus && !newFolderInput.activeFocus && !searchInput.activeFocus
        onActivated: root.acceptAndQuit()
    }

    // ── Main M3E Picker Frame ───────────────────────────────────────────
    ScreenFitScale {
        anchors.fill: parent
        screen: root.screen

        Item {
            id: pickerSurface
            anchors.fill: parent

            RowLayout {
                anchors.fill: parent
                anchors.margins: FileManagerStyle.paneGap
                spacing: FileManagerStyle.paneGap

                // ── Left Places & Drives Rail ───────────────────────────
                Rectangle {
                    Layout.fillHeight: true
                    Layout.preferredWidth: root.width < 840 ? 68 : 216
                    radius: FileManagerStyle.radiusPane
                    color: FileManagerStyle.colSurfaceLow
                    clip: true

                    readonly property bool railCollapsed: root.width < 840

                    Behavior on Layout.preferredWidth {
                        enabled: !FileManagerStyle.reducedMotion
                        animation: FileManagerStyle.motionDefault.numberAnimation.createObject(this)
                    }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 10

                        // Expressive Picker Header Badge
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: parent.parent.railCollapsed ? 0 : 6
                            spacing: 10

                            Item {
                                Layout.preferredWidth: 38
                                Layout.preferredHeight: 38
                                Layout.alignment: parent.parent.parent.railCollapsed ? Qt.AlignHCenter : Qt.AlignVCenter

                                MaterialShape {
                                    anchors.fill: parent
                                    shape: root.mode === "save" || root.mode === "save_files"
                                        ? MaterialShape.Shape.Cookie7Sided
                                        : MaterialShape.Shape.Cookie9Sided
                                    color: FileManagerStyle.colPrimaryContainer
                                }
                                MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: root.mode === "save" || root.mode === "save_files"
                                        ? "save"
                                        : (root.directoryMode ? "folder_open" : "upload_file")
                                    iconSize: 20
                                    color: FileManagerStyle.colOnPrimaryContainer
                                }
                            }

                            ColumnLayout {
                                visible: !parent.parent.parent.railCollapsed
                                Layout.fillWidth: true
                                spacing: 0

                                StyledText {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: root.effectiveTitle
                                    font.family: FileManagerStyle.fontTitle
                                    font.pixelSize: 15
                                    font.weight: Font.Bold
                                    font.variableAxes: FileManagerStyle.axesRound
                                    color: FileManagerStyle.colOnSurface
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: Translation.tr("Files Picker")
                                    font.pixelSize: 11
                                    color: FileManagerStyle.colSubtext
                                }
                            }
                        }

                        Flickable {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            contentWidth: width
                            contentHeight: railCol.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds

                            ColumnLayout {
                                id: railCol
                                width: parent.width
                                spacing: 10

                                M3ERailGroup {
                                    Layout.fillWidth: true
                                    collapsed: root.width < 840
                                    currentLoc: root.currentDir
                                    rows: root.placesList.concat(root.starredFolders).map(p => ({
                                        key: p.path,
                                        loc: p.path,
                                        label: p.label,
                                        icon: p.icon,
                                        active: root.currentDir === p.path
                                    }))
                                    onRowTriggered: row => root.navigateTo(String(row.loc || row.key || ""))
                                }

                                StyledText {
                                    visible: root.width >= 840 && (FileManagerService.roots ?? []).length > 0
                                    Layout.leftMargin: 10
                                    text: Translation.tr("DRIVES")
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                    font.variableAxes: FileManagerStyle.axesCaption
                                    color: FileManagerStyle.colSubtext
                                }

                                M3ERailGroup {
                                    visible: (FileManagerService.roots ?? []).length > 0
                                    Layout.fillWidth: true
                                    collapsed: root.width < 840
                                    currentLoc: root.currentDir
                                    rows: (FileManagerService.roots ?? []).filter(r => r && r.mount && r.mounted !== false).map(r => ({
                                        key: String(r.mount),
                                        loc: String(r.mount),
                                        label: String(r.name || r.label || r.mount),
                                        icon: r.kind === "usb" || r.removable ? "usb" : "hard_drive",
                                        active: root.currentDir === String(r.mount)
                                    }))
                                    onRowTriggered: row => root.navigateTo(String(row.loc || row.key || ""))
                                }
                            }
                        }
                    }
                }

                // ── Right Main Column (Toolbar + Browser + Footer) ──────
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: FileManagerStyle.paneGap

                    // ── Top Toolbar ─────────────────────────────────────
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 56
                        radius: FileManagerStyle.radiusToolbar
                        color: FileManagerStyle.colSurfaceLow

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 8

                            // Connected Back / Forward / Up nav pills
                            Row {
                                spacing: 3
                                Repeater {
                                    model: [
                                        { icon: "arrow_back",    enabled: root.historyIdx > 0, fn: () => root.goBack(), tip: Translation.tr("Back (Alt+Left)") },
                                        { icon: "arrow_forward", enabled: root.historyIdx < (root.history?.length ?? 1) - 1, fn: () => root.goForward(), tip: Translation.tr("Forward (Alt+Right)") },
                                        { icon: "arrow_upward",  enabled: root.currentDir !== "/", fn: () => root.goUp(), tip: Translation.tr("Up (Alt+Up)") }
                                    ]
                                    delegate: RippleButton {
                                        required property var modelData
                                        required property int index
                                        implicitWidth: 38
                                        implicitHeight: 38
                                        topLeftRadius: index === 0 ? 19 : 8
                                        bottomLeftRadius: index === 0 ? 19 : 8
                                        topRightRadius: index === 2 ? 19 : 8
                                        bottomRightRadius: index === 2 ? 19 : 8
                                        padding: 0
                                        enabled: modelData.enabled
                                        colBackground: FileManagerStyle.colSurfaceHigh
                                        colBackgroundHover: FileManagerStyle.colSurfaceHighest
                                        onClicked: modelData.fn()
                                        StyledToolTip { text: modelData.tip }
                                        contentItem: MaterialSymbol {
                                            horizontalAlignment: Text.AlignHCenter
                                            verticalAlignment: Text.AlignVCenter
                                            text: modelData.icon
                                            iconSize: 19
                                            color: parent.enabled ? FileManagerStyle.colOnSurface : Qt.alpha(FileManagerStyle.colOnSurface, 0.32)
                                        }
                                    }
                                }
                            }

                            // Interactive Breadcrumb / Path Input
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 38
                                radius: 19
                                color: FileManagerStyle.colSurfaceHigh
                                clip: true

                                RowLayout {
                                    visible: !root.editingPath
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    spacing: 2

                                    Repeater {
                                        model: root.breadcrumbSegments.slice(-4)
                                        delegate: Row {
                                            required property var modelData
                                            required property int index
                                            spacing: 2
                                            MaterialSymbol {
                                                visible: index > 0
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "chevron_right"
                                                iconSize: 15
                                                color: FileManagerStyle.colSubtext
                                            }
                                            RippleButton {
                                                anchors.verticalCenter: parent.verticalCenter
                                                implicitHeight: 28
                                                implicitWidth: Math.min(160, segTxt.implicitWidth + 16)
                                                buttonRadius: 14
                                                padding: 0
                                                colBackground: "transparent"
                                                colBackgroundHover: FileManagerStyle.colSurfaceHighest
                                                onClicked: root.navigateTo(modelData.path)
                                                contentItem: StyledText {
                                                    id: segTxt
                                                    horizontalAlignment: Text.AlignHCenter
                                                    verticalAlignment: Text.AlignVCenter
                                                    elide: Text.ElideRight
                                                    text: modelData.label
                                                    font.pixelSize: 13
                                                    font.weight: Font.DemiBold
                                                    color: FileManagerStyle.colOnSurface
                                                }
                                            }
                                        }
                                    }

                                    Item {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        TapHandler {
                                            onTapped: {
                                                root.editingPath = true;
                                                pathInput.text = root.currentDir;
                                                pathInput.forceActiveFocus();
                                                pathInput.selectAll();
                                            }
                                        }
                                    }
                                }

                                StyledTextInput {
                                    id: pathInput
                                    visible: root.editingPath
                                    anchors.fill: parent
                                    anchors.leftMargin: 14
                                    anchors.rightMargin: 14
                                    verticalAlignment: TextInput.AlignVCenter
                                    font.pixelSize: 13
                                    color: FileManagerStyle.colOnSurface
                                    onAccepted: {
                                        root.editingPath = false;
                                        root.navigateTo(text);
                                    }
                                    onActiveFocusChanged: {
                                        if (!activeFocus)
                                            root.editingPath = false;
                                    }
                                }
                            }

                            // Compact Search Box
                            Rectangle {
                                Layout.preferredWidth: searchInput.activeFocus || root.searchQuery.length > 0 ? 190 : 120
                                implicitHeight: 38
                                radius: 19
                                color: FileManagerStyle.colSurfaceHigh

                                Behavior on Layout.preferredWidth {
                                    enabled: !FileManagerStyle.reducedMotion
                                    animation: FileManagerStyle.motionFast.numberAnimation.createObject(this)
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 11
                                    anchors.rightMargin: 10
                                    spacing: 6

                                    MaterialSymbol {
                                        text: "search"
                                        iconSize: 17
                                        color: FileManagerStyle.colOnSurfaceVariant
                                    }

                                    StyledTextInput {
                                        id: searchInput
                                        Layout.fillWidth: true
                                        text: root.searchQuery
                                        onTextChanged: root.searchQuery = text
                                        font.pixelSize: 13
                                        color: FileManagerStyle.colOnSurface
                                        StyledText {
                                            visible: searchInput.text.length === 0
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: Translation.tr("Filter…")
                                            font.pixelSize: 13
                                            color: FileManagerStyle.colSubtext
                                        }
                                    }
                                }
                            }

                            // New Folder button
                            RippleButton {
                                implicitWidth: 38
                                implicitHeight: 38
                                buttonRadius: 19
                                padding: 0
                                colBackground: root.creatingFolder ? FileManagerStyle.colPrimaryContainer : FileManagerStyle.colSurfaceHigh
                                colBackgroundHover: FileManagerStyle.colSurfaceHighest
                                onClicked: {
                                    root.creatingFolder = !root.creatingFolder;
                                    if (root.creatingFolder) {
                                        newFolderInput.text = "";
                                        newFolderInput.forceActiveFocus();
                                    }
                                }
                                StyledToolTip { text: Translation.tr("New folder (Ctrl+Shift+N)") }
                                contentItem: MaterialSymbol {
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                    text: "create_new_folder"
                                    iconSize: 19
                                    color: root.creatingFolder ? FileManagerStyle.colOnPrimaryContainer : FileManagerStyle.colOnSurface
                                }
                            }

                            // Hidden files toggle
                            RippleButton {
                                implicitWidth: 38
                                implicitHeight: 38
                                buttonRadius: 19
                                padding: 0
                                colBackground: root.showHidden ? FileManagerStyle.colSecondaryContainer : FileManagerStyle.colSurfaceHigh
                                colBackgroundHover: FileManagerStyle.colSurfaceHighest
                                onClicked: {
                                    root.showHidden = !root.showHidden;
                                    root.reloadDir();
                                }
                                StyledToolTip { text: Translation.tr("Show hidden files (Ctrl+H)") }
                                contentItem: MaterialSymbol {
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                    text: root.showHidden ? "visibility" : "visibility_off"
                                    iconSize: 19
                                    color: root.showHidden ? FileManagerStyle.colOnSecondaryContainer : FileManagerStyle.colOnSurface
                                }
                            }

                            // View & sort split button (same as the file manager's toolbar)
                            Row {
                                id: viewSplit
                                spacing: 3

                                RippleButton {
                                    implicitWidth: 38
                                    implicitHeight: 38
                                    padding: 0
                                    topLeftRadius: 19
                                    bottomLeftRadius: 19
                                    topRightRadius: 6
                                    bottomRightRadius: 6
                                    colBackground: FileManagerStyle.colSurfaceHigh
                                    colBackgroundHover: FileManagerStyle.colSurfaceHighest
                                    onClicked: root.viewMode = (root.viewMode === "grid" ? "list" : "grid")
                                    StyledToolTip { text: root.viewMode === "grid" ? Translation.tr("Switch to list view") : Translation.tr("Switch to grid view") }
                                    contentItem: MaterialSymbol {
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                        text: root.viewMode === "grid" ? "grid_view" : "view_list"
                                        iconSize: 19
                                        color: FileManagerStyle.colOnSurface
                                    }
                                }

                                RippleButton {
                                    id: sortChevBtn
                                    implicitWidth: root.sortMenuOpen ? 38 : 32
                                    implicitHeight: 38
                                    padding: 0
                                    topLeftRadius: root.sortMenuOpen ? 19 : 6
                                    bottomLeftRadius: topLeftRadius
                                    topRightRadius: 19
                                    bottomRightRadius: 19
                                    colBackground: root.sortMenuOpen ? FileManagerStyle.colSecondaryContainer : FileManagerStyle.colSurfaceHigh
                                    colBackgroundHover: root.sortMenuOpen ? FileManagerStyle.colSecondaryContainerHover : FileManagerStyle.colSurfaceHighest

                                    Behavior on implicitWidth {
                                        enabled: !FileManagerStyle.reducedMotion
                                        animation: FileManagerStyle.motionSmall.numberAnimation.createObject(this)
                                    }
                                    Behavior on topLeftRadius {
                                        enabled: !FileManagerStyle.reducedMotion
                                        animation: FileManagerStyle.motionSmall.numberAnimation.createObject(this)
                                    }

                                    onClicked: {
                                        root.sortMenuOpen = true;
                                        pickerMenu.openAtItem(sortChevBtn, [
                                            [
                                                { icon: "grid_view", label: Translation.tr("Grid"), checked: root.viewMode === "grid", onClick: () => { root.viewMode = "grid"; } },
                                                { icon: "view_list", label: Translation.tr("List"), checked: root.viewMode === "list", onClick: () => { root.viewMode = "list"; } }
                                            ],
                                            [
                                                { icon: "sort_by_alpha", label: Translation.tr("Sort by name"), checked: root.sortKey === "name", onClick: () => { root.sortKey = "name"; } },
                                                { icon: "schedule", label: Translation.tr("Sort by date"), checked: root.sortKey === "date", onClick: () => { root.sortKey = "date"; } },
                                                { icon: "straighten", label: Translation.tr("Sort by size"), checked: root.sortKey === "size", onClick: () => { root.sortKey = "size"; } },
                                                { icon: "category", label: Translation.tr("Sort by type"), checked: root.sortKey === "type", onClick: () => { root.sortKey = "type"; } },
                                                { icon: root.sortDir === 1 ? "arrow_downward" : "arrow_upward", label: root.sortDir === 1 ? Translation.tr("Descending") : Translation.tr("Ascending"), onClick: () => { root.sortDir = -root.sortDir; } }
                                            ],
                                            [
                                                { icon: "visibility", label: Translation.tr("Show hidden files"), checked: root.showHidden, onClick: () => { root.showHidden = !root.showHidden; root.reloadDir(); } }
                                            ]
                                        ], { align: "right", width: 250, onClose: () => { root.sortMenuOpen = false; } });
                                    }

                                    StyledToolTip { text: Translation.tr("View & sort options") }
                                    contentItem: MaterialSymbol {
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                        text: "keyboard_arrow_down"
                                        iconSize: 19
                                        rotation: root.sortMenuOpen ? 180 : 0
                                        color: root.sortMenuOpen ? FileManagerStyle.colOnSecondaryContainer : FileManagerStyle.colOnSurface
                                        Behavior on rotation {
                                            enabled: !FileManagerStyle.reducedMotion
                                            animation: FileManagerStyle.motionFast.numberAnimation.createObject(this)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ── Inline New Folder bar (when Ctrl+Shift+N active) ─
                    Rectangle {
                        visible: root.creatingFolder
                        Layout.fillWidth: true
                        implicitHeight: 50
                        radius: 20
                        color: FileManagerStyle.colPrimaryContainer

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 10
                            spacing: 10

                            MaterialSymbol {
                                text: "create_new_folder"
                                iconSize: 20
                                color: FileManagerStyle.colOnPrimaryContainer
                            }

                            StyledTextInput {
                                id: newFolderInput
                                Layout.fillWidth: true
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                color: FileManagerStyle.colOnPrimaryContainer
                                onAccepted: createFolderBtn.clicked()
                                StyledText {
                                    visible: newFolderInput.text.length === 0
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: Translation.tr("New folder name…")
                                    font.pixelSize: 13
                                    color: Qt.alpha(FileManagerStyle.colOnPrimaryContainer, 0.7)
                                }
                            }

                            RippleButton {
                                id: createFolderBtn
                                implicitHeight: 34
                                implicitWidth: 88
                                buttonRadius: 17
                                padding: 0
                                colBackground: FileManagerStyle.colPrimary
                                colBackgroundHover: FileManagerStyle.colPrimaryHover
                                onClicked: {
                                    const name = newFolderInput.text.trim();
                                    if (name.length === 0) return;
                                    FileManagerService.createFolder(root.currentDir, name, res => {
                                        root.creatingFolder = false;
                                        if (res && res.ok)
                                            root.navigateTo(String(res.path || (root.currentDir + "/" + name)));
                                        else
                                            root.reloadDir();
                                    });
                                }
                                contentItem: StyledText {
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                    text: Translation.tr("Create")
                                    font.pixelSize: 12
                                    font.weight: Font.Bold
                                    color: FileManagerStyle.colOnPrimary
                                }
                            }
                        }
                    }

                    // ── Virtualized File Browser Pane ───────────────────
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: FileManagerStyle.radiusPane
                        color: FileManagerStyle.colSurfaceLow
                        clip: true

                        // Grid View (virtualized, reuses FileTileDelegate for rounded M3E previews)
                        GridView {
                            id: pickerGrid
                            visible: root.viewMode === "grid" && root.visibleItems.length > 0
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 14
                            topMargin: 10
                            bottomMargin: 16
                            clip: true
                            cacheBuffer: 380
                            interactive: false
                            readonly property int cols: Math.max(2, Math.floor(width / (root.tileSize + 14)))
                            cellWidth: Math.floor(width / cols)
                            cellHeight: Math.round(cellWidth + 54)
                            model: root.viewMode === "grid" ? root.visibleItems : []

                            TouchpadScrollHandler {
                                flickable: pickerGrid
                                forceEnabled: true
                                bounce: true
                                scrollAllowed: pickerGrid.visible
                            }
                            ScrollBar.vertical: StyledScrollBar {}

                            delegate: FileTileDelegate {
                                required property var modelData
                                width: pickerGrid.cellWidth
                                height: pickerGrid.cellHeight
                                item: modelData
                                tileSize: root.tileSize
                                selected: !!root.selectedMap[modelData.path]
                                dragEnabled: false
                                onClicked: mouse => root.selectItem(modelData, mouse.modifiers)
                                onDoubleClicked: root.activateItem(modelData)
                            }
                        }

                        // List View (virtualized)
                        ListView {
                            id: pickerList
                            visible: root.viewMode === "list" && root.visibleItems.length > 0
                            anchors.fill: parent
                            anchors.margins: 10
                            clip: true
                            spacing: 2
                            cacheBuffer: 320
                            model: root.viewMode === "list" ? root.visibleItems : []

                            TouchpadScrollHandler { flickable: pickerList; forceEnabled: true; bounce: true }
                            ScrollBar.vertical: StyledScrollBar {}

                            delegate: Rectangle {
                                required property var modelData
                                required property int index
                                width: pickerList.width
                                height: 46
                                radius: isSel ? 14 : 18
                                readonly property bool isDir: !!(modelData.isDir || modelData.kind === "folder")
                                readonly property bool isSel: !!root.selectedMap[modelData.path]
                                color: isSel
                                    ? FileManagerStyle.colSecondaryContainer
                                    : (rowHover.hovered ? FileManagerStyle.colLayer2Hover : "transparent")

                                HoverHandler { id: rowHover }
                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: mouse => root.selectItem(modelData, mouse.modifiers)
                                    onDoubleClicked: root.activateItem(modelData)
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 14
                                    spacing: 12

                                    MaterialSymbol {
                                        text: isDir ? "folder" : Fmt.iconForItem(modelData)
                                        fill: isDir ? 1 : 0
                                        iconSize: 22
                                        color: isDir ? FileManagerStyle.colPrimary : FileManagerStyle.colOnSurfaceVariant
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                        text: String(modelData.name ?? "")
                                        font.pixelSize: 13
                                        font.weight: isSel ? Font.Bold : Font.Medium
                                        color: isSel ? FileManagerStyle.colOnSecondaryContainer : FileManagerStyle.colOnSurface
                                    }

                                    StyledText {
                                        text: isDir ? Translation.tr("Folder") : Fmt.fmtSize(Number(modelData.size ?? 0), 1)
                                        font.pixelSize: 12
                                        color: FileManagerStyle.colSubtext
                                    }
                                }
                            }
                        }

                        // Empty state
                        M3EEmptyState {
                            visible: !root.loading && root.visibleItems.length === 0
                            anchors.centerIn: parent
                            shape: MaterialShape.Shape.Cookie6Sided
                            icon: root.searchQuery.length > 0 ? "search_off" : "folder_open"
                            title: root.searchQuery.length > 0
                                ? Translation.tr("No matching items")
                                : (root.directoryMode ? Translation.tr("No subfolders here") : Translation.tr("This folder is empty"))
                            subtitle: root.directoryMode
                                ? Translation.tr("You can still select this folder using the button below")
                                : Translation.tr("Try another folder or change the file filter")
                        }
                    }

                    // ── Bottom Portal Action & Options Bar ──────────────
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: footerCol.implicitHeight + 24
                        radius: FileManagerStyle.radiusToolbar
                        color: FileManagerStyle.colSurfaceLow

                        ColumnLayout {
                            id: footerCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: 14
                            anchors.rightMargin: 14
                            spacing: 10

                            // SaveFile filename bar + name conflict banner
                            ColumnLayout {
                                visible: root.mode === "save"
                                Layout.fillWidth: true
                                spacing: 8

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 42
                                    radius: 21
                                    color: FileManagerStyle.colSurfaceHigh

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 14
                                        anchors.rightMargin: 14
                                        spacing: 10

                                        StyledText {
                                            text: Translation.tr("Name")
                                            font.pixelSize: 12
                                            font.weight: Font.Bold
                                            color: FileManagerStyle.colSubtext
                                        }

                                        StyledTextInput {
                                            id: saveNameInput
                                            Layout.fillWidth: true
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                            color: FileManagerStyle.colOnSurface
                                            onAccepted: root.acceptAndQuit()
                                        }
                                    }
                                }

                                Rectangle {
                                    visible: root.saveConflicts.length > 0
                                    Layout.fillWidth: true
                                    implicitHeight: 38
                                    radius: 14
                                    color: FileManagerStyle.colTertiaryContainer

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 12
                                        anchors.rightMargin: 12
                                        spacing: 8

                                        MaterialSymbol {
                                            text: "file_copy"
                                            iconSize: 18
                                            color: FileManagerStyle.colOnTertiaryContainer
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            elide: Text.ElideRight
                                            text: Translation.tr("This name is already in use. It will be saved as “%1”.")
                                                .arg(String(root.saveConflicts[0]?.free ?? "").replace(/^.*\//, ""))
                                            font.pixelSize: 12
                                            font.weight: Font.DemiBold
                                            color: FileManagerStyle.colOnTertiaryContainer
                                        }
                                    }
                                }
                            }

                            // SaveFiles summary strip
                            Rectangle {
                                visible: root.mode === "save_files"
                                Layout.fillWidth: true
                                implicitHeight: 36
                                radius: 14
                                color: FileManagerStyle.colSurfaceHigh

                                StyledText {
                                    anchors.fill: parent
                                    anchors.leftMargin: 14
                                    anchors.rightMargin: 14
                                    verticalAlignment: Text.AlignVCenter
                                    elide: Text.ElideRight
                                    text: Translation.tr("Saving %1 files into %2")
                                        .arg((root.saveFilesList ?? []).length)
                                        .arg(root.currentDir)
                                        + (root.saveConflicts.length > 0
                                            ? " · " + Translation.tr("%1 already there, will be numbered").arg(root.saveConflicts.length)
                                            : "")
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    color: FileManagerStyle.colOnSurface
                                }
                            }

                            // Optional Portal `choices` (checkboxes / option pills)
                            Flow {
                                visible: (root.choices ?? []).length > 0
                                Layout.fillWidth: true
                                spacing: 8

                                Repeater {
                                    model: root.choices ?? []
                                    delegate: M3EChip {
                                        id: choiceChip
                                        required property var modelData
                                        required property int index
                                        readonly property bool isBool: !(Array.isArray(modelData.options) && modelData.options.length > 0)
                                        readonly property string currentOptLabel: {
                                            if (isBool) return String(modelData.label ?? "");
                                            const opts = modelData.options ?? [];
                                            for (let i = 0; i < opts.length; i++) {
                                                if (String(opts[i][0]) === String(modelData.selected))
                                                    return `${modelData.label}: ${opts[i][1]}`;
                                            }
                                            return String(modelData.label ?? "");
                                        }
                                        label: currentOptLabel
                                        selected: isBool ? String(modelData.selected) === "true" : true
                                        onClicked: {
                                            if (isBool) {
                                                const next = (root.choices ?? []).slice();
                                                next[index] = Object.assign({}, modelData, {
                                                    selected: String(modelData.selected) === "true" ? "false" : "true"
                                                });
                                                root.choices = next;
                                            } else {
                                                const opts = modelData.options ?? [];
                                                const items = opts.map(o => ({
                                                    label: String(o[1]),
                                                    checked: String(o[0]) === String(modelData.selected),
                                                    onClick: () => {
                                                        const next = (root.choices ?? []).slice();
                                                        next[index] = Object.assign({}, modelData, { selected: String(o[0]) });
                                                        root.choices = next;
                                                    }
                                                }));
                                                const pt = choiceChip.mapToItem(pickerSurface, 0, 0);
                                                pickerMenu.openAtPoint(pt.x, Math.max(16, pt.y - 120), [items], {});
                                            }
                                        }
                                    }
                                }
                            }

                            // Main footer controls row: Filter dropdown + Cancel + Accept
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 10

                                RippleButton {
                                    id: filterBtn
                                    visible: (root.filters ?? []).length > 0 && !root.directoryMode
                                    implicitHeight: 40
                                    implicitWidth: Math.min(280, Math.max(128, filterBtnLabel.implicitWidth + 72))
                                    buttonRadius: 20
                                    padding: 0
                                    colBackground: FileManagerStyle.colSurfaceHigh
                                    colBackgroundHover: FileManagerStyle.colSurfaceHighest
                                    onClicked: {
                                        const groups = [(root.filters ?? []).map((f, idx) => ({
                                            label: String(f.name || Translation.tr("All files")),
                                            checked: idx === root.currentFilterIndex,
                                            onClick: () => { root.currentFilterIndex = idx; }
                                        }))];
                                        const pt = filterBtn.mapToItem(pickerSurface, 0, 0);
                                        pickerMenu.openAtPoint(pt.x, Math.max(16, pt.y - Math.min(240, (root.filters.length * 42) + 20)), groups, { width: 280 });
                                    }
                                    contentItem: Item {
                                        anchors.fill: parent
                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 14
                                            anchors.rightMargin: 12
                                            spacing: 6

                                            MaterialSymbol {
                                                Layout.alignment: Qt.AlignVCenter
                                                text: "filter_list"
                                                iconSize: 17
                                                color: FileManagerStyle.colOnSurfaceVariant
                                            }
                                            StyledText {
                                                id: filterBtnLabel
                                                Layout.fillWidth: true
                                                Layout.alignment: Qt.AlignVCenter
                                                verticalAlignment: Text.AlignVCenter
                                                elide: Text.ElideRight
                                                text: String(root.activeFilterObj?.name ?? Translation.tr("All files"))
                                                font.pixelSize: 13
                                                font.weight: Font.DemiBold
                                                color: FileManagerStyle.colOnSurface
                                            }
                                            MaterialSymbol {
                                                Layout.alignment: Qt.AlignVCenter
                                                text: "expand_more"
                                                iconSize: 17
                                                color: FileManagerStyle.colOnSurfaceVariant
                                            }
                                        }
                                    }
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: {
                                        if (root.directoryMode)
                                            return root.selectedPaths.length > 0
                                                ? Translation.tr("%1 selected").arg(root.selectedPaths.length)
                                                : root.currentDir;
                                        if (root.selectedPaths.length > 0)
                                            return Translation.tr("%1 selected").arg(root.selectedPaths.length);
                                        return Translation.tr("%1 items").arg(root.visibleItems.length);
                                    }
                                    font.pixelSize: 12
                                    color: FileManagerStyle.colSubtext
                                }

                                RippleButton {
                                    implicitHeight: saveSplit.visible ? saveSplit.implicitHeight : 42
                                    implicitWidth: 104
                                    buttonRadius: implicitHeight / 2
                                    padding: 0
                                    colBackground: FileManagerStyle.colSecondaryContainer
                                    colBackgroundHover: FileManagerStyle.colSecondaryContainerHover
                                    onClicked: root.cancelAndQuit()
                                    contentItem: StyledText {
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                        text: Translation.tr("Cancel")
                                        font.pixelSize: 13
                                        font.weight: Font.Bold
                                        color: FileManagerStyle.colOnSecondaryContainer
                                    }
                                }

                                RippleButton {
                                    visible: !saveSplit.visible
                                    implicitHeight: 42
                                    implicitWidth: Math.max(120, acceptTxt.implicitWidth + 36)
                                    buttonRadius: 21
                                    padding: 0
                                    enabled: root.canAccept
                                    colBackground: root.canAccept ? FileManagerStyle.colPrimary : FileManagerStyle.colSurfaceHigh
                                    colBackgroundHover: FileManagerStyle.colPrimaryHover
                                    onClicked: root.acceptAndQuit()
                                    contentItem: StyledText {
                                        id: acceptTxt
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                        text: root.effectiveAcceptLabel
                                        font.pixelSize: 13
                                        font.weight: Font.Bold
                                        color: root.canAccept ? FileManagerStyle.colOnPrimary : FileManagerStyle.colSubtext
                                    }
                                }

                                M3EActionSplitButton {
                                    id: saveSplit
                                    visible: root.mode === "save" || root.mode === "save_files"
                                    enabled: root.canAccept
                                    opacity: enabled ? 1 : 0.4
                                    symbol: "save"
                                    label: root.effectiveAcceptLabel
                                    menuHost: pickerMenu
                                    menuTooltip: Translation.tr("More save options")
                                    onClicked: root.acceptAndQuit()
                                    groups: [
                                        [{ icon: "save", label: root.effectiveAcceptLabel, onClick: () => root.acceptAndQuit() }],
                                        [{ icon: "file_save", label: Translation.tr("Overwrite"), danger: true, disabled: !root.canOverwrite, onClick: () => root.submitSave(true) }]
                                    ]
                                }
                            }
                        }
                    }
                }
            }

            M3EGroupedMenu {
                id: pickerMenu
            }
        }
    }
}
