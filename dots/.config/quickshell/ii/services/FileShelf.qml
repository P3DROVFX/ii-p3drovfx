pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions
import "../modules/ii/dock/utilities/UtilityFiles.js" as UtilityFiles

/**
 * The drop shelf: files left halfway through a drag, to be picked up later.
 *
 * One store for every surface that shows it - the dock's Shelf tile, the
 * desktop Drop Shelf widgets, the island's shelf activity - so a file dropped
 * on one is waiting on all of them. Kept in Persistent (paths only, newest
 * last), so the shelf survives a restart.
 */
Singleton {
    id: root

    readonly property var items: Persistent.ready ? Array.from(Persistent.states.dockUtilities.shelf ?? []) : []
    readonly property int count: root.items.length
    readonly property string newest: root.count > 0 ? root.items[root.count - 1] : ""
    // Whether a file dragged off the shelf leaves it (Settings → Dock → Shelf).
    readonly property bool removeAfterDrag: Config.options?.dock?.utilities?.shelf?.removeAfterDrag ?? false

    // Urls or paths, as a drop hands them over; already-shelved ones move to the top.
    function add(urls) {
        if (!Persistent.ready)
            return;
        const incoming = UtilityFiles.dedupe(Array.from(urls ?? []).map(url => String(url)));
        if (incoming.length === 0)
            return;
        Persistent.states.dockUtilities.shelf = UtilityFiles.dedupe(root.items.filter(path => incoming.indexOf(path) < 0).concat(incoming));
    }

    // ── The phone's recents ──────────────────────────────────────────────
    // The newest things on the phone sit on the shelf as `phone:<id>` entries, ahead of the
    // files left here. Only their thumbnail is on this PC: the original is fetched when the
    // pointer lingers on it or it is dragged, a video is read through the phone's mounted
    // folder. Surfaces that show them call watchPhone(true) while they are on screen.
    readonly property bool phoneEnabled: Config.options?.dock?.utilities?.shelf?.phoneRecents ?? true
    readonly property bool phoneAvailable: PhoneGalleryService.cardVisible && IiLinkService.hasPeers
    readonly property int phoneLimit: 6

    function setPhoneEnabled(on) {
        if (Config.options?.dock?.utilities?.shelf)
            Config.options.dock.utilities.shelf.phoneRecents = Boolean(on);
    }

    function togglePhoneEnabled() {
        root.setPhoneEnabled(!root.phoneEnabled);
    }
    property var _hiddenPhone: ({})
    property int _watching: 0
    property bool _watchApplied: false
    readonly property bool _wantPhone: root.phoneEnabled && root._watching > 0
    on_WantPhoneChanged: {
        if (root._wantPhone === root._watchApplied)
            return;
        root._watchApplied = root._wantPhone;
        PhoneGalleryService.watchRecents(root._wantPhone);
    }

    function watchPhone(on) {
        root._watching = Math.max(0, root._watching + (on ? 1 : -1));
    }

    readonly property var phoneEntries: !root._wantPhone ? [] : PhoneGalleryService.recents
        .filter(it => !root._hiddenPhone[String(it.id)])
        .slice(0, root.phoneLimit)
        .map(it => "phone:" + it.id)
    // ── Linked PCs' shelves ──────────────────────────────────────────────
    // Each linked PC that is connected lends its shelf as `pc:<fp>:<id>` entries: name and
    // thumbnail only, the file comes over when dragged or opened (IiLinkService.pcShelfGet).
    readonly property bool pcEnabled: IiLinkService.pcLinkEnabled
    property var _hiddenPc: ({})
    readonly property var pcEntries: {
        void IiLinkService.pcShelfRevision;
        if (!root.pcEnabled)
            return [];
        const out = [];
        for (const fp of Object.keys(IiLinkService.pcConnections)) {
            for (const it of IiLinkService.pcShelves[fp] ?? []) {
                const key = `pc:${fp}:${it.id}`;
                if (!root._hiddenPc[key])
                    out.push(key);
            }
        }
        return out;
    }

    function isPc(path) {
        return String(path).startsWith("pc:");
    }

    /** A phone's or another PC's entry: not a file on this PC (yet). */
    function isRemote(path) {
        return root.isPhone(path) || root.isPc(path);
    }

    function pcItem(path) {
        if (!root.isPc(path))
            return null;
        void IiLinkService.pcShelfRevision;
        const parts = String(path).split(":");
        return (IiLinkService.pcShelves[parts[1]] ?? []).find(it => it.id === parts[2]) ?? null;
    }

    function _pcKey(path) {
        return String(path).slice(3);
    }

    /** The linked PC an entry comes from, for a label. */
    function pcName(path) {
        const fp = String(path).split(":")[1] ?? "";
        return IiLinkService.pcConnections[fp]?.name ?? "";
    }

    /** Files dropped on "Send to <PC>". */
    function sendToPc(fp, urls) {
        IiLinkService.sendToPc(fp, urls);
    }

    // ── Active connected phone for send / clipboard / file picker ────────
    readonly property string activePhoneDev: {
        const active = String(KdeConnectService.activeDeviceId ?? "");
        if (active.startsWith("iitools:")) {
            const id = active.slice(8);
            if (IiLinkService.connections[id] !== undefined)
                return id;
        }
        const ids = Object.keys(IiLinkService.connections ?? {});
        return ids.length > 0 ? ids[0] : "";
    }
    readonly property bool phoneConnected: root.activePhoneDev !== "" || KdeConnectService.adbReachable
    readonly property string activePhoneName: {
        if (root.activePhoneDev !== "") {
            const peer = (IiLinkService.peers ?? []).find(p => p.id === root.activePhoneDev);
            if (peer?.name)
                return peer.name;
        }
        return KdeConnectService.activeDeviceDisplayName || Translation.tr("Phone");
    }

    /** Sends one or more local files / URLs directly to the connected phone (ii link, or ADB fallback). */
    function sendToPhone(urls): bool {
        const raw = Array.from(urls ?? []).map(u => {
            const s = String(u ?? "").trim();
            if (s.startsWith("file://"))
                return FileUtils.trimFileProtocol(decodeURIComponent(s));
            return s;
        }).filter(p => p !== "" && !root.isRemote(p));
        if (raw.length === 0)
            return false;

        if (root.activePhoneDev !== "") {
            let sent = 0;
            for (const p of raw) {
                if (IiLinkService.sendFileToPhone(root.activePhoneDev, p))
                    sent++;
            }
            if (sent > 0) {
                Notifications.publishInternalNotification({
                    appName: "ii tools",
                    appIcon: "smartphone",
                    summary: Translation.tr("Sent to %1").arg(root.activePhoneName),
                    body: sent === 1 ? UtilityFiles.baseName(raw[0]) : Translation.tr("%1 files").arg(sent),
                    phone: true
                });
                return true;
            }
        }

        if (KdeConnectService.adbReachable) {
            KdeConnectService.withAdbTarget(args => {
                const adbArgs = Array.isArray(args) ? args : [];
                for (const p of raw) {
                    Quickshell.execDetached(["adb"].concat(adbArgs).concat(["push", p, "/sdcard/Download/"]));
                }
            });
            Notifications.publishInternalNotification({
                appName: "ii tools",
                appIcon: "smartphone",
                summary: Translation.tr("Sent to %1").arg(root.activePhoneName),
                body: raw.length === 1 ? UtilityFiles.baseName(raw[0]) : Translation.tr("%1 files").arg(raw.length),
                phone: true
            });
            return true;
        }
        return false;
    }

    // Native file picker (for picking arbitrary files from the phone's mounted storage or PC).
    Process {
        id: filePickerProc
        property bool copySingleImage: false
        stdout: StdioCollector {}
        onExited: code => {
            const out = String(stdout.text ?? "").trim();
            const shouldCopy = filePickerProc.copySingleImage;
            filePickerProc.copySingleImage = false;
            if (code !== 0 || out === "")
                return;
            const picked = out.split(/\r?\n/).map(s => s.trim()).filter(s => s !== "");
            if (picked.length === 0)
                return;
            root.add(picked);
            if (shouldCopy && picked.length === 1 && UtilityFiles.isImage(picked[0]))
                IiLinkService.copyFileToClipboard(picked[0]);
        }
    }

    // ── Inline Phone Files Browser (for ShelfPanel's Phone Files tab) ────
    readonly property string phoneMountDir: {
        const dev = root.activePhoneDev;
        return dev !== "" ? String(IiLinkService.filesMounts[dev]?.dir ?? "") : "";
    }
    readonly property bool phoneFilesCapable: root.activePhoneDev !== ""
        && IiLinkService.filesEnabled
        && (IiLinkService.phoneCaps[root.activePhoneDev] ?? []).includes("files")
    property string phoneBrowseSubpath: ""
    property var phoneDirEntries: []
    property bool phoneDirLoading: false
    property string phoneDirError: ""

    Process {
        id: phoneDirLister
        property string baseDir: ""
        property string subpath: ""
        stdout: StdioCollector {}
        onExited: code => {
            root.phoneDirLoading = false;
            if (code !== 0) {
                root.phoneDirEntries = [];
                root.phoneDirError = Translation.tr("Could not read folder");
                return;
            }
            const dirs = [];
            const files = [];
            const base = phoneDirLister.baseDir.replace(/\/+$/, "");
            for (const line of String(stdout.text ?? "").split("\n")) {
                if (!line)
                    continue;
                const parts = line.split("\t");
                if (parts.length < 4)
                    continue;
                const kind = parts[0];
                const mtime = Math.round(Number(parts[1]) * 1000);
                const size = Number(parts[2]) || 0;
                const fullPath = parts.slice(3).join("\t");
                const name = UtilityFiles.baseName(fullPath);
                if (!name)
                    continue;
                const rel = fullPath.startsWith(base + "/") ? fullPath.slice(base.length + 1) : name;
                const entry = {
                    path: fullPath,
                    rel: rel,
                    name: name,
                    isDir: kind === "d",
                    size: size,
                    modified: mtime
                };
                if (entry.isDir)
                    dirs.push(entry);
                else
                    files.push(entry);
            }
            dirs.sort((a, b) => a.name.localeCompare(b.name));
            files.sort((a, b) => b.modified - a.modified);
            root.phoneDirError = "";
            root.phoneDirEntries = dirs.concat(files).slice(0, 80);
        }
    }

    function _listMountedPhoneDir(mountDir, subpath): void {
        const cleanBase = String(mountDir ?? "").replace(/\/+$/, "");
        const cleanSub = String(subpath ?? "").replace(/^\/+|\/+$/g, "");
        if (cleanBase === "") {
            root.phoneDirLoading = false;
            root.phoneDirEntries = [];
            return;
        }
        const target = cleanSub === "" ? cleanBase : `${cleanBase}/${cleanSub}`;
        root.phoneBrowseSubpath = cleanSub;
        root.phoneDirLoading = true;
        root.phoneDirError = "";
        phoneDirLister.running = false;
        phoneDirLister.baseDir = cleanBase;
        phoneDirLister.subpath = cleanSub;
        phoneDirLister.command = [
            "sh", "-c",
            'target="$1"; [ -d "$target" ] || exit 1; find "$target" -mindepth 1 -maxdepth 1 ! -name ".*" -printf "%y\\t%T@\\t%s\\t%p\\n" 2>/dev/null | head -n 160',
            "sh", target
        ];
        phoneDirLister.running = true;
    }

    /** Lists a folder inside the phone's mounted storage, mounting automatically if needed. */
    function browsePhoneDir(subpath): void {
        const cleanSub = String(subpath ?? "").replace(/^\/+|\/+$/g, "");
        root.phoneBrowseSubpath = cleanSub;
        const dev = root.activePhoneDev;
        if (dev === "") {
            root.phoneDirEntries = [];
            root.phoneDirError = Translation.tr("Phone not connected");
            return;
        }
        const existing = IiLinkService.filesMounts[dev];
        if (existing?.dir) {
            root._listMountedPhoneDir(existing.dir, cleanSub);
            return;
        }
        if (!root.phoneFilesCapable) {
            root.phoneDirEntries = [];
            root.phoneDirError = Translation.tr("Enable Files in ii tools on the phone");
            return;
        }
        root.phoneDirLoading = true;
        root.phoneDirError = "";
        IiLinkService.mountPhoneFiles(dev, (dir, openPath) => {
            if (!dir) {
                root.phoneDirLoading = false;
                root.phoneDirError = Translation.tr("Could not mount phone storage");
                return;
            }
            root._listMountedPhoneDir(dir, root.phoneBrowseSubpath);
        }, true);
    }

    function browsePhoneUp(): void {
        const cur = root.phoneBrowseSubpath;
        if (cur === "")
            return;
        const idx = cur.lastIndexOf("/");
        root.browsePhoneDir(idx > 0 ? cur.slice(0, idx) : "");
    }

    function formatSize(bytes): string {
        const b = Number(bytes) || 0;
        if (b < 1024)
            return `${b} B`;
        if (b < 1024 * 1024)
            return `${(b / 1024).toFixed(0)} KB`;
        if (b < 1024 * 1024 * 1024)
            return `${(b / (1024 * 1024)).toFixed(1)} MB`;
        return `${(b / (1024 * 1024 * 1024)).toFixed(2)} GB`;
    }

    /** Mounts the phone's storage if needed and opens a file picker directly inside it to add any file to the shelf. */
    function pickPhoneFiles(): void {
        if (filePickerProc.running)
            return;
        const dev = root.activePhoneDev;
        const launchPicker = dir => {
            const startDir = dir ? (dir.endsWith("/") ? dir : dir + "/") : "";
            filePickerProc.copySingleImage = true;
            filePickerProc.command = [
                "sh", "-c",
                'if command -v zenity >/dev/null 2>&1; then zenity --file-selection --multiple --separator="\n" --title="$1" ${2:+--filename="$2"}; elif command -v kdialog >/dev/null 2>&1; then kdialog --getopenfilename --multiple --separate-output "${2:-$HOME}" --title "$1"; fi',
                "sh",
                Translation.tr("Pick files from %1").arg(root.activePhoneName),
                startDir
            ];
            filePickerProc.running = true;
        };
        if (dev !== "" && IiLinkService.filesEnabled && (IiLinkService.phoneCaps[dev] ?? []).includes("files")) {
            const existing = IiLinkService.filesMounts[dev];
            if (existing?.dir) {
                launchPicker(existing.dir);
            } else {
                IiLinkService.mountPhoneFiles(dev, (dir, openPath) => {
                    launchPicker(openPath || dir);
                }, false);
            }
        } else {
            launchPicker("");
        }
    }

    // What a per-file view lists: the phone's recents, the linked PCs' shelves, then this
    // shelf's files, newest first.
    readonly property var entries: root.phoneEntries.concat(root.pcEntries, root.items.slice().reverse())
    readonly property int entryCount: root.entries.length
    // Bumps when a thumbnail or an original lands, for bindings on thumbUrl() and ready().
    readonly property int phoneRevision: PhoneGalleryService.thumbRevision + Object.keys(PhoneGalleryService.fullPaths).length + IiLinkService.pcShelfRevision

    function isPhone(path) {
        return String(path).startsWith("phone:");
    }

    function phoneItem(path) {
        return root.isPhone(path) ? PhoneGalleryService.recentById(String(path).slice(6)) : null;
    }

    function name(path) {
        const pc = root.pcItem(path);
        if (pc)
            return pc.name;
        const item = root.phoneItem(path);
        return item ? String(item.name ?? "") : UtilityFiles.baseName(String(path));
    }

    function isImage(path) {
        if (root.isPc(path))
            return root.pcItem(path)?.image === true;
        return root.isPhone(path) ? root.phoneItem(path) !== null : UtilityFiles.isImage(String(path));
    }

    function thumbUrl(path) {
        void root.phoneRevision;
        if (root.isPc(path))
            return root.pcItem(path)?.thumbPath ?? "";
        const item = root.phoneItem(path);
        return item ? PhoneGalleryService.thumbPath(item.id) : "";
    }

    /** The paths as files on this PC, or null while a phone one is not here yet (and it is on its way). */
    function resolve(paths) {
        const out = [];
        let waiting = false;
        for (const path of Array.from(paths ?? [])) {
            if (root.isPc(path)) {
                const key = root._pcKey(path);
                const local = IiLinkService.pcShelfLocal[key] ?? "";
                if (local === "") {
                    waiting = true;
                    const parts = key.split(":");
                    IiLinkService.pcShelfGet(parts[0], parts[1]);
                } else {
                    out.push(local);
                }
                continue;
            }
            if (!root.isPhone(path)) {
                out.push(String(path));
                continue;
            }
            const item = root.phoneItem(path);
            const local = item ? PhoneGalleryService.localPath(item) : "";
            if (local === "") {
                waiting = true;
                if (item)
                    PhoneGalleryService.prepare(item);
            } else {
                out.push(local);
            }
        }
        return waiting ? null : out;
    }

    function prepare(path) {
        if (root.isPc(path)) {
            const parts = root._pcKey(path).split(":");
            IiLinkService.pcShelfGet(parts[0], parts[1]);
            return;
        }
        const item = root.phoneItem(path);
        if (item)
            PhoneGalleryService.prepare(item);
    }

    /** 0..1 while a phone entry is being brought over, -1 otherwise. */
    function progress(path) {
        void root.phoneRevision;
        if (root.isPc(path))
            return IiLinkService.pcShelfProgress[root._pcKey(path)] ?? -1;
        const item = root.phoneItem(path);
        return item ? PhoneGalleryService.prepareProgress(item) : -1;
    }

    // Opened or copied as soon as it arrives, when the click came before the file did.
    property var _openWhenReady: ({})
    property var _copyWhenReady: ({})

    function copyToClipboard(path): bool {
        const local = root.resolve([path]);
        if (local && local.length > 0) {
            return IiLinkService.copyFileToClipboard(local[0]);
        }
        const next = Object.assign({}, root._copyWhenReady);
        next[path] = true;
        root._copyWhenReady = next;
        return true;
    }

    function open(path) {
        const local = root.resolve([path]);
        if (local && local.length > 0) {
            Quickshell.execDetached(["xdg-open", local[0]]);
            return;
        }
        const next = Object.assign({}, root._openWhenReady);
        next[path] = true;
        root._openWhenReady = next;
    }

    function _openArrived() {
        for (const path of Object.keys(root._openWhenReady)) {
            const local = root.resolve([path]);
            if (!local)
                continue;
            const next = Object.assign({}, root._openWhenReady);
            delete next[path];
            root._openWhenReady = next;
            Quickshell.execDetached(["xdg-open", local[0]]);
        }
        for (const path of Object.keys(root._copyWhenReady)) {
            const local = root.resolve([path]);
            if (!local)
                continue;
            const next = Object.assign({}, root._copyWhenReady);
            delete next[path];
            root._copyWhenReady = next;
            IiLinkService.copyFileToClipboard(local[0]);
        }
    }

    Connections {
        target: IiLinkService
        function onFilesMountsChanged() {
            root._openArrived();
        }
    }

    Connections {
        target: PhoneGalleryService
        function onFullPathsChanged() {
            root._openArrived();
        }
    }

    Connections {
        target: IiLinkService
        function onPcShelfLocalChanged() {
            root._openArrived();
        }
    }

    function remove(path) {
        if (root.isPc(path)) {
            const next = Object.assign({}, root._hiddenPc);
            next[String(path)] = true;
            root._hiddenPc = next;
            return;
        }
        if (root.isPhone(path)) {
            const next = Object.assign({}, root._hiddenPhone);
            next[String(path).slice(6)] = true;
            root._hiddenPhone = next;
            return;
        }
        if (Persistent.ready)
            Persistent.states.dockUtilities.shelf = root.items.filter(item => item !== path);
    }

    function clear() {
        if (Persistent.ready)
            Persistent.states.dockUtilities.shelf = [];
    }

    // After a drag out: honours removeAfterDrag for the paths that left.
    function dragged(paths) {
        if (!root.removeAfterDrag)
            return;
        const gone = Array.from(paths ?? []);
        if (Persistent.ready)
            Persistent.states.dockUtilities.shelf = root.items.filter(item => gone.indexOf(item) < 0);
    }
}
