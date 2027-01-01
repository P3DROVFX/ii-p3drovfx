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
// Opened by address below: stock Quickshell finds what these folders use only if they are imported.
import "./filemanager/details" as DetailsFiles

ApplicationWindow {
    id: root

    readonly property real screenWidth: Screen.width || 1920
    readonly property real screenHeight: Screen.height || 1080
    readonly property real defaultWidth: Math.round(Math.min(1800, root.screenWidth * 0.92))
    readonly property real defaultHeight: Math.round(Math.min(860, root.screenHeight * 0.82))
    readonly property real maxFitWidth: Math.round(root.screenWidth * 0.95)
    readonly property real maxFitHeight: Math.round(root.screenHeight * 0.85)

    visible: true
    // Initial screen-relative footprint; saved geometry is applied once on prefsLoaded so
    // Hyprland fullscreen / tiling resizes are never snapped back by a reactive width/height binding.
    width: root.defaultWidth
    height: root.defaultHeight
    minimumWidth: Math.min(880, Math.round(root.screenWidth * 0.65))
    minimumHeight: Math.min(560, Math.round(root.screenHeight * 0.65))
    title: "File Manager"
    color: Appearance.windowColor(FileManagerStyle.colSurface)

    property bool _initialGeomApplied: false
    readonly property bool _isMaximizedOrFullscreen:
        root.visibility === Window.FullScreen || root.visibility === Window.Maximized

    function _applyInitialGeometry(): void {
        if (root._initialGeomApplied)
            return;
        root._initialGeomApplied = true;
        if (root._isMaximizedOrFullscreen)
            return;
        if (store.windowWidth >= root.minimumWidth)
            root.width = Math.min(root.maxFitWidth, store.windowWidth);
        if (store.windowHeight >= root.minimumHeight)
            root.height = Math.min(root.maxFitHeight, store.windowHeight);
    }

    onWidthChanged: if (!root._isMaximizedOrFullscreen) geomDebounce.restart()
    onHeightChanged: if (!root._isMaximizedOrFullscreen) geomDebounce.restart()

    Timer {
        id: geomDebounce
        interval: 400
        repeat: false
        onTriggered: {
            if (!root._isMaximizedOrFullscreen)
                store.saveWindowGeometry(Math.round(root.width), Math.round(root.height));
        }
    }

    onClosing: {
        store.captureOpenTabs();
        if (!root._isMaximizedOrFullscreen)
            store.saveWindowGeometry(Math.round(root.width), Math.round(root.height));
        store.savePrefs();
        TransferService.shutdown();
        GitService.shutdown();
        FileManagerService.releasePhoneGallery();
        Qt.quit();
    }
    onActiveChanged: {
        TransferService.windowFocused = root.active;
        FileManagerService.phoneShareWatch = root.active;
        if (root.active) {
            FileManagerService.loadIiLinkPhones();
            store.refreshClip();
        }
    }

    Connections {
        target: TransferService
        function onTransferFinished(job) {
            if (!job) return;
            const verb = job.op === "move" ? Translation.tr("Moved")
                : (job.op === "extract" ? Translation.tr("Extracted")
                : (job.op === "compress" ? Translation.tr("Compressed") : Translation.tr("Copied")));
            const icon = job.op === "move" ? "drive_file_move"
                : ((job.op === "extract" || job.op === "compress") ? "folder_zip" : "content_copy");
            if (job.op === "move")
                store.recordMove(job.paths, job.toDir, job.destPaths);
            else
                store.recordCreated(job.destPaths, verb);
            store.showToast(
                `${verb} ${job.count} ${job.count === 1 ? Translation.tr("item") : Translation.tr("items")} → ${job.toName}`,
                icon,
                Translation.tr("Undo"), () => store.undo()
            );
        }
        function onTransferFailed(job) {
            if (!job) return;
            store.showToast(String(job.error || Translation.tr("Transfer failed")), "error", "", null);
        }
    }

    readonly property alias fmStore: store

    // Global file shortcuts must not hijack typing in inline rename, search, breadcrumb or sheets.
    readonly property bool textFieldFocused: {
        const item = root.activeFocusItem;
        if (!item)
            return false;
        return (item instanceof TextInput) || (item instanceof TextArea);
    }
    readonly property bool fileShortcutsEnabled: !root.textFieldFocused && !(store.activeRenameInput && store.activePane?.renaming)

    // A menu or a sheet that closes takes the focus away with it: give it back to the folder.
    onActiveFocusItemChanged: if (!root.activeFocusItem) Qt.callLater(root.focusFolder)
    function focusFolder(): void {
        if (!root.activeFocusItem && !contextMenu.compactOpen)
            panesHost.activeFolderView()?.forceActiveFocus();
    }

    FileManagerStore {
        id: store
        panesPushOccupied: (detailsPanelLoader.item?.pushOccupied ?? 0) + (connectServerLoader.item?.pushOccupied ?? 0)
            + (conflictSheetLoader.item?.pushOccupied ?? 0) + (passwordSheetLoader.item?.pushOccupied ?? 0) + (batchRenameLoader.item?.pushOccupied ?? 0) + sidebar.pushOccupied
        panesPushTarget: (detailsPanelLoader.item?.pushTarget ?? 0) + (connectServerLoader.item?.pushTarget ?? 0)
            + (conflictSheetLoader.item?.pushTarget ?? 0) + (passwordSheetLoader.item?.pushTarget ?? 0) + (batchRenameLoader.item?.pushTarget ?? 0) + sidebar.pushTarget
        onPrefsLoadedChanged: if (prefsLoaded) root._applyInitialGeometry()
        onNavigationChanged: {
            gcTimer.restart();
            Qt.callLater(() => {
                if (!root.textFieldFocused && !store.activeRenameInput) {
                    const fv = panesHost.activeFolderView();
                    if (fv)
                        fv.forceActiveFocus();
                }
            });
        }
        onTabSwitched: gcTimer.restart()
        onDetailsVisibilityChanged: if (!store.detailsVisible) gcTimer.restart()
        onTypeToSearchRequested: ch => toolbar.focusSearchWithText(ch)

        onDragChipPrepared: (count, label, copyMode) => {
            dragChip.chipCount = count;
            dragChip.chipLabel = label;
            dragChip.chipCopy = copyMode;
            dragChipGrabTimer.restart();
        }

        onNativeDragRequested: (paths, label, sourcePaneId, copyMode, folderPaths) => {
            nativeDragProxy.execDrag(paths, label, sourcePaneId, copyMode, folderPaths);
        }
    }

    Component.onCompleted: {
        TransferService.windowFocused = root.active;
        FileManagerService.phoneShareWatch = root.active;
        FileManagerService.refreshPhoneShare();
        FileManagerService.loadRoots(null);
        deferredRcloneTimer.start();
    }

    Timer {
        id: deferredRcloneTimer
        interval: 350
        repeat: false
        running: false
        onTriggered: FileManagerService.loadRcloneRemotes(null)
    }

    // Reclaim destroyed Loader subtrees and textures promptly after page/tab switches.
    // Two-pass GC collects deleteLater QObjects first, then JS wrappers so jemalloc memtrim returns RAM to OS.
    Timer {
        id: gcTimer
        interval: 280
        repeat: false
        onTriggered: {
            gc();
            gcFollowupTimer.restart();
        }
    }

    Timer {
        id: gcFollowupTimer
        interval: 1200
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

        function openPath(path: string): void {
            open(path);
        }

        function openTab(path: string): void {
            const target = String(path ?? "").trim();
            store.newTab(target.length > 0 ? target : "home");
            root.raise();
            root.requestActivate();
        }

        function revealItem(path: string): void {
            const target = String(path ?? "").trim();
            if (target.length > 0)
                store.revealItem(target, false);
            root.raise();
            root.requestActivate();
        }

        function showProperties(path: string): void {
            const target = String(path ?? "").trim();
            if (target.length > 0)
                store.revealItem(target, true);
            root.raise();
            root.requestActivate();
        }

        function openWith(path: string): void {
            const target = String(path ?? "").trim();
            if (target.length > 0)
                store.openOpenWith({ path: target }, [target]);
            root.raise();
            root.requestActivate();
        }

        function quit(): void {
            store.captureOpenTabs();
            if (!root._isMaximizedOrFullscreen)
                store.saveWindowGeometry(Math.round(root.width), Math.round(root.height));
            store.savePrefs();
            TransferService.shutdown();
            GitService.shutdown();
            FileManagerService.releasePhoneGallery();
            Qt.quit();
        }

        function setWindowSize(w: int, h: int): void {
            if (w >= root.minimumWidth) root.width = Math.min(root.screenWidth, w);
            if (h >= root.minimumHeight) root.height = Math.min(root.screenHeight, h);
        }

        function screenshot(path: string): void {
            const out = String(path || "/tmp/fm-shot.png").trim();
            windowSurface.grabToImage(result => {
                result.saveToFile(out);
            });
        }

        function showOnboarding(): void {
            store.openOnboardingWelcome();
            root.raise();
            root.requestActivate();
        }

        function startTour(): void {
            store.startOnboardingTour();
            root.raise();
            root.requestActivate();
        }
    }

    // ── Global window shortcuts (full keyboard-driven workflow) ─────────
    Shortcut { sequence: "Ctrl+T"; onActivated: store.newTab("home") }
    Shortcut { sequence: "Ctrl+Shift+T"; onActivated: store.reopenClosedTab() }
    Shortcut { sequence: "Ctrl+W"; onActivated: store.closeTab(store.activeTabId) }
    Shortcut { sequence: "Ctrl+Tab"; onActivated: store.cycleTab(1) }
    Shortcut { sequence: "Ctrl+Shift+Tab"; onActivated: store.cycleTab(-1) }
    Shortcut { sequence: "Ctrl+Backtab"; onActivated: store.cycleTab(-1) }
    Shortcut { sequence: "Ctrl+PgDown"; onActivated: store.cycleTab(1) }
    Shortcut { sequence: "Ctrl+PgUp"; onActivated: store.cycleTab(-1) }
    Shortcut { sequence: "Alt+1"; onActivated: store.switchTabIndex(1) }
    Shortcut { sequence: "Alt+2"; onActivated: store.switchTabIndex(2) }
    Shortcut { sequence: "Alt+3"; onActivated: store.switchTabIndex(3) }
    Shortcut { sequence: "Alt+4"; onActivated: store.switchTabIndex(4) }
    Shortcut { sequence: "Alt+5"; onActivated: store.switchTabIndex(5) }
    Shortcut { sequence: "Alt+6"; onActivated: store.switchTabIndex(6) }
    Shortcut { sequence: "Alt+7"; onActivated: store.switchTabIndex(7) }
    Shortcut { sequence: "Alt+8"; onActivated: store.switchTabIndex(8) }
    Shortcut { sequence: "Alt+9"; onActivated: store.switchTabIndex(9) }

    Shortcut { sequence: "Ctrl+F"; onActivated: toolbar.focusSearch() }
    Shortcut { sequence: "Ctrl+L"; onActivated: toolbar.focusBreadcrumbEdit() }
    Shortcut { sequence: "Alt+Left"; onActivated: store.back() }
    Shortcut { sequence: "Alt+Right"; onActivated: store.forward() }
    Shortcut { sequence: "Alt+Up"; onActivated: store.up() }
    Shortcut { sequence: "Alt+Home"; onActivated: store.navigate("home") }
    Shortcut { sequence: "Ctrl+H"; onActivated: { store.showHidden = !store.showHidden; store.scheduleSave(); } }
    Shortcut { sequence: "Ctrl+B"; onActivated: store.toggleSidebar() }
    Shortcut { sequence: "Ctrl+I"; onActivated: store.toggleDetailsPanel() }
    Shortcut { sequence: "Alt+Return"; onActivated: store.toggleDetailsPanel() }
    Shortcut { sequence: "Ctrl+,"; onActivated: store.navigate("settings") }
    Shortcut { sequence: "F3"; onActivated: store.toggleSplit() }
    Shortcut { sequence: "F5"; onActivated: { const fv = panesHost.activeFolderView(); if (fv) fv.reload(true); } }
    Shortcut { sequence: "F6"; onActivated: store.toggleFocusOtherPane() }
    Shortcut {
        sequence: "F4"
        enabled: root.fileShortcutsEnabled
        onActivated: {
            const loc = store.currentLocation();
            const dir = (loc && loc.startsWith("/")) ? loc : (FileManagerService.homeDir || "/home");
            FileManagerService.openInTerminal(dir);
            store.showToast(Translation.tr("Opened terminal"), "terminal", "", null);
        }
    }
    Shortcut {
        sequence: "Ctrl+Shift+C"
        enabled: root.fileShortcutsEnabled
        onActivated: {
            const sel = store.activePane?.sel ?? [];
            const p = sel.length > 0 ? sel.join("\n") : store.currentLocation();
            if (p) {
                Quickshell.execDetached(["wl-copy", p]);
                store.showToast(Translation.tr("Path copied"), "content_copy", "", null);
            }
        }
    }
    Shortcut { sequence: "Ctrl+1"; enabled: root.fileShortcutsEnabled; onActivated: store.setPane({ view: "grid" }) }
    Shortcut { sequence: "Ctrl+2"; enabled: root.fileShortcutsEnabled; onActivated: store.setPane({ view: "list" }) }
    Shortcut { sequence: "Ctrl++"; enabled: root.fileShortcutsEnabled; onActivated: store.adjustTileSize(24) }
    Shortcut { sequence: "Ctrl+="; enabled: root.fileShortcutsEnabled; onActivated: store.adjustTileSize(24) }
    Shortcut { sequence: "Ctrl+-"; enabled: root.fileShortcutsEnabled; onActivated: store.adjustTileSize(-24) }
    Shortcut { sequence: "Ctrl+0"; enabled: root.fileShortcutsEnabled; onActivated: store.adjustTileSize(0) }

    // The clipboard and the selection, here and not only in the folder's own keys: those need the
    // folder to hold the focus, which a click on the toolbar, the sidebar or a menu takes away.
    // Two sequences of one Shortcut would be ambiguous with the folder's; these come first.
    component FileKey: Shortcut {
        id: fileKey
        signal used(view: var, sel: var)
        enabled: root.fileShortcutsEnabled && !store.batchRenameOpen && !store.openWithOpen && !contextMenu.compactOpen
        onActivated: {
            const view = panesHost.activeFolderView();
            if (view)
                fileKey.used(view, store.activePane?.sel ?? []);
        }
    }
    FileKey { sequence: "Ctrl+C"; onUsed: (view, sel) => store.setClip(sel, "copy") }
    FileKey { sequence: "Ctrl+X"; onUsed: (view, sel) => { if (!view.isTrash) store.setClip(sel, "cut"); } }
    FileKey { sequence: "Ctrl+V"; onUsed: view => { if (view.canWrite) view.pasteHere(""); } }
    FileKey { sequence: "Ctrl+A"; onUsed: view => view.selectAll() }
    FileKey { sequence: "Ctrl+Shift+N"; onUsed: view => { if (view.canWrite) view.createNewFolder(); } }

    // Reversible file operations. Gated while a text field owns focus.
    Shortcut {
        sequence: "Ctrl+Z"
        enabled: root.fileShortcutsEnabled
        onActivated: store.undo()
    }
    Shortcut {
        sequence: "Ctrl+R"
        enabled: root.fileShortcutsEnabled
        onActivated: {
            const fv = panesHost.activeFolderView();
            const sel = store.activePane?.sel ?? [];
            if (fv && fv.canWrite && sel.length === 1)
                store.setPane({ renaming: sel[0] });
        }
    }
    Shortcut {
        sequence: "Ctrl+D"
        enabled: root.fileShortcutsEnabled
        onActivated: {
            const fv = panesHost.activeFolderView();
            const sel = store.activePane?.sel ?? [];
            if (fv && sel.length > 0)
                fv.duplicateSelection(sel);
        }
    }
    Shortcut {
        sequence: "Ctrl+S"
        enabled: root.fileShortcutsEnabled
        onActivated: store.toggleSplit()
    }
    Shortcut {
        sequence: "Delete"
        enabled: root.fileShortcutsEnabled && !store.batchRenameOpen && !store.openWithOpen
        onActivated: {
            const fv = panesHost.activeFolderView();
            const sel = store.activePane?.sel ?? [];
            if (fv && fv.canWrite && !fv.isTrash && sel.length > 0)
                fv.trashSelection(sel);
        }
    }

    // Small-monitor readability boost: when ScreenFitScale zooms the app down on compact displays,
    // compensate the left rail and right details panel so their dense text and controls stay legible
    // alongside the larger center content, while letting the user tune both scales in Settings.
    readonly property real autoSidebarBoost: fitScale.autoScale < 0.999
        ? Math.min(1.22, 1.0 / Math.sqrt(Math.max(0.5, fitScale.autoScale)))
        : 1.0
    readonly property real effectiveSidebarScale: Math.max(0.75, Math.min(1.5, root.autoSidebarBoost * store.sidebarScale))

    ScreenFitScale {
        id: fitScale
        anchors.fill: parent
        screen: root.screen
        minimumScale: 0.78
        userScale: store.uiScale

        Item {
            id: windowSurface
            anchors.fill: parent
            focus: true

            // Window-level type-to-search / type-ahead fallback: ensures typing works immediately
            // even after clicking a sidebar destination, tab, or toolbar button.
            Keys.onPressed: event => {
                if (!root.fileShortcutsEnabled || store.batchRenameOpen || store.openWithOpen)
                    return;
                const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
                const alt = (event.modifiers & Qt.AltModifier) !== 0;
                const meta = (event.modifiers & Qt.MetaModifier) !== 0;
                if (alt || meta)
                    return;
                const fv = panesHost.activeFolderView();
                if (!fv)
                    return;
                const code = (event.text && event.text.length === 1) ? event.text.charCodeAt(0) : 0;
                if (ctrl || code <= 32 || code === 127) {
                    // Arrows, Enter, F2, Escape: for the folder, when what has the focus did not want them.
                    if (!fv.activeFocus)
                        fv.handleKey(event);
                    return;
                }
                if (store.searchOnType) {
                    toolbar.focusSearchWithText(event.text);
                } else {
                    fv._jumpTypeAhead(event.text);
                }
                event.accepted = true;
            }

            // Main M3E window frame matching App.tsx (Sidebar + TabBar/Toolbar/Panes/Details).
            RowLayout {
                anchors.fill: parent
                anchors.margins: FileManagerStyle.paneGap
                spacing: FileManagerStyle.paneGap
                enabled: !store.openWithOpen

                // ── Responsive Collapsible Sidebar (Clock-Style Rail) ───
                FileManagerSidebar {
                    id: sidebar
                    Layout.fillHeight: true
                    store: store
                    menuHost: contextMenu
                    dragSurface: windowSurface
                    sidebarScale: root.effectiveSidebarScale
                    forceCollapsed: windowSurface.width < 1100 && !store.sideEdit
                    onPasteRequested: panesHost.activeFolderView()?.pasteHere("")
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

                        onSearchAccepted: {
                            const fv = panesHost.activeFolderView();
                            if (fv) fv.openSearchResult(toolbar);
                        }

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
                        // Each side sheet carries its own gap (M3ESideSheetSlot).
                        spacing: 0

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

                        // Contextual Details Side Sheet (URL-loaded & async; 0 compile cost before first frame)
                        Loader {
                            id: detailsPanelLoader
                            asynchronous: true
                            Layout.fillHeight: true
                            readonly property bool wantOpen: root.fmStore.detailsVisible
                            // A sheet restored open at window start holds its width from the first frame;
                            // any later one is loaded at 0 and slides in.
                            property bool slideIn: false
                            Layout.preferredWidth: item ? item.Layout.preferredWidth : (wantOpen && !slideIn ? Math.round(FileManagerStyle.detailsWidthNormal * root.effectiveSidebarScale) : 0)
                            Layout.leftMargin: item ? item.Layout.leftMargin : (wantOpen && !slideIn ? FileManagerStyle.paneGap : 0)
                            // Not a binding on `item`: deactivating destroys the item, which re-ran
                            // such a binding while `active` was being written (a binding loop).
                            property bool sheetMounted: false
                            active: wantOpen || sheetMounted
                            visible: active
                            onActiveChanged: {
                                if (active) {
                                    setSource(Qt.resolvedUrl("./filemanager/details/DetailsPanel.qml"), {
                                        store: root.fmStore,
                                        slideIn: slideIn,
                                        sidebarScale: root.effectiveSidebarScale
                                    });
                                } else {
                                    source = "";
                                    // Saved prefs can close the sheet before its first load.
                                    slideIn = true;
                                }
                            }
                            onLoaded: {
                                slideIn = true;
                                sheetMounted = item.shouldMount;
                            }
                            Component.onCompleted: {
                                slideIn = !active;
                                if (active && !item)
                                    Qt.callLater(() => {
                                        if (detailsPanelLoader.active && !detailsPanelLoader.item)
                                            detailsPanelLoader.setSource(Qt.resolvedUrl("./filemanager/details/DetailsPanel.qml"), {
                                                store: root.fmStore,
                                                sidebarScale: root.effectiveSidebarScale
                                            });
                                    });
                            }
                            Binding {
                                target: detailsPanelLoader.item
                                property: "sidebarScale"
                                value: root.effectiveSidebarScale
                                when: detailsPanelLoader.item !== null
                            }
                            Connections {
                                target: detailsPanelLoader.item
                                function onTrashMutated() { sidebar.refreshTrashCount(); }
                                function onShouldMountChanged() { detailsPanelLoader.sheetMounted = detailsPanelLoader.item.shouldMount; }
                            }
                        }

                        // Connect to Server Side Sheet (URL-loaded on demand; 0 startup compile cost)
                        Loader {
                            id: connectServerLoader
                            Layout.fillHeight: true
                            readonly property bool wantOpen: !!root.fmStore.connectServerOpen
                            Layout.preferredWidth: item ? item.Layout.preferredWidth : 0
                            Layout.leftMargin: item ? item.Layout.leftMargin : 0
                            property bool sheetMounted: false
                            active: wantOpen || sheetMounted
                            visible: active
                            onActiveChanged: {
                                if (active) {
                                    setSource(Qt.resolvedUrl("./filemanager/chrome/ConnectServerSheet.qml"), { store: root.fmStore, slideIn: true });
                                } else {
                                    source = "";
                                }
                            }
                            onLoaded: sheetMounted = item.shouldMount
                            Connections {
                                target: connectServerLoader.item
                                function onShouldMountChanged() { connectServerLoader.sheetMounted = connectServerLoader.item.shouldMount; }
                            }
                        }

                        // File Conflict Resolution Side Sheet (URL-loaded on demand; 0 startup compile cost)
                        Loader {
                            id: conflictSheetLoader
                            Layout.fillHeight: true
                            readonly property bool wantOpen: TransferService.pendingConflict !== null
                            Layout.preferredWidth: item ? item.Layout.preferredWidth : 0
                            Layout.leftMargin: item ? item.Layout.leftMargin : 0
                            property bool sheetMounted: false
                            active: wantOpen || sheetMounted
                            visible: active
                            onActiveChanged: {
                                if (active) {
                                    setSource(Qt.resolvedUrl("./filemanager/chrome/ConflictSheet.qml"), { slideIn: true });
                                } else {
                                    source = "";
                                }
                            }
                            onLoaded: sheetMounted = item.shouldMount
                            Connections {
                                target: conflictSheetLoader.item
                                function onShouldMountChanged() { conflictSheetLoader.sheetMounted = conflictSheetLoader.item.shouldMount; }
                            }
                        }

                        // Archive Password Side Sheet (URL-loaded on demand; 0 startup compile cost)
                        Loader {
                            id: passwordSheetLoader
                            Layout.fillHeight: true
                            readonly property bool wantOpen: TransferService.pendingPassword !== null
                            Layout.preferredWidth: item ? item.Layout.preferredWidth : 0
                            Layout.leftMargin: item ? item.Layout.leftMargin : 0
                            property bool sheetMounted: false
                            active: wantOpen || sheetMounted
                            visible: active
                            onActiveChanged: {
                                if (active) {
                                    setSource(Qt.resolvedUrl("./filemanager/chrome/ArchivePasswordSheet.qml"), { slideIn: true });
                                } else {
                                    source = "";
                                }
                            }
                            onLoaded: sheetMounted = item.shouldMount
                            Connections {
                                target: passwordSheetLoader.item
                                function onShouldMountChanged() { passwordSheetLoader.sheetMounted = passwordSheetLoader.item.shouldMount; }
                            }
                        }

                        // Batch Rename Side Sheet (URL-loaded on demand; 0 startup compile cost)
                        Loader {
                            id: batchRenameLoader
                            Layout.fillHeight: true
                            readonly property bool wantOpen: !!(root.fmStore.batchRenameOpen && (root.fmStore.batchRenameItems?.length ?? 0) >= 2)
                            Layout.preferredWidth: item ? item.Layout.preferredWidth : 0
                            Layout.leftMargin: item ? item.Layout.leftMargin : 0
                            property bool sheetMounted: false
                            active: wantOpen || sheetMounted
                            visible: active
                            onActiveChanged: {
                                if (active) {
                                    setSource(Qt.resolvedUrl("./filemanager/views/BatchRenameSheet.qml"), { store: root.fmStore, slideIn: true });
                                } else {
                                    source = "";
                                }
                            }
                            onLoaded: sheetMounted = item.shouldMount
                            Connections {
                                target: batchRenameLoader.item
                                function onShouldMountChanged() { batchRenameLoader.sheetMounted = batchRenameLoader.item.shouldMount; }
                            }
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

                function execDrag(paths, label: string, sourcePaneId: string, copyMode: bool, folderPaths): void {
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
                    store.dragFolderPaths = Array.isArray(folderPaths) ? folderPaths.slice() : [];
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
                        store.dragFolderPaths = [];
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

            // Window-level overlays (URL-loaded on demand: 0 startup compile cost, 0 RAM when closed)
            Loader {
                id: onboardingLoader
                anchors.fill: parent
                z: 8500
                active: store.onboardingMode !== ""
                onActiveChanged: {
                    if (active) {
                        setSource(Qt.resolvedUrl("./filemanager/chrome/FileManagerOnboarding.qml"), {
                            store: root.fmStore,
                            sidebarTarget: sidebar,
                            contentTarget: panesHost
                        });
                    } else {
                        source = "";
                        gcTimer.restart();
                    }
                }
                Component.onCompleted: {
                    if (active && !item) {
                        setSource(Qt.resolvedUrl("./filemanager/chrome/FileManagerOnboarding.qml"), {
                            store: root.fmStore,
                            sidebarTarget: sidebar,
                            contentTarget: panesHost
                        });
                    }
                }
            }

            Loader {
                id: openWithLoader
                anchors.fill: parent
                z: 8600
                active: store.openWithOpen
                onActiveChanged: {
                    if (active) {
                        setSource(Qt.resolvedUrl("./filemanager/chrome/OpenWithDialog.qml"), {
                            store: root.fmStore
                        });
                    } else {
                        source = "";
                        gcTimer.restart();
                    }
                }
            }

            FileManagerMenuHost {
                id: contextMenu
            }

            M3ESnackbar {
                // Above the bar of actions of the selection, which sits in the same place.
                anchors.bottomMargin: (store.activeTab?.panes ?? []).some(p => (p.sel?.length ?? 0) > 0) ? 88 : 24
                Behavior on anchors.bottomMargin {
                    enabled: !FileManagerStyle.reducedMotion
                    animation: FileManagerStyle.motionDefault.numberAnimation.createObject(this)
                }
                toast: store.toast
                onDismissed: store.dismissToast()
            }

            // Mouse side buttons walk the focused pane's saved page history, exactly like
            // Alt+Left / Alt+Right. Only the side buttons are accepted, so left/right click,
            // wheel and marquee dragging still reach the views underneath. cursorShape is
            // explicitly undefined so this overlay never overrides the hover pointer of the
            // buttons and text fields below it.
            MouseArea {
                id: historyMouseButtons
                anchors.fill: parent
                z: 9999
                hoverEnabled: false
                cursorShape: undefined
                acceptedButtons: Qt.BackButton | Qt.ForwardButton | Qt.XButton1 | Qt.XButton2
                onPressed: mouse => {
                    if (mouse.button === Qt.BackButton || mouse.button === Qt.XButton1) {
                        store.back();
                        mouse.accepted = true;
                    } else if (mouse.button === Qt.ForwardButton || mouse.button === Qt.XButton2) {
                        store.forward();
                        mouse.accepted = true;
                    }
                }
            }
        }
    }
}
