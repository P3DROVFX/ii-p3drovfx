//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

// File Manager: standalone Material 3 Expressive file manager integrated into the ii shell.
// Runs in its own qs -p process so closing it returns 100% of its RAM to the OS:
//   qs -p ~/.config/quickshell/ii/apps/filemanager.qml [ipc call filemanager open [path]]
// Imports resolve against apps/ (slim Appearance/Config/GlobalStates; see apps/README.md).

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "./filemanager"
import "./filemanager/chrome"
import "./filemanager/views"
import "./filemanager/details"

ApplicationWindow {
    id: root

    visible: true
    // The sidebar is always open, so the bento grid needs the full desktop width.
    // Height is intentionally unchanged from Phase 0.
    width: store.windowWidth >= 880 ? store.windowWidth : Math.min(1920, Math.round((Screen.width || 1920) * 0.96))
    height: store.windowHeight >= 560 ? store.windowHeight : Math.min(900, Math.round((Screen.height || 1080) * 0.84))
    minimumWidth: 880
    minimumHeight: 560
    title: "File Manager"
    color: FileManagerStyle.colSurface

    onWidthChanged: geomDebounce.restart()
    onHeightChanged: geomDebounce.restart()

    Timer {
        id: geomDebounce
        interval: 400
        repeat: false
        onTriggered: store.saveWindowGeometry(Math.round(root.width), Math.round(root.height))
    }

    onClosing: {
        store.captureOpenTabs();
        store.saveWindowGeometry(Math.round(root.width), Math.round(root.height));
        store.savePrefs();
        TransferService.shutdown();
        GitService.shutdown();
        FileManagerService.releasePhoneGallery();
        Qt.quit();
    }
    onActiveChanged: {
        if (root.active)
            FileManagerService.loadIiLinkPhones();
    }

    Connections {
        target: TransferService
        function onTransferFinished(job) {
            if (!job) return;
            const verb = job.op === "move" ? Translation.tr("Moved") : Translation.tr("Copied");
            store.showToast(
                `${verb} ${job.count} ${job.count === 1 ? Translation.tr("item") : Translation.tr("items")} → ${job.toName}`,
                job.op === "move" ? "drive_file_move" : "content_copy", "", null
            );
        }
        function onTransferFailed(job) {
            if (!job) return;
            store.showToast(String(job.error || Translation.tr("Transfer failed")), "error", "", null);
        }
    }

    readonly property alias fmStore: store

    FileManagerStore {
        id: store
        onNavigationChanged: gcTimer.restart()
        onTabSwitched: gcTimer.restart()
        onDetailsVisibilityChanged: if (!store.detailsVisible) gcTimer.restart()

        onDragChipPrepared: (count, label, copyMode) => {
            dragChip.chipCount = count;
            dragChip.chipLabel = label;
            dragChip.chipCopy = copyMode;
            dragChipGrabTimer.restart();
        }

        onNativeDragRequested: (paths, label, sourcePaneId, copyMode) => {
            nativeDragProxy.execDrag(paths, label, sourcePaneId, copyMode);
        }
    }

    Component.onCompleted: {
        FileManagerService.loadRoots(null);
        FileManagerService.loadRcloneRemotes(null);
    }

    // Reclaim destroyed Loader subtrees and textures promptly after page/tab switches.
    Timer {
        id: gcTimer
        interval: 280
        repeat: false
        onTriggered: gc()
    }

    // Single-instance IPC handler: launcher & shell reuse the running process.
    IpcHandler {
        target: "filemanager"

        function open(path: string): void {
            const target = String(path ?? "").trim();
            if (target.length > 0)
                store.navigate(target);
            root.raise();
            root.requestActivate();
        }

        function openTab(path: string): void {
            const target = String(path ?? "").trim();
            store.newTab(target.length > 0 ? target : "home");
            root.raise();
            root.requestActivate();
        }

        function quit(): void {
            store.captureOpenTabs();
            store.saveWindowGeometry(Math.round(root.width), Math.round(root.height));
            store.savePrefs();
            TransferService.shutdown();
            GitService.shutdown();
            FileManagerService.releasePhoneGallery();
            Qt.quit();
        }
    }

    // Global window shortcuts (Tab / Search / Location / Navigation)
    Shortcut { sequence: "Ctrl+T"; onActivated: store.newTab("home") }
    Shortcut { sequence: "Ctrl+W"; onActivated: store.closeTab(store.activeTabId) }
    Shortcut { sequence: "Ctrl+F"; onActivated: toolbar.focusSearch() }
    Shortcut { sequence: "Ctrl+L"; onActivated: toolbar.focusBreadcrumbEdit() }
    Shortcut { sequence: "Alt+Left"; onActivated: store.back() }
    Shortcut { sequence: "Alt+Right"; onActivated: store.forward() }
    Shortcut { sequence: "Alt+Up"; onActivated: store.up() }

    ScreenFitScale {
        anchors.fill: parent
        screen: root.screen

        Item {
            id: windowSurface
            anchors.fill: parent

            // Main M3E window frame matching App.tsx (Sidebar + TabBar/Toolbar/Panes/Details).
            RowLayout {
                anchors.fill: parent
                anchors.margins: FileManagerStyle.paneGap
                spacing: FileManagerStyle.paneGap

                // ── Responsive Collapsible Sidebar (Clock-Style Rail) ───
                FileManagerSidebar {
                    id: sidebar
                    Layout.fillHeight: true
                    store: store
                    dragSurface: windowSurface
                    forceCollapsed: root.width < 1100
                }

                // ── Main content column ─────────────────────────────────
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 0

                    FileManagerTabBar {
                        id: tabBar
                        Layout.fillWidth: true
                        store: store
                        onCloseWindowRequested: Qt.quit()
                    }

                    FileManagerToolbar {
                        id: toolbar
                        Layout.fillWidth: true
                        store: store
                        menuHost: contextMenu
                        firstTabActive: (store.tabs?.length ?? 0) > 0 && store.tabs[0].id === store.activeTabId

                        onCreateFolderRequested: {
                            const fv = panesHost.activeFolderView();
                            if (fv) fv.createNewFolder();
                        }

                        onCreateFileRequested: name => {
                            const fv = panesHost.activeFolderView();
                            if (fv) fv.createNewFile(name);
                        }

                        onCopyRequested: cut => {
                            const sel = store.activePane?.sel ?? [];
                            if (sel.length > 0)
                                store.setClip(sel, cut ? "cut" : "copy");
                        }

                        onPasteRequested: {
                            const fv = panesHost.activeFolderView();
                            if (fv) fv.pasteHere("");
                        }

                        onRenameRequested: {
                            const sel = store.activePane?.sel ?? [];
                            if (sel.length === 1)
                                store.setPane({ renaming: sel[0] });
                        }

                        onTrashRequested: {
                            const fv = panesHost.activeFolderView();
                            if (fv) fv.trashSelection(store.activePane?.sel ?? []);
                        }

                        onSelectAllRequested: {
                            const fv = panesHost.activeFolderView();
                            if (fv) fv.selectAll();
                        }

                        onInvertSelectionRequested: {
                            const fv = panesHost.activeFolderView();
                            if (fv) fv.invertSelection();
                        }
                    }

                    // Panes + Details row
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.topMargin: FileManagerStyle.paneGap
                        spacing: FileManagerStyle.paneGap

                        // Dual side-by-side PanesHost (Phase 5)
                        PanesHost {
                            id: panesHost
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            store: root.fmStore
                            menuHost: contextMenu
                            dragSurface: windowSurface
                            onTrashMutated: sidebar.refreshTrashCount()
                        }

                        // Contextual Details Side Sheet (Phase 7 — lazily loaded; 0 RAM when hidden)
                        DetailsPanel {
                            id: detailsPanel
                            visible: open || shouldMount || implicitWidth > 0
                            store: root.fmStore
                            onTrashMutated: sidebar.refreshTrashCount()
                        }

                        // Connect to Server Side Sheet (Phase 11.1 — SMB/SFTP/rclone; 0 RAM & 0 layout gap when closed)
                        ConnectServerSheet {
                            id: connectServerSheet
                            visible: open || shouldMount || implicitWidth > 0
                            store: root.fmStore
                        }
                    }
                }
            }

            // Off-screen M3E Drag Chip Template (snapshotted into Wayland/X11 native QDrag cursor)
            Rectangle {
                id: dragChip
                property int chipCount: 1
                property string chipLabel: ""
                property bool chipCopy: false
                x: -2000
                y: -2000
                implicitHeight: 40
                implicitWidth: Math.min(280, dragChipRow.implicitWidth + 24)
                radius: 20
                color: chipCopy ? FileManagerStyle.colTertiaryContainer : FileManagerStyle.colPrimaryContainer

                Row {
                    id: dragChipRow
                    anchors.centerIn: parent
                    spacing: 8

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 24
                        height: 24
                        radius: 12
                        color: dragChip.chipCopy ? FileManagerStyle.colTertiary : FileManagerStyle.colPrimary

                        StyledText {
                            anchors.centerIn: parent
                            text: String(dragChip.chipCount)
                            font.pixelSize: 12
                            font.weight: Font.Bold
                            font.variableAxes: FileManagerStyle.axesDigits
                            color: dragChip.chipCopy ? FileManagerStyle.colOnTertiary : FileManagerStyle.colOnPrimary
                        }
                    }

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(180, implicitWidth)
                        elide: Text.ElideRight
                        text: dragChip.chipLabel
                        font.pixelSize: 13
                        font.weight: Font.Bold
                        font.variableAxes: FileManagerStyle.axesRound
                        color: dragChip.chipCopy ? FileManagerStyle.colOnTertiaryContainer : FileManagerStyle.colOnPrimaryContainer
                    }
                }
            }

            Timer {
                id: dragChipGrabTimer
                interval: 1
                repeat: false
                onTriggered: {
                    if (dragChip.width > 0 && dragChip.height > 0) {
                        dragChip.grabToImage(result => {
                            nativeDragProxy.chipImage = result.url;
                        });
                    }
                }
            }

            // Synchronous Native Linux/Wayland QDrag Proxy (FileDragArea pattern: works across workspaces, scratchpads, and all apps)
            Item {
                id: nativeDragProxy
                visible: false
                property url chipImage: ""

                Drag.dragType: Drag.None
                Drag.supportedActions: Qt.CopyAction | Qt.MoveAction | Qt.LinkAction
                Drag.proposedAction: Qt.MoveAction
                Drag.hotSpot.x: 0
                Drag.hotSpot.y: 0

                function _pathToFileUri(p: string): string {
                    const parts = p.split("/");
                    for (let i = 0; i < parts.length; i++)
                        parts[i] = encodeURIComponent(parts[i]);
                    return "file://" + parts.join("/");
                }

                function execDrag(paths, label: string, sourcePaneId: string, copyMode: bool): void {
                    const uris = [];
                    const dirSet = {};
                    const dirs = [];
                    for (let i = 0; i < paths.length; i++) {
                        const p = String(paths[i] ?? "");
                        if (p.length === 0)
                            continue;
                        uris.push(_pathToFileUri(p));
                        const sl = p.lastIndexOf("/");
                        const par = sl <= 0 ? "/" : p.slice(0, sl);
                        if (!dirSet[par]) {
                            dirSet[par] = true;
                            dirs.push(par);
                        }
                    }
                    if (uris.length === 0)
                        return;

                    store.dragPaths = paths.slice();
                    store.dragLabel = label;
                    store.dragSourcePaneId = sourcePaneId;
                    store.dragCopyMode = copyMode;
                    store.internalDropHandled = false;
                    store.dragActive = true;

                    let dropAction = Qt.IgnoreAction;
                    try {
                        nativeDragProxy.Drag.mimeData = {
                            "text/uri-list": uris.join("\r\n") + "\r\n",
                            "text/plain": paths.join("\n"),
                            "application/x-ii-fm-drag": JSON.stringify({
                                paths: paths,
                                sourcePaneId: sourcePaneId
                            })
                        };
                        nativeDragProxy.Drag.imageSource = nativeDragProxy.chipImage.toString().length > 0
                            ? nativeDragProxy.chipImage
                            : Quickshell.iconPath("text-x-generic");
                        nativeDragProxy.Drag.proposedAction = copyMode ? Qt.CopyAction : Qt.MoveAction;
                        nativeDragProxy.Drag.active = true;
                        dropAction = nativeDragProxy.Drag.startDrag(Qt.CopyAction | Qt.MoveAction | Qt.LinkAction);
                    } finally {
                        nativeDragProxy.Drag.active = false;
                        nativeDragProxy.Drag.mimeData = ({});
                        nativeDragProxy.Drag.imageSource = "";
                        const handledInternally = store.internalDropHandled;
                        store.dragActive = false;
                        store.dragPaths = [];
                        store.dragLabel = "";
                        store.dragSourcePaneId = "";
                        store.dragCopyMode = false;
                        store.internalDropHandled = false;
                        sidebar.clearDropHover();
                        panesHost.clearDropHover();
                        if (!handledInternally && dropAction === Qt.MoveAction) {
                            for (let i = 0; i < dirs.length; i++)
                                FileManagerService.directoryMutated(dirs[i]);
                        }
                    }
                }
            }

            // Window-level overlays (0 RAM when closed via internal Loaders)
            M3EGroupedMenu {
                id: contextMenu
            }

            M3ESnackbar {
                toast: store.toast
                onDismissed: store.dismissToast()
            }
        }
    }
}
