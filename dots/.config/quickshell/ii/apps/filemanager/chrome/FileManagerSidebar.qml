pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import ".."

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
    property Item dragSurface: null
    property bool forceCollapsed: false
    property int trashCount: 0
    property string dragOverKey: ""

    function indexOfKey(rows, key: string): int {
        if (!key || !Array.isArray(rows))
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
            return null;
        }
        if (trashGroup && trashGroup.visible) {
            const trashHit = trashGroup.hitTestRow(root.dragSurface, winX, winY);
            if (trashHit && trashHit.row && String(trashHit.row.loc ?? "") === "trash") {
                root.dragOverKey = String(trashHit.row.key ?? "trash");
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
            const groups = [placesGroup, drivesGroup, devicesGroup, networkGroup];
            for (let g = 0; g < groups.length; g++) {
                const grp = groups[g];
                if (!grp || !grp.visible)
                    continue;
                const hit = grp.hitTestRow(root.dragSurface, winX, winY);
                if (hit && hit.row && hit.row.loc) {
                    const loc = String(hit.row.loc);
                    if (!root.store.isVirtual(loc)) {
                        root.dragOverKey = String(hit.row.key ?? "");
                        return {
                            kind: "sidebar",
                            dest: loc,
                            label: String(hit.row.label ?? loc)
                        };
                    }
                }
            }
        }
        root.dragOverKey = "";
        return null;
    }

    function clearDropHover(): void {
        root.dragOverKey = "";
    }

    readonly property bool collapsed: root.forceCollapsed || (root.store?.railCollapsed ?? false)
    readonly property string currentLoc: root.store?.currentLocation ?? "home"
    readonly property string userName: String(Quickshell.env("USER") ?? "user")
    property string hostName: "linux"

    implicitWidth: root.collapsed
        ? FileManagerStyle.railWidthCollapsed
        : FileManagerStyle.railWidthExpanded

    Behavior on implicitWidth {
        enabled: !FileManagerStyle.reducedMotion
        animation: FileManagerStyle.motionDefault.numberAnimation.createObject(this)
    }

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
            root.store.showToast(Translation.tr("Mounting %1…").arg(lbl), "hard_drive", "", null);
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
        if (row.repoPath) {
            root.store.repoSel = String(row.repoPath);
            root.store.navigate("repos");
            return;
        }
        if (row.loc)
            root.store.navigate(String(row.loc));
    }

    function handleTrailingClick(row): void {
        if (!row)
            return;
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
        for (let i = 0; i < pinned.length; i++) {
            const p = String(pinned[i] ?? "");
            if (!p)
                continue;
            const parts = p.split("/").filter(Boolean);
            const name = parts.length > 0 ? parts[parts.length - 1] : "/";
            rows.push({
                key: "pin:" + p,
                label: name,
                icon: "push_pin",
                loc: p,
                trailingIcon: "close",
                trailingClickable: true,
                trailingTooltip: Translation.tr("Unpin"),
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
    readonly property var driveRows: {
        const list = FileManagerService.roots ?? [];
        const out = [];
        for (let i = 0; i < list.length; i++) {
            const r = list[i];
            if (r.type !== "disk")
                continue;
            const isMounted = r.mounted !== false && String(r.mount ?? "").length > 0;
            const ratio = isMounted && r.total > 0 ? (r.used / r.total) : -1;
            out.push({
                key: isMounted ? r.mount : String(r.id ?? r.device ?? ""),
                label: String(r.label ?? r.mount ?? r.device),
                icon: String(r.icon ?? "hard_drive_2"),
                loc: isMounted ? String(r.mount) : "",
                unmountedDevice: isMounted ? "" : String(r.device ?? ""),
                usageRatio: ratio,
                usageColor: ratio > 0.8 ? FileManagerStyle.colAmber : FileManagerStyle.colPrimary,
                trailingText: isMounted ? `${Math.round(ratio * 100)}%` : Translation.tr("Mount")
            });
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
                out.push({
                    key: r.iiLinkDev ? ("phone:" + r.iiLinkDev) : (isMounted ? r.mount : String(r.id ?? "")),
                    label: String(r.label ?? r.mount ?? "Phone"),
                    icon: String(r.icon ?? "smartphone"),
                    loc: isMounted ? String(r.mount) : "",
                    iiLinkDev: isMounted ? "" : String(r.iiLinkDev ?? ""),
                    usageRatio: ratio,
                    usageColor: FileManagerStyle.colTertiary,
                    trailingIcon: isMounted ? batIcon : "",
                    trailingText: isMounted
                        ? (bat >= 0 ? `${Math.round(bat)}%` : (ratio >= 0 ? `${Math.round(ratio * 100)}%` : ""))
                        : (r.mounting ? Translation.tr("Connecting…") : Translation.tr("Mount")),
                    trailingClickable: false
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
        for (let i = 0; i < list.length; i++) {
            const r = list[i];
            if (r.type !== "network" && r.type !== "cloud")
                continue;
            const lbl = String(r.label ?? r.mount);
            seenMounts[String(r.mount)] = true;
            out.push({
                key: r.mount,
                label: lbl,
                icon: String(r.icon ?? (r.type === "cloud" ? "cloud" : "lan")),
                loc: String(r.mount),
                trailingIcon: "eject",
                trailingClickable: true,
                trailingTooltip: Translation.tr("Unmount"),
                ejectMount: String(r.mount)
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

    readonly property int locationCount: (FileManagerService.roots?.length ?? 0) + root.placesRows.length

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
                spacing: 12

                MaterialShapeWrappedMaterialSymbol {
                    visible: !root.collapsed
                    shape: brandHover.hovered ? MaterialShape.Shape.Sunny : MaterialShape.Shape.Cookie9Sided
                    text: "folder_open"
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
                        text: Translation.tr("Files")
                        font.family: FileManagerStyle.fontTitle
                        font.pixelSize: 23
                        font.variableAxes: FileManagerStyle.axesDisplay
                        color: FileManagerStyle.colOnSurface
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: `${root.userName}@${root.hostName} · ${root.locationCount} ${Translation.tr("locations")}`
                        elide: Text.ElideRight
                        font.pixelSize: 11
                        font.variableAxes: FileManagerStyle.axesCondensed
                        color: FileManagerStyle.colSubtext
                    }
                }

                RippleButton {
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

        // ── Scrollable Rail Sections ────────────────────────────────────
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true

            Flickable {
                id: railFlick
                anchors.fill: parent
                contentWidth: width
                contentHeight: railCol.implicitHeight + 12
                boundsBehavior: Flickable.StopAtBounds
                clip: true

                TouchpadScrollHandler {
                    flickable: railFlick
                }

                ColumnLayout {
                    id: railCol
                    width: railFlick.width
                    spacing: 0

                    // Top virtual destinations (Home / Recent / Starred)
                    M3ERailGroup {
                        Layout.fillWidth: true
                        Layout.topMargin: 4
                        collapsed: root.collapsed
                        currentLoc: root.currentLoc
                        rows: [
                            { key: "home", label: Translation.tr("Home"), icon: "space_dashboard", loc: "home" },
                            { key: "recent", label: Translation.tr("Recent"), icon: "schedule", loc: "recent" },
                            { key: "starred", label: Translation.tr("Starred"), icon: "star", loc: "starred" }
                        ]
                        onRowTriggered: row => root.handleRowClick(row)
                    }

                    // GitHub section
                    M3ECollapsibleSection {
                        Layout.fillWidth: true
                        title: Translation.tr("GitHub")
                        collapsed: root.collapsed

                        M3ERailGroup {
                            Layout.fillWidth: true
                            collapsed: root.collapsed
                            currentLoc: root.currentLoc
                            rows: root.githubRows
                            onRowTriggered: row => root.handleRowClick(row)
                        }
                    }

                    // Places section
                    M3ECollapsibleSection {
                        Layout.fillWidth: true
                        title: Translation.tr("Places")
                        collapsed: root.collapsed

                        M3ERailGroup {
                            id: placesGroup
                            Layout.fillWidth: true
                            collapsed: root.collapsed
                            currentLoc: root.currentLoc
                            rows: root.placesRows
                            dragOverIdx: root.indexOfKey(root.placesRows, root.dragOverKey)
                            onRowTriggered: row => root.handleRowClick(row)
                        }
                    }

                    // Drives section
                    M3ECollapsibleSection {
                        visible: root.driveRows.length > 0
                        Layout.fillWidth: true
                        title: Translation.tr("Drives")
                        collapsed: root.collapsed

                        M3ERailGroup {
                            id: drivesGroup
                            Layout.fillWidth: true
                            collapsed: root.collapsed
                            currentLoc: root.currentLoc
                            rows: root.driveRows
                            dragOverIdx: root.indexOfKey(root.driveRows, root.dragOverKey)
                            onRowTriggered: row => root.handleRowClick(row)
                        }
                    }

                    // Devices section (external USB / phones)
                    M3ECollapsibleSection {
                        visible: root.deviceRows.length > 0
                        Layout.fillWidth: true
                        title: Translation.tr("Devices")
                        collapsed: root.collapsed

                        M3ERailGroup {
                            id: devicesGroup
                            Layout.fillWidth: true
                            collapsed: root.collapsed
                            currentLoc: root.currentLoc
                            rows: root.deviceRows
                            dragOverIdx: root.indexOfKey(root.deviceRows, root.dragOverKey)
                            onRowTriggered: row => root.handleRowClick(row)
                            onTrailingTriggered: row => root.handleTrailingClick(row)
                        }
                    }

                    // Network & cloud section
                    M3ECollapsibleSection {
                        visible: root.networkRows.length > 0
                        Layout.fillWidth: true
                        title: Translation.tr("Network & cloud")
                        collapsed: root.collapsed

                        M3ERailGroup {
                            id: networkGroup
                            Layout.fillWidth: true
                            collapsed: root.collapsed
                            currentLoc: root.currentLoc
                            rows: root.networkRows
                            dragOverIdx: root.indexOfKey(root.networkRows, root.dragOverKey)
                            onRowTriggered: row => root.handleRowClick(row)
                            onTrailingTriggered: row => root.handleTrailingClick(row)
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

        // ── Pinned Trash row ────────────────────────────────────────────
        M3ERailGroup {
            id: trashGroup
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
