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

        onDragMoved: (winX, winY, copyMode) => {
            // Hand off to native OS drag-out while pointer is still grabbed near window edge
            if (winX < 18 || winY < 18 || winX > windowSurface.width - 18 || winY > windowSurface.height - 18) {
                const paths = (store.dragPaths ?? []).slice();
                if (paths.length > 0 && !externalDragProxy.active) {
                    sidebar.clearDropHover();
                    panesHost.clearDropHover();
                    externalDragProxy.launch(paths);
                    store.cancelDrag();
                    return;
                }
            }
            const sideHit = sidebar.hitTestDrop(winX, winY);
            if (sideHit) {
                panesHost.clearDropHover();
                store.dragTargetLabel = sideHit.label;
                return;
            }
            const paneHit = panesHost.hitTestDrop(winX, winY);
            store.dragTargetLabel = paneHit ? paneHit.label : "";
        }

        onDragDropped: (winX, winY, copyMode) => {
            const paths = (store.dragPaths ?? []).slice();
            if (paths.length === 0)
                return;
            const hit = sidebar.hitTestDrop(winX, winY) || panesHost.hitTestDrop(winX, winY);
            sidebar.clearDropHover();
            panesHost.clearDropHover();
            if (!hit || !hit.dest)
                return;

            if (hit.kind === "trash") {
                FileManagerService.trashItems(paths, res => {
                    if (res && res.ok) {
                        store.setSel([], "");
                        sidebar.refreshTrashCount();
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
                        store.showToast(
                            Translation.tr("%1 %2 moved to trash").arg(paths.length).arg(paths.length === 1 ? Translation.tr("item") : Translation.tr("items")),
                            "delete", "", null
                        );
                    } else {
                        store.showToast(String(res?.error ?? Translation.tr("Failed to move to trash")), "error", "", null);
                    }
                });
                return;
            }

            const dest = String(hit.dest);
            const sameRoot = FileManagerService.rootMountOf(paths[0]) === FileManagerService.rootMountOf(dest);
            const doCopy = copyMode || !sameRoot;
            const samePaneImmediate = !doCopy && hit.kind === "folder" && hit.paneId === store.dragSourcePaneId;
            if (samePaneImmediate) {
                FileManagerService.moveItems(paths, dest, res => {
                    if (res && res.ok) {
                        store.setSel([], "");
                        store.showToast(
                            Translation.tr("Moved %1 %2 to %3")
                                .arg(paths.length)
                                .arg(paths.length === 1 ? Translation.tr("item") : Translation.tr("items"))
                                .arg(hit.label),
                            "drive_file_move", "", null
                        );
                    } else {
                        store.showToast(String(res?.error ?? Translation.tr("Transfer failed")), "error", "", null);
                    }
                });
            } else {
                if (!doCopy)
                    store.setSel([], "");
                TransferService.enqueue(paths, dest, doCopy ? "copy" : "move");
            }
        }

        onDragEnded: {
            sidebar.clearDropHover();
            panesHost.clearDropHover();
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

            // Floating M3E Drag Ghost Pill (Phase 5)
            Rectangle {
                id: dragGhost
                visible: store.dragActive
                x: Math.max(8, Math.min(windowSurface.width - width - 8, store.dragWindowX + 14))
                y: Math.max(8, Math.min(windowSurface.height - height - 8, store.dragWindowY + 14))
                implicitHeight: 40
                implicitWidth: Math.min(280, dragGhostRow.implicitWidth + 24)
                radius: 20
                color: store.dragCopyMode ? FileManagerStyle.colTertiaryContainer : FileManagerStyle.colPrimaryContainer
                z: 100

                StyledRectangularShadow {
                    target: dragGhost
                }

                Row {
                    id: dragGhostRow
                    anchors.centerIn: parent
                    spacing: 8

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 24
                        height: 24
                        radius: 12
                        color: store.dragCopyMode ? FileManagerStyle.colTertiary : FileManagerStyle.colPrimary

                        StyledText {
                            anchors.centerIn: parent
                            text: String((store.dragPaths ?? []).length)
                            font.pixelSize: 12
                            font.weight: Font.Bold
                            font.variableAxes: FileManagerStyle.axesDigits
                            color: store.dragCopyMode ? FileManagerStyle.colOnTertiary : FileManagerStyle.colOnPrimary
                        }
                    }

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(180, implicitWidth)
                        elide: Text.ElideRight
                        text: store.dragTargetLabel.length > 0
                            ? `${store.dragCopyMode ? Translation.tr("Copy to") : Translation.tr("Move to")} ${store.dragTargetLabel}`
                            : store.dragLabel
                        font.pixelSize: 13
                        font.weight: Font.Bold
                        font.variableAxes: FileManagerStyle.axesRound
                        color: store.dragCopyMode ? FileManagerStyle.colOnTertiaryContainer : FileManagerStyle.colOnPrimaryContainer
                    }
                }
            }

            // Native OS Drag-Out Proxy (allows dragging files out of File Manager into other apps)
            Item {
                id: externalDragProxy
                width: 1
                height: 1
                property bool active: false
                Drag.dragType: Drag.Automatic
                Drag.supportedActions: Qt.CopyAction | Qt.MoveAction

                function launch(paths): void {
                    const uris = [];
                    for (let i = 0; i < paths.length; i++) {
                        const p = String(paths[i] ?? "");
                        if (p.length > 0)
                            uris.push("file://" + encodeURI(p));
                    }
                    if (uris.length === 0)
                        return;
                    externalDragProxy.active = true;
                    externalDragProxy.Drag.mimeData = {
                        "text/uri-list": uris.join("\r\n") + "\r\n",
                        "text/plain": paths.join("\n")
                    };
                    externalDragProxy.Drag.startDrag(Qt.CopyAction | Qt.MoveAction);
                    externalDragProxy.active = false;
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
