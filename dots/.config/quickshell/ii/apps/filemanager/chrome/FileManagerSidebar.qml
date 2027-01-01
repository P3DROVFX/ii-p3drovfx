pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell.Widgets
import QtQml.Models
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import ".."
import "../FileManagerFormat.js" as Fmt

/**
 * Material 3 Expressive responsive collapsible sidebar (ClockRail + Sidebar.tsx).
 *
 * Composes shared shell widgets (`M3ERailGroup`, `M3ERailItem`, `M3ECollapsibleSection`)
 * with 100% real system data (XDG places, /proc/mounts & GVFS drives/devices, XDG Trash count,
 * real OS user/host, and tracked Git repositories). Zero hardcoded mock data.
 */
Item {
    id: root

    required property var store
    property var menuHost: null
    property Item dragSurface: null
    property bool forceCollapsed: false
    property real sidebarScale: 1.0
    property int trashCount: 0
    property string dragOverKey: ""
    property string dragPinGroupId: ""

    readonly property bool editing: !!(root.store?.sideEdit && !root.collapsed)
    readonly property bool dragHasFolders: !!(root.store?.dragActive && (root.store?.dragFolderPaths?.length ?? 0) > 0)

    function indexOfKey(rows, key: string): int {
        rows = Fmt.asList(rows);
        if (!key)
            return -1;
        for (let i = 0; i < rows.length; i++) {
            if (String(rows[i]?.key ?? "") === key)
                return i;
        }
        return -1;
    }

    function hitTestDrop(winX: real, winY: real): var {
        if (!root.dragSurface) {
            root.dragOverKey = "";
            root.dragPinGroupId = "";
            return null;
        }
        if (trashGroup && trashGroup.visible) {
            const trashHit = trashGroup.hitTestRow(root.dragSurface, winX, winY);
            if (trashHit && trashHit.row && String(trashHit.row.loc ?? "") === "trash") {
                root.dragOverKey = String(trashHit.row.key ?? "trash");
                root.dragPinGroupId = "";
                return {
                    kind: "trash",
                    dest: "trash",
                    label: String(trashHit.row.label ?? "Trash")
                };
            }
        }
        // 2. Check scrollable groups ONLY when the pointer is inside railFlick's visible viewport
        const sp = root.dragSurface.mapToItem(railFlick, winX, winY);
        if (sp.x >= 0 && sp.y >= 0 && sp.x <= railFlick.width && sp.y <= railFlick.height) {
            for (let g = 0; g < sectionRepeater.count; g++) {
                const sec = sectionRepeater.itemAt(g);
                if (!sec || !sec.visible)
                    continue;
                const grp = sec.railGroupItem;
                if (grp && grp.visible) {
                    const hit = grp.hitTestRow(root.dragSurface, winX, winY);
                    if (hit && hit.row && hit.row.loc) {
                        const loc = String(hit.row.loc);
                        if (!root.store.isVirtual(loc)) {
                            root.dragOverKey = String(hit.row.key ?? "");
                            root.dragPinGroupId = "";
                            return {
                                kind: "sidebar",
                                dest: loc,
                                label: String(hit.row.label ?? loc)
                            };
                        }
                    }
                }
                // 3. Check empty pin drop zone inside Places (or custom pinnable groups)
                if (sec.canPin && !root.collapsed && !root.editing && (!root.store?.dragActive || root.dragHasFolders)) {
                    const slot = sec.pinDropSlotItem;
                    if (slot && slot.visible) {
                        const spt = root.dragSurface.mapToItem(slot, winX, winY);
                        if (spt.x >= 0 && spt.y >= -6 && spt.x <= slot.width && spt.y <= slot.height + 6) {
                            root.dragOverKey = "";
                            root.dragPinGroupId = sec.groupId;
                            return {
                                kind: "pin",
                                dest: sec.groupId,
                                label: String(sec.groupObj?.title ?? "Places")
                            };
                        }
                    }
                    const secPt = root.dragSurface.mapToItem(sec, winX, winY);
                    if (secPt.x >= 0 && secPt.y >= 0 && secPt.x <= sec.width && secPt.y <= sec.height) {
                        root.dragOverKey = "";
                        root.dragPinGroupId = sec.groupId;
                        return {
                            kind: "pin",
                            dest: sec.groupId,
                            label: String(sec.groupObj?.title ?? "Places")
                        };
                    }
                }
            }
        }
        root.dragOverKey = "";
        root.dragPinGroupId = "";
        return null;
    }

    function clearDropHover(): void {
        root.dragOverKey = "";
        root.dragPinGroupId = "";
    }

    readonly property bool collapsed: root.forceCollapsed || (root.store?.railCollapsed ?? false)
    readonly property string currentLoc: root.store?.currentLocation ?? "home"
    readonly property string userName: String(Quickshell.env("USER") ?? "user")
    property string hostName: "linux"

    signal pasteRequested()
    property real rowHeight: ({ compact: 38, dense: 32 })[root.store?.sidebarDensity] ?? 46
    Behavior on rowHeight {
        enabled: !FileManagerStyle.reducedMotion && !!root.store?.prefsLoaded
        animation: FileManagerStyle.motionDefault.numberAnimation.createObject(this)
    }
    readonly property real _scaledRailWidth: Math.round(
        (root.collapsed ? FileManagerStyle.railWidthCollapsed : root.store?.sidebarWidth ?? FileManagerStyle.railWidthExpanded)
        * Math.max(0.5, root.sidebarScale))

    implicitWidth: root._scaledRailWidth

    Behavior on implicitWidth {
        enabled: !FileManagerStyle.reducedMotion && !resizer.pressed
        animation: FileManagerStyle.motionDefault.numberAnimation.createObject(this)
    }
    // Same contract as M3ESideSheetSlot, so the panes can lay out for the rail's final width.
    readonly property real pushOccupied: root.implicitWidth
    readonly property real pushTarget: root._scaledRailWidth

    FileView {
        path: "/etc/hostname"
        blockLoading: true
        printErrors: false
        onLoaded: {
            const h = text().trim();
            if (h.length > 0)
                root.hostName = h;
        }
    }

    function refreshTrashCount(): void {
        FileManagerService.loadTrash(res => {
            if (res && res.ok && Array.isArray(res.items))
                root.trashCount = res.items.length;
        });
    }

    Component.onCompleted: root.refreshTrashCount()

    function handleRowClick(row): void {
        if (!row)
            return;
        if (row.isRepoOverview) {
            root.store.repoSel = "";
            root.store.navigate("repos");
            return;
        }
        if (row.isConnectServer) {
            root.store.settingsOpen = false;
            root.store.connectServerOpen = true;
            return;
        }
        if (row.isSettings) {
            root.store.connectServerOpen = false;
            root.store.navigate("settings");
            return;
        }
        if (row.savedServer) {
            const srv = row.savedServer;
            const lbl = String(row.label ?? srv.uri ?? "");
            const proto = String(srv.protocol || "smb");
            const icon = proto === "sftp" ? "terminal" : (proto === "ftps" ? "lock" : (proto === "ftp" ? "dns" : "lan"));
            root.store.showToast(Translation.tr("Connecting to %1…").arg(lbl), icon, "", null);
            FileManagerService.mountNetwork(
                String(srv.uri || ""),
                String(srv.username || ""),
                String(srv.domain || ""),
                "",
                Boolean(srv.anonymous),
                res => {
                    if (res && res.ok && res.mount) {
                        root.store.navigate(String(res.mount));
                        root.store.showToast(Translation.tr("Connected to %1").arg(lbl), icon, "", null);
                    } else {
                        root.store.showToast(String(res?.error ?? Translation.tr("Connection failed")), "error", "", null);
                        // Ready for the password, or to correct what is wrong with the address.
                        root.store.serverRetry = { uri: String(srv.uri || ""), username: String(srv.username || ""), domain: String(srv.domain || ""), error: res?.error ?? "" };
                        root.store.connectServerOpen = true;
                    }
                }
            );
            return;
        }
        if (row.rcloneRemote) {
            const rem = String(row.rcloneRemote);
            const lbl = String(row.label ?? rem);
            if (row.loc && String(row.loc).length > 0) {
                root.store.navigate(String(row.loc));
                return;
            }
            root.store.showToast(Translation.tr("Mounting %1…").arg(lbl), "cloud", "", null);
            FileManagerService.mountRcloneRemote(rem, res => {
                if (res && res.ok && res.mount) {
                    root.store.navigate(String(res.mount));
                    root.store.showToast(Translation.tr("Connected to %1").arg(lbl), "cloud_done", "", null);
                } else {
                    root.store.showToast(String(res?.error ?? Translation.tr("Failed to mount %1").arg(lbl)), "error", "", null);
                }
            });
            return;
        }
        if (row.iiLinkDev) {
            const dev = String(row.iiLinkDev);
            const lbl = String(row.label ?? dev);
            root.store.showToast(Translation.tr("Connecting to %1…").arg(lbl), "smartphone", "", null);
            FileManagerService.mountIiLinkPhone(dev, res => {
                if (res && res.ok && res.mount) {
                    root.store.navigate(String(res.mount));
                    root.store.showToast(Translation.tr("Connected to %1").arg(lbl), "smartphone", "", null);
                } else {
                    root.store.showToast(String(res?.error ?? Translation.tr("Could not connect to %1").arg(lbl)), "error", "", null);
                }
            });
            return;
        }
        if (row.unmountedDevice) {
            const dev = String(row.unmountedDevice);
            const lbl = String(row.label ?? dev);
            const toastIcon = String(row.icon || "hard_drive");
            root.store.showToast(Translation.tr("Mounting %1…").arg(lbl), toastIcon, "", null);
            FileManagerService.mountDevice(dev, res => {
                if (res && res.ok && res.mount) {
                    root.store.navigate(String(res.mount));
                    root.store.showToast(Translation.tr("Mounted %1").arg(lbl), "check_circle", "", null);
                } else {
                    root.store.showToast(String(res?.error ?? Translation.tr("Failed to mount %1").arg(lbl)), "error", "", null);
                }
            });
            return;
        }
        if (row.wsId !== undefined) {
            root.store.openWs(String(row.wsId));
            return;
        }
        if (row.key === "ws-all") {
            root.store.openWs("");
            return;
        }
        if (row.repoPath) {
            root.store.repoSel = String(row.repoPath);
            root.store.navigate("repos");
            return;
        }
        if (!row.loc && row.expandKey) {
            if (root.collapsed) {
                if (row.fallbackLoc)
                    root.store.navigate(String(row.fallbackLoc));
                return;
            }
            root.store.toggleSideRowExpanded(String(row.expandKey));
            return;
        }
        if (row.loc)
            root.store.navigate(String(row.loc));
    }

    function handleTrailingClick(row): void {
        if (!row)
            return;
        if (row.expandKey) {
            root.store.toggleSideRowExpanded(String(row.expandKey));
            return;
        }
        if (row.unpinPath) {
            root.store.unpinFolder(String(row.unpinPath));
            root.store.showToast(Translation.tr("Unpinned %1").arg(String(row.label ?? "")), "keep_off", "", null);
            return;
        }
        if (row.rcloneUnmount) {
            const mnt = String(row.rcloneUnmount);
            const lbl = String(row.label ?? mnt);
            FileManagerService.unmountRcloneRemote(mnt, res => {
                if (res && res.ok) {
                    root.store.showToast(Translation.tr("Disconnected %1").arg(lbl), "cloud_off", "", null);
                    if (root.currentLoc === mnt || root.currentLoc.startsWith(mnt + "/"))
                        root.store.navigate("home");
                } else {
                    root.store.showToast(String(res?.error ?? Translation.tr("Failed to disconnect %1").arg(lbl)), "error", "", null);
                }
            });
            return;
        }
        if (!row.ejectMount)
            return;
        const mnt = String(row.ejectMount);
        const lbl = String(row.label ?? mnt);
        FileManagerService.ejectMount(mnt, res => {
            if (res && res.ok) {
                root.store.showToast(Translation.tr("%1 can be safely removed").arg(lbl), "eject", "", null);
                if (root.currentLoc === mnt || root.currentLoc.startsWith(mnt + "/"))
                    root.store.navigate("home");
                FileManagerService.loadRoots(null);
            } else {
                root.store.showToast(String(res?.error ?? Translation.tr("Failed to eject %1").arg(lbl)), "error", "", null);
            }
        });
    }

    // ── Real Places model (XDG user dirs) ───────────────────────────────
    readonly property var placesRows: {
        const home = FileUtils.trimFileProtocol(Directories.home);
        const desktop = FileUtils.trimFileProtocol(Directories.desktop);
        const docs = FileUtils.trimFileProtocol(Directories.documents);
        const dl = FileUtils.trimFileProtocol(Directories.downloads);
        const pics = FileUtils.trimFileProtocol(Directories.pictures);
        const music = FileUtils.trimFileProtocol(Directories.music);
        const videos = FileUtils.trimFileProtocol(Directories.videos);
        const rows = [
            { key: "home-dir", label: Translation.tr("Home folder"), icon: "home", loc: home },
            { key: "desktop", label: Translation.tr("Desktop"), icon: "desktop_windows", loc: desktop },
            { key: "documents", label: Translation.tr("Documents"), icon: "description", loc: docs },
            { key: "downloads", label: Translation.tr("Downloads"), icon: "download", loc: dl },
            { key: "pictures", label: Translation.tr("Pictures"), icon: "image", loc: pics },
            { key: "music", label: Translation.tr("Music"), icon: "music_note", loc: music },
            { key: "videos", label: Translation.tr("Videos"), icon: "movie", loc: videos },
            { key: "projects", label: Translation.tr("Projects"), icon: "code_blocks", loc: home + "/Projects" }
        ];
        const pinned = root.store?.pinnedFolders ?? [];
        const iconsMap = root.store?.folderIcons ?? {};
        for (let i = 0; i < pinned.length; i++) {
            const p = String(pinned[i] ?? "");
            if (!p)
                continue;
            const parts = p.split("/").filter(Boolean);
            const name = parts.length > 0 ? parts[parts.length - 1] : "/";
            const customIcon = String(iconsMap[p]?.icon ?? "");
            rows.push({
                key: "pin:" + p,
                label: name,
                icon: customIcon.length > 0 ? customIcon : "push_pin",
                loc: p,
                pin: p,
                trailingIcon: "close",
                trailingClickable: true,
                trailingTooltip: Translation.tr("Unpin"),
                trailingOnHover: true,
                unpinPath: p
            });
        }
        return rows;
    }

    // ── Real GitHub / Tracked repos rows ────────────────────────────────
    readonly property var githubRows: {
        const tracked = root.store?.trackedRepos ?? [];
        const rows = [
            {
                key: "repos",
                label: Translation.tr("Repositories"),
                icon: "commit",
                active: root.currentLoc === "repos" && String(root.store?.repoSel ?? "").length === 0,
                badge: String(tracked.length),
                badgeTone: "plain",
                isRepoOverview: true
            }
        ];
        for (let i = 0; i < tracked.length; i++) {
            const p = String(tracked[i] ?? "");
            if (!p)
                continue;
            const trimmed = p.replace(/\/+$/, "");
            const slash = trimmed.lastIndexOf("/");
            const name = slash >= 0 ? trimmed.slice(slash + 1) : trimmed;
            rows.push({
                key: "repo-" + p,
                label: name,
                icon: "book_2",
                active: root.currentLoc === "repos" && root.store?.repoSel === p,
                repoPath: p
            });
        }
        return rows;
    }

    // ── Real Drives, Devices, and Network/Cloud from FileManagerService ─
    // Physical drive → partition → Btrfs subvolume tree. Rows carry `parentKey`, so
    // rowsForGroup() orders and hides each level among its own siblings, and a
    // drive's partitions always stay under it. A drive with a single partition is
    // shown as that partition alone, like before (also covers an older fs_helper
    // without `diskDevice`).
    readonly property var driveRows: {
        const list = FileManagerService.roots ?? [];
        const groups = [];
        const byDisk = {};
        for (let i = 0; i < list.length; i++) {
            const r = list[i];
            if (!r || r.type !== "disk")
                continue;
            const dKey = String(r.diskDevice || r.device || r.id || "");
            if (!byDisk[dKey]) {
                byDisk[dKey] = {
                    diskKey: dKey,
                    model: String(r.diskModel || r.model || dKey),
                    size: Number(r.diskSize ?? 0),
                    partitions: []
                };
                groups.push(byDisk[dKey]);
            }
            byDisk[dKey].partitions.push(r);
        }

        const collapsedKeys = root.store?.sideCollapsedRows ?? [];
        const isOpen = key => collapsedKeys.indexOf(key) < 0;
        const out = [];

        const pushPartition = (r, level, parentKey) => {
            const isMounted = r.mounted !== false && String(r.mount ?? "").length > 0;
            const ratio = isMounted && r.total > 0 ? (r.used / r.total) : -1;
            const key = isMounted ? String(r.mount) : String(r.id ?? r.device ?? "");
            const subs = Fmt.asList(r.subvolumes).filter(sv => String(sv?.mount ?? "").length > 0);
            const hasSubs = subs.length > 1;
            const open = hasSubs && isOpen(key);
            out.push({
                key: key,
                parentKey: parentKey,
                indentLevel: level,
                label: String(r.label ?? r.mount ?? r.device),
                icon: level > 0 ? "hard_drive" : String(r.icon ?? "hard_drive_2"),
                loc: isMounted ? String(r.mount) : "",
                unmountedDevice: isMounted ? "" : String(r.device ?? ""),
                usageRatio: ratio,
                usageColor: ratio > 0.8 ? FileManagerStyle.colAmber : FileManagerStyle.colPrimary,
                trailingText: isMounted ? `${Math.round(ratio * 100)}%` : Translation.tr("Mount"),
                trailingIcon: hasSubs ? (open ? "expand_more" : "chevron_right") : "",
                trailingClickable: hasSubs,
                trailingTooltip: hasSubs
                    ? (open ? Translation.tr("Hide subvolumes") : Translation.tr("Show %1 subvolumes").arg(subs.length))
                    : "",
                expandKey: hasSubs ? key : "",
                expanded: open
            });
            if (!hasSubs)
                return;
            for (let j = 0; j < subs.length; j++) {
                const sv = subs[j];
                const svMount = String(sv.mount);
                out.push({
                    key: `subvol:${key}:${String(sv.subvol || svMount)}`,
                    parentKey: key,
                    indentLevel: level + 1,
                    label: String(sv.label || sv.subvol || svMount),
                    icon: "subdirectory_arrow_right",
                    loc: svMount,
                    usageRatio: -1,
                    trailingText: svMount,
                    trailingSubtle: true
                });
            }
        };

        for (let gi = 0; gi < groups.length; gi++) {
            const grp = groups[gi];
            if (grp.partitions.length === 1) {
                pushPartition(grp.partitions[0], 0, "");
                continue;
            }
            const drvKey = "drive:" + grp.diskKey;
            const open = isOpen(drvKey);
            let firstMount = "";
            let size = grp.size;
            for (let pi = 0; pi < grp.partitions.length; pi++) {
                const pr = grp.partitions[pi];
                if (!firstMount && pr.mounted !== false && String(pr.mount ?? "").length > 0)
                    firstMount = String(pr.mount);
                if (grp.size <= 0)
                    size += Number(pr.total ?? 0);
            }
            out.push({
                key: drvKey,
                parentKey: "",
                indentLevel: 0,
                label: grp.model,
                icon: "hard_drive_2",
                fallbackLoc: firstMount,
                usageRatio: -1,
                trailingText: size > 0 ? Fmt.fmtSize(size, 0) : "",
                trailingSubtle: true,
                trailingIcon: open ? "expand_more" : "chevron_right",
                trailingClickable: true,
                trailingTooltip: open
                    ? Translation.tr("Hide partitions")
                    : Translation.tr("Show %1 partitions").arg(grp.partitions.length),
                expandKey: drvKey,
                expanded: open
            });
            for (let pi = 0; pi < grp.partitions.length; pi++)
                pushPartition(grp.partitions[pi], 1, drvKey);
        }
        return out;
    }

    readonly property var deviceRows: {
        const list = FileManagerService.roots ?? [];
        const out = [];
        for (let i = 0; i < list.length; i++) {
            const r = list[i];
            if (r.type !== "external" && r.type !== "phone")
                continue;
            const isMounted = r.mounted !== false && String(r.mount ?? "").length > 0;
            const ratio = r.total > 0 ? (r.used / r.total) : -1;
            if (r.type === "phone") {
                const bat = (r.battery !== undefined && r.battery !== null) ? Number(r.battery) : -1;
                let batIcon = "";
                if (bat >= 0) {
                    if (r.charging) batIcon = "battery_charging_full";
                    else if (bat >= 90) batIcon = "battery_full";
                    else if (bat >= 65) batIcon = "battery_5_bar";
                    else if (bat >= 40) batIcon = "battery_3_bar";
                    else if (bat >= 20) batIcon = "battery_2_bar";
                    else batIcon = "battery_1_bar";
                }
                const isIiLink = String(r.iiLinkDev ?? "").length > 0;
                out.push({
                    key: isIiLink ? ("phone:" + r.iiLinkDev) : (isMounted ? r.mount : String(r.id ?? r.device ?? "")),
                    label: String(r.label ?? r.mount ?? "Phone"),
                    icon: String(r.icon ?? "smartphone"),
                    loc: isMounted ? String(r.mount) : "",
                    iiLinkDev: (!isMounted && isIiLink) ? String(r.iiLinkDev) : "",
                    unmountedDevice: (!isMounted && !isIiLink) ? String(r.device ?? r.uri ?? "") : "",
                    usageRatio: ratio,
                    usageColor: FileManagerStyle.colTertiary,
                    trailingIcon: isMounted ? (isIiLink ? batIcon : "eject") : "",
                    trailingText: isMounted
                        ? (isIiLink ? (bat >= 0 ? `${Math.round(bat)}%` : (ratio >= 0 ? `${Math.round(ratio * 100)}%` : "")) : "")
                        : (r.mounting ? Translation.tr("Connecting…") : Translation.tr("Mount")),
                    trailingClickable: isMounted && !isIiLink,
                    trailingTooltip: (isMounted && !isIiLink) ? Translation.tr("Eject") : "",
                    ejectMount: (isMounted && !isIiLink) ? String(r.mount) : ""
                });
            } else {
                out.push({
                    key: isMounted ? r.mount : String(r.id ?? r.device ?? ""),
                    label: String(r.label ?? r.mount ?? r.device),
                    icon: String(r.icon ?? "usb"),
                    loc: isMounted ? String(r.mount) : "",
                    unmountedDevice: isMounted ? "" : String(r.device ?? ""),
                    usageRatio: ratio,
                    usageColor: FileManagerStyle.colBlue,
                    trailingIcon: isMounted ? "eject" : "",
                    trailingText: isMounted ? "" : Translation.tr("Mount"),
                    trailingClickable: isMounted,
                    trailingTooltip: Translation.tr("Eject"),
                    ejectMount: isMounted ? String(r.mount) : ""
                });
            }
        }
        return out;
    }

    readonly property var networkRows: {
        const list = FileManagerService.roots ?? [];
        const out = [];
        const seenMounts = {};
        const seenUris = {};
        const serverKey = Fmt.serverKey;
        // A saved server the user named keeps that name once it is mounted too.
        const savedByKey = {};
        const savedList = root.store?.savedServers ?? [];
        for (let k = 0; k < savedList.length; k++) {
            const srv = savedList[k];
            if (srv && srv.uri)
                savedByKey[serverKey(srv.uri)] = srv;
        }
        for (let i = 0; i < list.length; i++) {
            const r = list[i];
            if (r.type !== "network" && r.type !== "cloud")
                continue;
            const savedMatch = r.uri ? savedByKey[serverKey(r.uri)] : null;
            const lbl = root.store?.rootNames?.[String(r.mount)] ?? String(r.label ?? r.mount);
            seenMounts[String(r.mount)] = true;
            if (r.uri)
                seenUris[serverKey(r.uri)] = true;
            out.push({
                key: r.mount,
                label: lbl,
                icon: String(r.icon ?? (r.type === "cloud" ? "cloud" : "lan")),
                loc: String(r.mount),
                trailingIcon: "eject",
                trailingClickable: true,
                trailingTooltip: Translation.tr("Unmount"),
                ejectMount: String(r.mount),
                // Only network servers are named here; rclone remotes keep their own name.
                serverUri: (r.type === "network" && r.uri) ? String(savedMatch ? savedMatch.uri : r.uri) : ""
            });
        }
        // Pinned saved network servers (SMB / SFTP / FTP / FTPS)
        const saved = root.store?.savedServers ?? [];
        for (let s = 0; s < saved.length; s++) {
            const srv = saved[s];
            if (!srv || !srv.uri || !srv.pinnedToSidebar)
                continue;
            if (seenUris[serverKey(srv.uri)])
                continue;
            const proto = String(srv.protocol || "smb");
            out.push({
                key: "saved-srv:" + srv.uri,
                label: String(srv.label || srv.uri),
                icon: proto === "sftp" ? "terminal" : (proto === "ftps" ? "lock" : (proto === "ftp" ? "dns" : "lan")),
                loc: "",
                savedServer: srv,
                trailingIcon: "",
                trailingText: Translation.tr("Connect"),
                trailingClickable: false,
                trailingTooltip: ""
            });
        }
        // Auto-discovered rclone cloud accounts (including shell's ii-gdrive)
        const rremotes = FileManagerService.rcloneRemotes ?? [];
        for (let j = 0; j < rremotes.length; j++) {
            const rem = rremotes[j];
            if (!rem || !rem.name)
                continue;
            const mnt = String(rem.mount ?? "");
            if (mnt.length > 0 && seenMounts[mnt])
                continue;
            const isMounted = !!rem.mounted && mnt.length > 0;
            out.push({
                key: "rclone:" + rem.name,
                label: String(rem.label || rem.name),
                icon: isMounted ? "cloud_done" : "cloud",
                loc: isMounted ? mnt : "",
                rcloneRemote: String(rem.name),
                trailingIcon: isMounted ? "eject" : "",
                trailingText: isMounted ? "" : Translation.tr("Mount"),
                trailingClickable: isMounted,
                trailingTooltip: Translation.tr("Disconnect"),
                rcloneUnmount: isMounted ? mnt : ""
            });
        }
        out.push({
            key: "__connect_server",
            label: Translation.tr("Connect to server"),
            icon: "add_link",
            loc: "",
            isConnectServer: true
        });
        return out;
    }

    readonly property var quickRows: [
        { key: "home", label: Translation.tr("Home"), icon: "space_dashboard", loc: "home" },
        { key: "recent", label: Translation.tr("Recent"), icon: "schedule", loc: "recent" },
        { key: "starred", label: Translation.tr("Starred"), icon: "star", loc: "starred" }
    ]

    readonly property var hubsRows: {
        let runsToday = 0;
        const rlist = root.store?.rules ?? [];
        for (let i = 0; i < rlist.length; i++)
            runsToday += Number(rlist[i]?.runsToday || 0);
        return [
            { key: "games", label: Translation.tr("Games"), icon: "sports_esports", loc: "games" },
            { key: "rules", label: Translation.tr("Rules"), icon: "automation", loc: "rules", badge: runsToday > 0 ? String(runsToday) : "", badgeTone: "tertiary" },
            { key: "spacelens", label: Translation.tr("Space Lens"), icon: "donut_large", loc: "spacelens" }
        ];
    }

    readonly property var workspacesRows: {
        const list = root.store?.workspaces ?? [];
        const rows = [
            {
                key: "ws-all",
                label: Translation.tr("All workspaces"),
                icon: "workspaces",
                loc: "workspaces",
                active: root.currentLoc === "workspaces" && String(root.store?.wsSel ?? "").length === 0
            }
        ];
        for (let i = 0; i < list.length; i++) {
            const w = list[i];
            if (!w || !w.id)
                continue;
            rows.push({
                key: String(w.id),
                label: String(w.name || Translation.tr("Workspace")),
                icon: String(w.icon || "workspaces"),
                loc: "workspaces",
                wsId: String(w.id),
                active: root.currentLoc === "workspaces" && String(root.store?.wsSel ?? "") === String(w.id)
            });
        }
        return rows;
    }

    readonly property var smartRows: {
        const list = root.store?.smartFolders ?? [];
        const out = [];
        for (let i = 0; i < list.length; i++) {
            const sf = list[i];
            if (!sf || !sf.id)
                continue;
            out.push({
                key: String(sf.id),
                label: String(sf.name || Translation.tr("Smart folder")),
                icon: String(sf.icon || "folder_special"),
                loc: String(sf.id)
            });
        }
        return out;
    }

    function baseRowsForGroup(groupId: string): var {
        if (groupId === "quick") return root.quickRows;
        if (groupId === "hubs") return root.hubsRows;
        if (groupId === "workspaces") return root.workspacesRows;
        if (groupId === "smart") return root.smartRows;
        if (groupId === "github") return root.githubRows;
        if (groupId === "places") return root.placesRows;
        if (groupId === "drives") return root.driveRows;
        if (groupId === "devices") return root.deviceRows;
        if (groupId === "network") return root.networkRows;
        return [];
    }

    function rowsForGroup(group): var {
        if (!group || !group.id)
            return [];
        const base = root.baseRowsForGroup(String(group.id)).slice();
        const existingKeys = {};
        for (let i = 0; i < base.length; i++)
            existingKeys[String(base[i].key ?? "")] = true;

        const pins = Fmt.asList(group.pins);
        const iconsMap = root.store?.folderIcons ?? {};
        for (let i = 0; i < pins.length; i++) {
            const p = String(pins[i] ?? "");
            if (!p)
                continue;
            const key = "pin:" + p;
            if (existingKeys[key])
                continue;
            existingKeys[key] = true;
            const parts = p.split("/").filter(Boolean);
            const name = parts.length > 0 ? parts[parts.length - 1] : "/";
            const customIcon = String(iconsMap[p]?.icon ?? "");
            base.push({
                key: key,
                label: name,
                icon: customIcon.length > 0 ? customIcon : "push_pin",
                loc: p,
                pin: p,
                trailingIcon: "push_pin",
                trailingClickable: false
            });
        }

        // Order and hide among siblings: a row with `parentKey` stays under its parent,
        // follows the saved order relative to its siblings only, and disappears with a
        // hidden or folded parent. Flat groups are the single-level case of this.
        // Fmt.asList, not Array.isArray: these can be QML sequence wrappers (see asList).
        const order = Fmt.asList(group.order).map(k => String(k));
        const hiddenRows = Fmt.asList(group.hiddenRows).map(k => String(k));
        const present = {};
        for (let i = 0; i < base.length; i++)
            present[String(base[i].key ?? "")] = true;
        const children = {};
        for (let i = 0; i < base.length; i++) {
            const r = base[i];
            const k = String(r.key ?? "");
            const pk = String(r.parentKey ?? "");
            const parent = present[pk] ? pk : "";
            const pos = order.indexOf(k);
            (children[parent] = children[parent] ?? []).push({ r: r, w: pos >= 0 ? pos : (1000 + i) });
        }
        for (const pk in children)
            children[pk].sort((a, b) => a.w - b.w);

        const out = [];
        const emit = parentKey => {
            const sibs = children[parentKey] ?? [];
            for (let i = 0; i < sibs.length; i++) {
                const r = sibs[i].r;
                const k = String(r.key ?? "");
                const isHidden = hiddenRows.indexOf(k) >= 0;
                if (root.editing) {
                    out.push(Object.assign({}, r, {
                        hiddenRow: isHidden,
                        canMoveUp: i > 0,
                        canMoveDown: i < sibs.length - 1
                    }));
                    if (!isHidden)
                        emit(k);
                } else if (!isHidden) {
                    out.push(r);
                    if (!r.expandKey || r.expanded)
                        emit(k);
                }
            }
        };
        emit("");
        return out;
    }

    function openPinIconPicker(row, anchorItem: Item): void {
        if (!row)
            return;
        const p = String(row.pin || row.unpinPath || row.loc || "");
        if (!p)
            return;
        pinIconPopup.targetPath = p;
        pinIconPopup.targetLabel = String(row.label ?? "");
        const app = root.store?.folderIcons?.[p] ?? null;
        pinIconPopup.currentIcon = String(app?.icon || row.icon || "push_pin");
        pinIconPopup.currentHue = String(app?.hue || "primary");
        if (anchorItem) {
            const pt = anchorItem.mapToItem(root, 0, anchorItem.height + 6);
            pinIconPopup.x = Math.max(4, Math.min(root.width - pinIconPopup.width - 4, pt.x));
            pinIconPopup.y = Math.max(4, Math.min(root.height - pinIconPopup.height - 4, pt.y));
        } else {
            pinIconPopup.x = 8;
            pinIconPopup.y = 80;
        }
        pinIconPopup.open();
    }

    // The same presets as the Details folder picker, so both offer every icon.
    readonly property var pinIconChoices: Fmt.FOLDER_ICON_PRESETS

    Popup {
        id: pinIconPopup
        property string targetPath: ""
        property string targetLabel: ""
        property string currentIcon: "push_pin"
        property string currentHue: "primary"

        parent: root
        width: 296
        padding: 12
        modal: false
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        background: Rectangle {
            id: pinPopupBg
            radius: 22
            color: FileManagerStyle.colSurfaceHighest

            StyledRectangularShadow {
                target: pinPopupBg
            }
        }

        contentItem: ColumnLayout {
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                StyledText {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: pinIconPopup.targetLabel.length > 0
                        ? Translation.tr("Icon · %1").arg(pinIconPopup.targetLabel)
                        : Translation.tr("Folder icon")
                    font.pixelSize: 13
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesRound
                    color: FileManagerStyle.colOnSurface
                }

                RippleButton {
                    visible: !!(root.store?.folderIcons?.[pinIconPopup.targetPath])
                    implicitHeight: 24
                    implicitWidth: pinResetLbl.implicitWidth + 14
                    buttonRadius: 12
                    padding: 0
                    colBackground: "transparent"
                    colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.08)
                    onClicked: {
                        root.store.resetFolderAppearance(pinIconPopup.targetPath);
                        pinIconPopup.close();
                    }

                    contentItem: Item {
                        anchors.fill: parent
                        StyledText {
                            id: pinResetLbl
                            anchors.centerIn: parent
                            text: Translation.tr("Reset")
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            color: FileManagerStyle.colPrimary
                        }
                    }
                }
            }

            StyledFlickable {
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(pinIconGrid.implicitHeight, 304)
                contentHeight: pinIconGrid.implicitHeight
                clip: true

            GridLayout {
                id: pinIconGrid
                width: parent.width
                columns: 7
                columnSpacing: 4
                rowSpacing: 4

                Repeater {
                    model: root.pinIconChoices

                    delegate: RippleButton {
                        id: icoBtn
                        required property var modelData
                        readonly property bool selected: pinIconPopup.currentIcon === modelData.icon

                        Layout.fillWidth: true
                        implicitWidth: 34
                        implicitHeight: 34
                        buttonRadius: selected ? 11 : 17
                        padding: 0
                        colBackground: selected ? FileManagerStyle.colPrimary : "transparent"
                        colBackgroundHover: selected ? FileManagerStyle.colPrimaryHover : Qt.alpha(FileManagerStyle.colOnSurface, 0.10)
                        onClicked: {
                            root.store.setFolderAppearance(pinIconPopup.targetPath, icoBtn.modelData.icon, pinIconPopup.currentHue);
                            pinIconPopup.close();
                        }

                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: icoBtn.modelData.icon
                            iconSize: 18
                            fill: 1
                            color: icoBtn.selected ? FileManagerStyle.colOnPrimary : FileManagerStyle.colOnSurfaceVariant
                        }

                        StyledToolTip { text: Translation.tr(icoBtn.modelData.label) }
                    }
                }
            }
            }
        }
    }

    function openPinFolderMenu(anchorItem: Item, groupId: string): void {
        if (!root.menuHost || !anchorItem)
            return;
        const groups = [];
        const curLoc = String(root.currentLoc ?? "");
        const home = FileUtils.trimFileProtocol(Directories.home);
        const alreadyPinned = {};
        const sGroups = root.store?.sidebarGroups ?? [];
        for (let i = 0; i < sGroups.length; i++) {
            const ps = sGroups[i]?.pins ?? [];
            for (let j = 0; j < ps.length; j++)
                alreadyPinned[String(ps[j])] = true;
        }
        if (curLoc.length > 0 && !root.store.isVirtual(curLoc) && !alreadyPinned[curLoc]) {
            groups.push([
                {
                    icon: "my_location",
                    label: `${Translation.tr("Current folder")} · ${root.store.locationLabel(curLoc)}`,
                    onClick: () => root.store.pinFolderToGroup(curLoc, groupId)
                }
            ]);
        }
        const candidates = [
            { path: home + "/Downloads", label: "Downloads", icon: "download" },
            { path: home + "/Documents", label: "Documents", icon: "description" },
            { path: home + "/Pictures", label: "Pictures", icon: "image" },
            { path: home + "/Projects", label: "Projects", icon: "code_blocks" },
            { path: home + "/Videos", label: "Videos", icon: "movie" },
            { path: home + "/Music", label: "Music", icon: "music_note" },
            { path: home + "/Desktop", label: "Desktop", icon: "desktop_windows" },
            { path: home + "/.config", label: ".config", icon: "settings_suggest" }
        ];
        const pool = [];
        for (let i = 0; i < candidates.length; i++) {
            const c = candidates[i];
            if (!alreadyPinned[c.path]) {
                pool.push({
                    icon: c.icon,
                    label: c.label,
                    onClick: () => root.store.pinFolderToGroup(c.path, groupId)
                });
            }
        }
        if (pool.length > 0)
            groups.push(pool);
        if (groups.length === 0) {
            groups.push([{ icon: "info", label: Translation.tr("Navigate to any folder to pin it"), disabled: true }]);
        }
        root.menuHost.openAtItem(anchorItem, groups, 260, "left");
    }

    function openRowContextMenu(group, row, sourceItem: Item, localX: real, localY: real): void {
        if (!root.menuHost || !sourceItem || !row)
            return;
        const entries = [];
        const loc = String(row.loc ?? "");
        if (loc.length > 0 && loc !== "trash" && !row.isConnectServer && !row.isSettings) {
            entries.push({
                id: "newTab",
                icon: "tab",
                label: Translation.tr("Open in new tab"),
                onClick: () => root.store.newTab(loc)
            });
        }
        if (row.pin || row.unpinPath) {
            const pinPath = String(row.pin || row.unpinPath);
            entries.push({
                id: "unpin",
                icon: "keep_off",
                label: Translation.tr("Unpin from sidebar"),
                onClick: () => root.store.unpinFolderFromGroup(pinPath, String(group?.id ?? "places"))
            });
        } else if (group && group.id) {
            entries.push({
                id: "hide",
                icon: "visibility_off",
                label: Translation.tr("Hide from sidebar"),
                onClick: () => root.store.toggleSideRow(String(group.id), String(row.key ?? ""))
            });
        }
        const serverUri = String(row.savedServer?.uri ?? row.serverUri ?? "");
        if (serverUri.length > 0) {
            entries.push({
                id: "renameServer",
                icon: "edit",
                label: Translation.tr("Rename server…"),
                onClick: () => {
                    const known = (root.store.savedServers ?? []).some(srv => srv && srv.uri === serverUri);
                    if (!known)
                        root.store.renameSavedServer(serverUri, "");
                    root.store.renamingServerUri = serverUri;
                    root.store.connectServerOpen = true;
                }
            });
        }
        entries.push({
            id: "customize",
            icon: "tune",
            label: Translation.tr("Customize sidebar…"),
            onClick: () => root.store.setSideEdit(true)
        });
        const pt = sourceItem.mapToItem(root.menuHost, localX, localY);
        root.menuHost.openContext("fileManagerSidebar", pt.x, pt.y, entries, { width: 240, target: loc });
    }

    readonly property int locationCount: (FileManagerService.roots?.length ?? 0) + root.placesRows.length

    Item {
        id: sidebarScaleHost
        readonly property real s: Math.max(0.5, root.sidebarScale)
        width: root.width / s
        height: root.height / s
        scale: s
        transformOrigin: Item.TopLeft

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

        // ── Brand Header (56px) ─────────────────────────────────────────
        Item {
            id: brandHeader
            Layout.fillWidth: true
            implicitHeight: 56

            HoverHandler {
                id: brandHover
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: root.collapsed ? 0 : 4
                anchors.rightMargin: root.collapsed ? 0 : 4
                spacing: 8

                MaterialShapeWrappedMaterialSymbol {
                    visible: !root.collapsed
                    shape: root.editing
                        ? MaterialShape.Shape.Flower
                        : (brandHover.hovered ? MaterialShape.Shape.Sunny : MaterialShape.Shape.Cookie9Sided)
                    text: root.editing ? "edit" : "folder_open"
                    iconSize: 22
                    padding: 11
                    color: FileManagerStyle.colPrimary
                    colSymbol: FileManagerStyle.colOnPrimary
                }

                ColumnLayout {
                    visible: !root.collapsed
                    Layout.fillWidth: true
                    spacing: 2

                    StyledText {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: root.editing ? Translation.tr("Edit sidebar") : Translation.tr("Files")
                        font.family: FileManagerStyle.fontTitle
                        font.pixelSize: 23
                        font.variableAxes: FileManagerStyle.axesDisplay
                        color: FileManagerStyle.colOnSurface
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: root.editing
                            ? Translation.tr("drag · hide · pin folders")
                            : `${root.userName}@${root.hostName} · ${root.locationCount} ${Translation.tr("locations")}`
                        elide: Text.ElideRight
                        font.pixelSize: 11
                        font.variableAxes: FileManagerStyle.axesCondensed
                        color: FileManagerStyle.colSubtext
                    }
                }

                // Customize / Done button (Sidebar.tsx:395-399)
                RippleButton {
                    visible: !root.collapsed
                    Layout.alignment: Qt.AlignVCenter
                    implicitWidth: 38
                    implicitHeight: 38
                    buttonRadius: 19
                    padding: 0
                    colBackground: root.editing ? FileManagerStyle.colPrimary : "transparent"
                    colBackgroundHover: root.editing ? FileManagerStyle.colPrimaryHover : Qt.alpha(FileManagerStyle.colOnSurface, 0.08)
                    onClicked: root.store.setSideEdit(!root.store.sideEdit)

                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: root.editing ? "check" : "tune"
                        iconSize: 20
                        color: root.editing ? FileManagerStyle.colOnPrimary : FileManagerStyle.colOnSurfaceVariant
                    }

                    StyledToolTip {
                        text: root.editing ? Translation.tr("Done") : Translation.tr("Customize sidebar")
                    }
                }

                // Collapse / Expand button (hidden while editing)
                RippleButton {
                    visible: !root.editing
                    Layout.alignment: root.collapsed ? Qt.AlignHCenter : Qt.AlignVCenter
                    Layout.fillWidth: root.collapsed
                    implicitWidth: 38
                    implicitHeight: 38
                    buttonRadius: 19
                    padding: 0
                    enabled: !root.forceCollapsed
                    opacity: enabled ? 1.0 : 0.4
                    colBackground: "transparent"
                    colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.08)
                    onClicked: root.store.setRail(!root.store.railCollapsed)

                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: root.collapsed ? "left_panel_open" : "left_panel_close"
                        iconSize: 20
                        color: FileManagerStyle.colOnSurfaceVariant
                    }

                    StyledToolTip {
                        text: root.collapsed ? Translation.tr("Expand sidebar") : Translation.tr("Collapse sidebar")
                    }
                }
            }
        }

        // ── Scrollable Rail Sections (dynamic sidebarGroups, Sidebar.tsx) ─
        ClippingRectangle {
            id: railClipHost
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: FileManagerStyle.radiusLarge
            color: "transparent"

            Flickable {
                id: railFlick
                anchors.fill: parent
                contentWidth: width
                contentHeight: railCol.implicitHeight + 16
                boundsBehavior: Flickable.StopAtBounds
                clip: true

                TouchpadScrollHandler {
                    flickable: railFlick
                }

                ColumnLayout {
                    id: railCol
                    width: railFlick.width
                    spacing: 0

                    // ── Normal Mode: lightweight collapsible sections + Places drag-to-pin drop zone ─
                    Repeater {
                        id: sectionRepeater
                        model: root.editing ? [] : (root.store?.sidebarGroups ?? [])

                        delegate: ColumnLayout {
                            id: secDelegate
                            required property var modelData
                            required property int index

                            readonly property var groupObj: modelData
                            readonly property string groupId: String(groupObj?.id ?? "")
                            readonly property bool groupHidden: !!groupObj?.hidden
                            readonly property bool groupCustom: !!groupObj?.custom
                            readonly property var computedRows: root.rowsForGroup(groupObj)
                            readonly property bool canPin: groupId === "places" || groupCustom
                            readonly property alias railGroupItem: secRailGroup
                            readonly property alias pinDropSlotItem: pinDropSlot

                            visible: !groupHidden && (computedRows.length > 0 || (canPin && root.dragHasFolders))
                            Layout.fillWidth: true
                            Layout.topMargin: groupId === "quick" ? 4 : 0
                            spacing: 0

                            M3ECollapsibleSection {
                                id: secWrapper
                                Layout.fillWidth: true
                                title: secDelegate.groupId === "quick"
                                    ? ""
                                    : Translation.tr(String(secDelegate.groupObj?.title ?? ""))
                                collapsed: root.collapsed
                                expanded: root.store?.sidebarSections?.[secDelegate.groupId] !== false
                                // Write back only a header click: a change that came from the store
                                // already matches it, and rewriting the store mid-binding is a loop.
                                onExpandedChanged: {
                                    const stored = root.store?.sidebarSections?.[secDelegate.groupId] !== false;
                                    if (!root.collapsed && secDelegate.groupId !== "quick" && stored !== expanded)
                                        root.store.setSidebarSectionOpen(secDelegate.groupId, expanded);
                                }

                                M3ERailGroup {
                                    id: secRailGroup
                                    rowHeight: root.rowHeight
                                    visible: secDelegate.computedRows.length > 0
                                    Layout.fillWidth: true
                                    collapsed: root.collapsed
                                    editing: false
                                    currentLoc: root.currentLoc
                                    rows: secDelegate.computedRows
                                    dragOverIdx: root.indexOfKey(secDelegate.computedRows, root.dragOverKey)
                                    onRowTriggered: row => root.handleRowClick(row)
                                    onTrailingTriggered: row => root.handleTrailingClick(row)
                                    onRowContextMenu: (row, src, lx, ly) => root.openRowContextMenu(secDelegate.groupObj, row, src, lx, ly)
                                }

                                // Drag-to-pin drop slot inside Places (and custom pinnable groups)
                                Item {
                                    id: pinDropSlot
                                    readonly property bool isHot: root.dragPinGroupId === secDelegate.groupId
                                    visible: !root.collapsed && secDelegate.canPin && (root.dragHasFolders || isHot)
                                    Layout.fillWidth: true
                                    Layout.topMargin: secDelegate.computedRows.length > 0 ? 3 : 0
                                    implicitHeight: 44

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: 22
                                        color: pinDropSlot.isHot
                                            ? FileManagerStyle.colTertiaryContainer
                                            : Qt.alpha(FileManagerStyle.colTertiaryContainer, 0.22)

                                        Behavior on color {
                                            enabled: !FileManagerStyle.reducedMotion
                                            animation: FileManagerStyle.motionFast.colorAnimation.createObject(this)
                                        }
                                    }

                                    DashedBorder {
                                        anchors.fill: parent
                                        radius: 22
                                        color: pinDropSlot.isHot
                                            ? FileManagerStyle.colTertiary
                                            : Qt.alpha(FileManagerStyle.colTertiary, 0.55)
                                        borderWidth: pinDropSlot.isHot ? 1.5 : 1
                                        dashLength: 5
                                        gapLength: 4
                                    }

                                    Row {
                                        anchors.centerIn: parent
                                        spacing: 8

                                        Rectangle {
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: 24
                                            height: 24
                                            radius: 12
                                            color: pinDropSlot.isHot
                                                ? FileManagerStyle.colTertiary
                                                : Qt.alpha(FileManagerStyle.colTertiary, 0.22)

                                            MaterialSymbol {
                                                anchors.centerIn: parent
                                                text: "push_pin"
                                                iconSize: 15
                                                fill: 1
                                                color: pinDropSlot.isHot
                                                    ? FileManagerStyle.colOnTertiary
                                                    : FileManagerStyle.colTertiary
                                            }
                                        }

                                        StyledText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: pinDropSlot.isHot
                                                ? Translation.tr("Release to pin to %1").arg(Translation.tr(String(secDelegate.groupObj?.title ?? "Places")))
                                                : Translation.tr("Drop folder here to pin")
                                            font.pixelSize: 13
                                            font.weight: pinDropSlot.isHot ? Font.Bold : Font.DemiBold
                                            color: pinDropSlot.isHot
                                                ? FileManagerStyle.colOnTertiaryContainer
                                                : FileManagerStyle.colOnSurfaceVariant
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ── Edit Mode: keyed ListModel + StyledListView animated group drag-to-reorder ─
                    // Groups are keyed by id and read from the store by id, so a store write
                    // (hide, rename, row order) updates delegates in place instead of
                    // resetting the whole list, and a dropped group stays where it landed.
                    Item {
                        id: editGroupsHost
                        visible: root.editing
                        Layout.fillWidth: true
                        implicitHeight: editGroupsListView.contentHeight

                        property bool groupDragging: false

                        readonly property var groupById: {
                            const map = {};
                            const list = root.store?.sidebarGroups ?? [];
                            for (let i = 0; i < list.length; i++)
                                map[String(list[i]?.id ?? "")] = list[i];
                            return map;
                        }

                        function syncGroups(): void {
                            if (editGroupsHost.groupDragging)
                                return; // resynced on release
                            if (!root.editing) {
                                if (editGroupsModel.count > 0)
                                    editGroupsModel.clear();
                                return;
                            }
                            const target = (root.store?.sidebarGroups ?? []).map(g => String(g?.id ?? ""));
                            const want = {};
                            for (let i = 0; i < target.length; i++)
                                want[target[i]] = true;
                            for (let i = editGroupsModel.count - 1; i >= 0; i--) {
                                if (!want[editGroupsModel.get(i).gid])
                                    editGroupsModel.remove(i, 1);
                            }
                            for (let i = 0; i < target.length; i++) {
                                let at = -1;
                                for (let j = i; j < editGroupsModel.count; j++) {
                                    if (editGroupsModel.get(j).gid === target[i]) {
                                        at = j;
                                        break;
                                    }
                                }
                                if (at < 0)
                                    editGroupsModel.insert(i, { gid: target[i] });
                                else if (at !== i)
                                    editGroupsModel.move(at, i, 1);
                            }
                        }

                        function orderedGroupIds(): var {
                            const ids = [];
                            for (let i = 0; i < editGroupsModel.count; i++)
                                ids.push(editGroupsModel.get(i).gid);
                            return ids;
                        }

                        Connections {
                            target: root
                            function onEditingChanged() { editGroupsHost.syncGroups(); }
                        }
                        Connections {
                            target: root.store
                            ignoreUnknownSignals: true
                            function onSidebarGroupsChanged() { editGroupsHost.syncGroups(); }
                        }
                        Component.onCompleted: editGroupsHost.syncGroups()

                        ListModel {
                            id: editGroupsModel
                        }

                        Component {
                            id: editGroupDelegate

                            Item {
                                id: groupWrapper
                                required property string gid
                                required property int index
                                readonly property int visualIndex: index
                                readonly property bool isGroupDragWrapper: true

                                readonly property var groupObj: editGroupsHost.groupById[gid] ?? null
                                readonly property string groupId: String(groupObj?.id ?? "")
                                readonly property bool groupHidden: !!groupObj?.hidden
                                readonly property bool groupCustom: !!groupObj?.custom
                                readonly property var computedRows: root.rowsForGroup(groupObj)
                                readonly property bool canPin: groupId === "places" || groupCustom
                                property bool groupHeld: groupDragArea.held

                                width: editGroupsListView.width
                                height: groupContent.implicitHeight
                                implicitHeight: groupContent.implicitHeight

                                function orderedGroupIds(): var {
                                    return editGroupsHost.orderedGroupIds();
                                }

                                ColumnLayout {
                                    id: groupContent
                                    width: groupWrapper.width
                                    spacing: 0
                                    z: groupWrapper.groupHeld ? 50 : 1
                                    scale: FileManagerStyle.reducedMotion ? 1.0 : (groupWrapper.groupHeld ? 1.015 : 1.0)
                                    opacity: groupWrapper.groupHeld ? 0.90 : (groupWrapper.groupHidden ? 0.5 : 1.0)

                                    Behavior on scale {
                                        enabled: !FileManagerStyle.reducedMotion
                                        animation: FileManagerStyle.motionFast.numberAnimation.createObject(this)
                                    }
                                    Behavior on opacity {
                                        enabled: !FileManagerStyle.reducedMotion
                                        NumberAnimation { duration: 160 }
                                    }

                                    Drag.active: groupWrapper.groupHeld
                                    Drag.keys: ["fm-sidebar-group"]
                                    Drag.source: groupWrapper
                                    Drag.hotSpot.x: width / 2
                                    Drag.hotSpot.y: 30

                                    states: State {
                                        when: groupWrapper.groupHeld
                                        ParentChange {
                                            target: groupContent
                                            parent: editGroupsHost
                                        }
                                    }

                                    // Edit-mode dashed group header (Sidebar.tsx:212-231)
                                    Item {
                                        Layout.fillWidth: true
                                        Layout.topMargin: 12
                                        Layout.bottomMargin: 4
                                        implicitHeight: 36

                                        Rectangle {
                                            anchors.fill: parent
                                            radius: 18
                                            color: groupWrapper.groupHeld
                                                ? FileManagerStyle.colTertiaryContainer
                                                : "transparent"

                                            Behavior on color {
                                                enabled: !FileManagerStyle.reducedMotion
                                                animation: FileManagerStyle.motionFast.colorAnimation.createObject(this)
                                            }
                                        }

                                        DashedBorder {
                                            anchors.fill: parent
                                            radius: 18
                                            color: groupWrapper.groupHeld
                                                ? FileManagerStyle.colTertiary
                                                : Qt.alpha(FileManagerStyle.colOutline, 0.55)
                                            borderWidth: 1
                                            dashLength: 5
                                            gapLength: 4
                                        }

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 8
                                            anchors.rightMargin: 4
                                            spacing: 2
                                            z: 2

                                            Item {
                                                implicitWidth: 24
                                                implicitHeight: 28

                                                MaterialSymbol {
                                                    anchors.centerIn: parent
                                                    text: "drag_indicator"
                                                    iconSize: 18
                                                    color: groupWrapper.groupHeld
                                                        ? FileManagerStyle.colOnTertiaryContainer
                                                        : FileManagerStyle.colSubtext
                                                }

                                                MouseArea {
                                                    id: groupDragArea
                                                    property bool held: false
                                                    anchors.fill: parent
                                                    preventStealing: true
                                                    cursorShape: held ? Qt.ClosedHandCursor : Qt.OpenHandCursor

                                                    drag.target: held ? groupContent : undefined
                                                    drag.axis: Drag.YAxis
                                                    drag.minimumY: 0
                                                    drag.maximumY: Math.max(0, editGroupsListView.contentHeight - 36)

                                                    onPressed: {
                                                        editGroupsHost.groupDragging = true;
                                                        held = true;
                                                    }
                                                    onReleased: {
                                                        if (held) {
                                                            const ids = groupWrapper.orderedGroupIds();
                                                            held = false;
                                                            editGroupsHost.groupDragging = false;
                                                            root.store.setSideGroupOrder(ids);
                                                            editGroupsHost.syncGroups();
                                                        }
                                                    }
                                                    onCanceled: {
                                                        held = false;
                                                        editGroupsHost.groupDragging = false;
                                                        editGroupsHost.syncGroups();
                                                    }
                                                }
                                            }

                                            TextInput {
                                                Layout.fillWidth: true
                                                Layout.alignment: Qt.AlignVCenter
                                                text: String(groupWrapper.groupObj?.title ?? "")
                                                font.family: FileManagerStyle.fontMain
                                                font.pixelSize: 13
                                                font.weight: Font.Bold
                                                color: groupWrapper.groupHeld
                                                    ? FileManagerStyle.colOnTertiaryContainer
                                                    : FileManagerStyle.colOnSurfaceVariant
                                                selectionColor: FileManagerStyle.colPrimaryContainer
                                                selectedTextColor: FileManagerStyle.colOnPrimaryContainer
                                                clip: true
                                                onEditingFinished: root.store.patchSideGroup(groupWrapper.groupId, { title: text.trim() || groupWrapper.groupObj.title })
                                            }

                                            RippleButton {
                                                visible: groupWrapper.visualIndex > 0
                                                implicitWidth: 26
                                                implicitHeight: 26
                                                buttonRadius: 13
                                                padding: 0
                                                colBackground: "transparent"
                                                colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.10)
                                                onClicked: {
                                                    const fi = groupWrapper.visualIndex;
                                                    if (fi > 0) {
                                                        editGroupsModel.move(fi, fi - 1, 1);
                                                        root.store.setSideGroupOrder(groupWrapper.orderedGroupIds());
                                                    }
                                                }
                                                contentItem: MaterialSymbol {
                                                    anchors.centerIn: parent
                                                    text: "keyboard_arrow_up"
                                                    iconSize: 16
                                                    color: FileManagerStyle.colOnSurfaceVariant
                                                }
                                                StyledToolTip { text: Translation.tr("Move group up") }
                                            }

                                            RippleButton {
                                                visible: groupWrapper.visualIndex < (editGroupsModel.count - 1)
                                                implicitWidth: 26
                                                implicitHeight: 26
                                                buttonRadius: 13
                                                padding: 0
                                                colBackground: "transparent"
                                                colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.10)
                                                onClicked: {
                                                    const fi = groupWrapper.visualIndex;
                                                    if (fi >= 0 && fi < editGroupsModel.count - 1) {
                                                        editGroupsModel.move(fi, fi + 1, 1);
                                                        root.store.setSideGroupOrder(groupWrapper.orderedGroupIds());
                                                    }
                                                }
                                                contentItem: MaterialSymbol {
                                                    anchors.centerIn: parent
                                                    text: "keyboard_arrow_down"
                                                    iconSize: 16
                                                    color: FileManagerStyle.colOnSurfaceVariant
                                                }
                                                StyledToolTip { text: Translation.tr("Move group down") }
                                            }

                                            RippleButton {
                                                implicitWidth: 28
                                                implicitHeight: 28
                                                buttonRadius: 14
                                                padding: 0
                                                colBackground: "transparent"
                                                colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.10)
                                                onClicked: root.store.patchSideGroup(groupWrapper.groupId, { hidden: !groupWrapper.groupHidden })
                                                contentItem: MaterialSymbol {
                                                    anchors.centerIn: parent
                                                    text: groupWrapper.groupHidden ? "visibility_off" : "visibility"
                                                    iconSize: 17
                                                    color: FileManagerStyle.colOnSurfaceVariant
                                                }
                                                StyledToolTip { text: groupWrapper.groupHidden ? Translation.tr("Show group") : Translation.tr("Hide group") }
                                            }

                                            RippleButton {
                                                visible: groupWrapper.groupCustom
                                                implicitWidth: 28
                                                implicitHeight: 28
                                                buttonRadius: 14
                                                padding: 0
                                                colBackground: "transparent"
                                                colBackgroundHover: FileManagerStyle.colErrorContainer
                                                onClicked: root.store.removeSideGroup(groupWrapper.groupId)
                                                contentItem: MaterialSymbol {
                                                    anchors.centerIn: parent
                                                    text: "delete"
                                                    iconSize: 17
                                                    color: FileManagerStyle.colOnSurfaceVariant
                                                }
                                                StyledToolTip { text: Translation.tr("Delete group") }
                                            }
                                        }
                                    }

                                    M3ERailGroup {
                                        visible: groupWrapper.computedRows.length > 0
                                        Layout.fillWidth: true
                                        collapsed: false
                                        editing: true
                                        hostHandlesMove: true
                                        currentLoc: root.currentLoc
                                        rows: groupWrapper.computedRows
                                        onRowEditToggleHide: row => root.store.toggleSideRow(groupWrapper.groupId, String(row.key ?? ""))
                                        onRowEditUnpin: row => root.store.unpinFolderFromGroup(String(row.pin || row.unpinPath || row.loc || ""), groupWrapper.groupId)
                                        onRowEditIcon: (row, src) => root.openPinIconPicker(row, src)
                                        onRowEditMove: (row, delta) => {
                                            // Swap with the neighbouring sibling (same parent), so tree rows
                                            // move within their drive and flat groups behave as before.
                                            const rows = groupWrapper.computedRows;
                                            const keys = rows.map(r => String(r.key ?? ""));
                                            const pk = String(row.parentKey ?? "");
                                            const sibs = rows.filter(r => String(r.parentKey ?? "") === pk).map(r => String(r.key ?? ""));
                                            const si = sibs.indexOf(String(row.key ?? ""));
                                            const other = sibs[si + delta];
                                            if (si < 0 || other === undefined)
                                                return;
                                            const a = keys.indexOf(String(row.key ?? ""));
                                            const b = keys.indexOf(other);
                                            keys[a] = other;
                                            keys[b] = String(row.key ?? "");
                                            root.store.patchSideGroup(groupWrapper.groupId, { order: keys });
                                        }
                                        onRowOrderCommitted: orderedKeys => {
                                            root.store.patchSideGroup(groupWrapper.groupId, { order: orderedKeys });
                                        }
                                    }

                                    // Dashed "+ New smart folder" CTA in edit mode
                                    Item {
                                        visible: groupWrapper.groupId === "smart"
                                        Layout.fillWidth: true
                                        Layout.topMargin: 3
                                        implicitHeight: 42

                                        DashedBorder {
                                            anchors.fill: parent
                                            radius: 21
                                            color: Qt.alpha(FileManagerStyle.colOutline, 0.5)
                                            borderWidth: 1
                                            dashLength: 5
                                            gapLength: 4
                                        }

                                        RippleButton {
                                            anchors.fill: parent
                                            buttonRadius: 21
                                            padding: 0
                                            colBackground: "transparent"
                                            colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.06)
                                            onClicked: root.store.addSmartFolder({
                                                name: Translation.tr("New smart folder"),
                                                icon: "folder_special",
                                                hue: "violet",
                                                scope: "everywhere",
                                                conds: [{ id: "cd-" + Date.now(), field: "type", op: "is", value: "Image" }]
                                            })
                                            contentItem: Item {
                                                anchors.fill: parent
                                                Row {
                                                    anchors.centerIn: parent
                                                    spacing: 8
                                                    MaterialSymbol { text: "folder_special"; iconSize: 18; color: FileManagerStyle.colOnSurfaceVariant; anchors.verticalCenter: parent.verticalCenter }
                                                    StyledText { text: Translation.tr("New smart folder"); font.pixelSize: 13; font.weight: Font.DemiBold; color: FileManagerStyle.colOnSurfaceVariant; anchors.verticalCenter: parent.verticalCenter }
                                                }
                                            }
                                        }
                                    }

                                    // Dashed "+ New workspace" CTA in edit mode
                                    Item {
                                        visible: groupWrapper.groupId === "workspaces"
                                        Layout.fillWidth: true
                                        Layout.topMargin: 3
                                        implicitHeight: 42

                                        DashedBorder {
                                            anchors.fill: parent
                                            radius: 21
                                            color: Qt.alpha(FileManagerStyle.colOutline, 0.5)
                                            borderWidth: 1
                                            dashLength: 5
                                            gapLength: 4
                                        }

                                        RippleButton {
                                            anchors.fill: parent
                                            buttonRadius: 21
                                            padding: 0
                                            colBackground: "transparent"
                                            colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.06)
                                            onClicked: root.store.addWs()
                                            contentItem: Item {
                                                anchors.fill: parent
                                                Row {
                                                    anchors.centerIn: parent
                                                    spacing: 8
                                                    MaterialSymbol { text: "add"; iconSize: 18; color: FileManagerStyle.colOnSurfaceVariant; anchors.verticalCenter: parent.verticalCenter }
                                                    StyledText { text: Translation.tr("New workspace"); font.pixelSize: 13; font.weight: Font.DemiBold; color: FileManagerStyle.colOnSurfaceVariant; anchors.verticalCenter: parent.verticalCenter }
                                                }
                                            }
                                        }
                                    }

                                    // Dashed "+ Add folder" CTA in edit mode (Places & custom groups)
                                    Item {
                                        id: addFolderBtnSlot
                                        visible: groupWrapper.canPin
                                        Layout.fillWidth: true
                                        Layout.topMargin: 3
                                        implicitHeight: 42

                                        DashedBorder {
                                            anchors.fill: parent
                                            radius: 21
                                            color: Qt.alpha(FileManagerStyle.colOutline, 0.5)
                                            borderWidth: 1
                                            dashLength: 5
                                            gapLength: 4
                                        }

                                        RippleButton {
                                            anchors.fill: parent
                                            buttonRadius: 21
                                            padding: 0
                                            colBackground: "transparent"
                                            colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.06)
                                            onClicked: root.openPinFolderMenu(addFolderBtnSlot, groupWrapper.groupId)
                                            contentItem: Item {
                                                anchors.fill: parent
                                                Row {
                                                    anchors.centerIn: parent
                                                    spacing: 8
                                                    MaterialSymbol { text: "create_new_folder"; iconSize: 18; color: FileManagerStyle.colOnSurfaceVariant; anchors.verticalCenter: parent.verticalCenter }
                                                    StyledText { text: Translation.tr("Add folder"); font.pixelSize: 13; font.weight: Font.DemiBold; color: FileManagerStyle.colOnSurfaceVariant; anchors.verticalCenter: parent.verticalCenter }
                                                }
                                            }
                                        }
                                    }
                                }

                                DropArea {
                                    anchors.fill: parent
                                    keys: ["fm-sidebar-group"]
                                    onEntered: drag => {
                                        if (!drag.source || !drag.source.isGroupDragWrapper || drag.source.visualIndex === undefined)
                                            return;
                                        const fromIdx = drag.source.visualIndex;
                                        const toIdx = groupWrapper.visualIndex;
                                        if (fromIdx !== toIdx && fromIdx >= 0 && toIdx >= 0)
                                            editGroupsModel.move(fromIdx, toIdx, 1);
                                    }
                                }
                            }
                        }

                        StyledListView {
                            id: editGroupsListView
                            anchors.left: parent.left
                            anchors.right: parent.right
                            height: contentHeight
                            interactive: false
                            spacing: 0
                            cacheBuffer: 0
                            model: editGroupsModel
                            delegate: editGroupDelegate
                            animatePopulate: false
                            animateAppearance: !Appearance.reducedMotion
                            animateMovement: !Appearance.reducedMotion
                        }
                    }

                    // Edit-mode bottom bar: "+ New group" + "Reset" (Sidebar.tsx:443-454)
                    RowLayout {
                        visible: root.editing
                        Layout.fillWidth: true
                        Layout.topMargin: 16
                        spacing: 8

                        RippleButton {
                            Layout.fillWidth: true
                            implicitHeight: 40
                            buttonRadius: 20
                            padding: 0
                            colBackground: FileManagerStyle.colSecondaryContainer
                            colBackgroundHover: FileManagerStyle.colSecondaryContainerHover
                            onClicked: root.store.addSideGroup()

                            contentItem: Item {
                                anchors.fill: parent
                                Row {
                                    anchors.centerIn: parent
                                    spacing: 6
                                    MaterialSymbol { text: "playlist_add"; iconSize: 18; color: FileManagerStyle.colOnSecondaryContainer; anchors.verticalCenter: parent.verticalCenter }
                                    StyledText { text: Translation.tr("New group"); font.pixelSize: 13; font.weight: Font.Bold; color: FileManagerStyle.colOnSecondaryContainer; anchors.verticalCenter: parent.verticalCenter }
                                }
                            }
                        }

                        Item {
                            implicitWidth: 96
                            implicitHeight: 40

                            DashedBorder {
                                anchors.fill: parent
                                radius: 20
                                color: Qt.alpha(FileManagerStyle.colOutline, 0.55)
                                borderWidth: 1
                                dashLength: 5
                                gapLength: 4
                            }

                            RippleButton {
                                anchors.fill: parent
                                buttonRadius: 20
                                padding: 0
                                colBackground: "transparent"
                                colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.06)
                                onClicked: root.store.resetSidebar()

                                contentItem: Item {
                                    anchors.fill: parent
                                    Row {
                                        anchors.centerIn: parent
                                        spacing: 6
                                        MaterialSymbol { text: "restart_alt"; iconSize: 18; color: FileManagerStyle.colOnSurface; anchors.verticalCenter: parent.verticalCenter }
                                        StyledText { text: Translation.tr("Reset"); font.pixelSize: 13; font.weight: Font.DemiBold; color: FileManagerStyle.colOnSurface; anchors.verticalCenter: parent.verticalCenter }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ── TransferDeck (Phase 6 — active copy/move queue) ─────────────
        TransferDeck {
            id: transferDeck
            Layout.fillWidth: true
            collapsed: root.collapsed
        }

        // ── What is on the clipboard, ready to paste ────────────────────
        ClipboardDeck {
            Layout.fillWidth: true
            store: root.store
            collapsed: root.collapsed
            onPasteRequested: root.pasteRequested()
        }

        // ── Pinned Trash row ────────────────────────────────────────────
        M3ERailGroup {
            id: trashGroup
            rowHeight: root.rowHeight
            Layout.fillWidth: true
            Layout.topMargin: 8
            collapsed: root.collapsed
            currentLoc: root.currentLoc
            dragOverIdx: root.dragOverKey === "trash" ? 0 : -1
            rows: [
                {
                    key: "trash",
                    label: Translation.tr("Trash"),
                    icon: root.trashCount > 0 ? "delete" : "delete_outline",
                    loc: "trash",
                    badge: String(root.trashCount),
                    badgeTone: "plain"
                },
                {
                    key: "settings",
                    label: Translation.tr("Settings"),
                    icon: "tune",
                    loc: "settings",
                    isSettings: true
                }
            ]
            onRowTriggered: row => root.handleRowClick(row)
        }
        }
    }

    // ── Its edge, to make it wider or narrower ─────────────────────────
    MouseArea {
        id: resizer
        property real grab: 0
        visible: !root.collapsed
        anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
        width: 7
        z: 40
        hoverEnabled: true
        preventStealing: true
        cursorShape: Qt.SplitHCursor
        onPressed: mouse => grab = root.width - mapToItem(root, mouse.x, 0).x
        onPositionChanged: mouse => {
            if (pressed)
                root.store.setSidebarWidth((mapToItem(root, mouse.x, 0).x + grab) / Math.max(0.5, root.sidebarScale));
        }
        onDoubleClicked: root.store.setSidebarWidth(FileManagerStyle.railWidthExpanded)

        Rectangle {
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            width: 4
            height: resizer.pressed ? 72 : 48
            radius: 2
            color: FileManagerStyle.colPrimary
            opacity: resizer.pressed ? 1 : resizer.containsMouse ? 0.6 : 0
            Behavior on opacity {
                enabled: !FileManagerStyle.reducedMotion
                animation: FileManagerStyle.motionFast.numberAnimation.createObject(this)
            }
            Behavior on height {
                enabled: !FileManagerStyle.reducedMotion
                animation: FileManagerStyle.motionFast.numberAnimation.createObject(this)
            }
        }
    }

    // ── Native Linux / Wayland DropArea (internal & external drops onto Places/Drives/Trash) ─
    DropArea {
        id: sidebarDropArea
        anchors.fill: parent
        keys: ["text/uri-list"]
        z: 30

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

        function extractPaths(drop): var {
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
            if (out.length === 0 && root.store?.dragActive) {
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

        function _handleMove(drag): void {
            if (!root.dragSurface || !sidebarDropArea.hasUriOffer(drag)) {
                root.clearDropHover();
                drag.accepted = false;
                return;
            }
            const pt = sidebarDropArea.mapToItem(root.dragSurface, drag.x, drag.y);
            const hit = root.hitTestDrop(pt.x, pt.y);
            if (!hit || !hit.dest) {
                // Keep drag.accepted = true so onPositionChanged keeps firing across sidebar rows
                drag.accepted = true;
                return;
            }
            if (hit.kind === "pin") {
                drag.accept(Qt.LinkAction);
                return;
            }
            drag.accept(hit.kind === "trash" ? Qt.MoveAction : (drag.proposedAction === Qt.MoveAction ? Qt.MoveAction : Qt.CopyAction));
        }

        onEntered: drag => sidebarDropArea._handleMove(drag)
        onPositionChanged: drag => sidebarDropArea._handleMove(drag)
        onExited: root.clearDropHover()
        onDropped: drop => {
            if (!root.dragSurface) {
                drop.accepted = false;
                return;
            }
            const pt = sidebarDropArea.mapToItem(root.dragSurface, drop.x, drop.y);
            const hit = root.hitTestDrop(pt.x, pt.y);
            root.clearDropHover();
            if (!hit || !hit.dest) {
                drop.accepted = false;
                return;
            }
            const paths = sidebarDropArea.extractPaths(drop);
            if (paths.length === 0) {
                drop.accepted = false;
                return;
            }
            const internal = !!(root.store?.dragActive);
            if (internal)
                root.store.internalDropHandled = true;

            if (hit.kind === "pin") {
                const targetGroup = String(hit.dest || "places");
                const toPin = internal ? (root.store?.dragFolderPaths ?? []) : paths;
                if (toPin.length === 0) {
                    drop.accepted = false;
                    return;
                }
                for (let i = 0; i < toPin.length; i++)
                    root.store.pinFolderToGroup(String(toPin[i]), targetGroup);
                drop.accept(Qt.LinkAction);
                return;
            }

            if (hit.kind === "trash") {
                FileManagerService.trashItems(paths, res => {
                    if (res && res.ok) {
                        root.store.recordTrash(paths);
                        if (internal)
                            root.store.setSel([], "");
                        root.refreshTrashCount();
                        const parents = {};
                        for (let i = 0; i < paths.length; i++) {
                            const p = String(paths[i] ?? "");
                            const sl = p.lastIndexOf("/");
                            const par = sl <= 0 ? "/" : p.slice(0, sl);
                            if (!parents[par]) {
                                parents[par] = true;
                                FileManagerService.directoryMutated(par);
                            }
                        }
                        FileManagerService.directoryMutated("trash");
                        root.store.showToast(
                            Translation.tr("%1 %2 moved to trash").arg(paths.length).arg(paths.length === 1 ? Translation.tr("item") : Translation.tr("items")),
                            "delete", Translation.tr("Undo"), () => root.store.undo()
                        );
                    } else {
                        root.store.showToast(String(res?.error ?? Translation.tr("Failed to move to trash")), "error", "", null);
                    }
                });
                drop.accept(Qt.MoveAction);
                return;
            }

            const dest = String(hit.dest);
            const sameRoot = FileManagerService.rootMountOf(paths[0]) === FileManagerService.rootMountOf(dest);
            const doCopy = internal
                ? (root.store.dragCopyMode || drop.proposedAction === Qt.CopyAction || !sameRoot)
                : (drop.proposedAction !== Qt.MoveAction);
            const op = doCopy ? "copy" : "move";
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
            if (internal && op === "move")
                root.store.setSel([], "");
            TransferService.enqueue(filtered, dest, op);
            drop.accept(op === "move" ? Qt.MoveAction : Qt.CopyAction);
        }
    }
}
