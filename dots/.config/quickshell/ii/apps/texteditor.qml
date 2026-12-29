//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

// ii Text Editor: standalone Markdown text editor running in its own `qs -p` process.
//   qs -p ~/.config/quickshell/ii/apps/texteditor.qml [ipc call texteditor open <path>]
// Single instance; closing returns 100% of RAM to the OS.

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.texteditor
import "calendar/dashboard/components"

ApplicationWindow {
    id: root

    readonly property real screenW: Screen.width || 1920
    readonly property real screenH: Screen.height || 1080
    readonly property int defaultW: Math.round(Math.min(1500, Math.max(900, 0.92 * screenW)) + 40)
    readonly property int defaultH: Math.round(Math.min(700, Math.max(460, 0.62 * screenH)) + 100)

    visible: true
    title: "ii Text Editor"
    width: sessionMgr.windowWidth > 0 ? Math.min(screenW, sessionMgr.windowWidth) : defaultW
    height: sessionMgr.windowHeight > 0 ? Math.min(screenH, sessionMgr.windowHeight) : defaultH
    minimumWidth: 560
    minimumHeight: 420
    color: TeStyle.colWindow

    property bool _quitting: false
    property int _quitWaitTicks: 0

    onWidthChanged: appStore.lastWindowWidth = Math.round(width)
    onHeightChanged: appStore.lastWindowHeight = Math.round(height)

    // Autosave on focus lost when configured (§11)
    onActiveChanged: {
        if (!root._quitting && !active && settingsMgr.autosave === "focusLost" && appStore.activeDoc
            && appStore.activeDoc.dirty && appStore.activeDoc.path.length > 0
            && !appStore.activeDoc.readOnly && !appStore.activeDoc.externalChange) {
            appStore.requestSave(appStore.activeDoc.docId);
        }
    }

    onClosing: close => {
        if (!root._quitting) {
            close.accepted = false;
            appStore.requestQuit();
        }
    }

    function _beginFinalQuit(): void {
        if (root._quitting)
            return;
        root._quitting = true;
        // Quit was confirmed. Finish pending writes with the window hidden.
        root.hide();
        root._quitWaitTicks = 0;
        quitWaitTimer.restart();
    }

    Timer {
        id: quitWaitTimer
        interval: 25
        repeat: true
        onTriggered: {
            root._quitWaitTicks++;
            const busy = settingsMgr.writing || sessionMgr.writing || recoveryMgr.writing;
            if ((!busy && root._quitWaitTicks >= 2) || root._quitWaitTicks >= 32) {
                quitWaitTimer.stop();
                Qt.quit();
            }
        }
    }

    // ── Single-instance IPC (§4.1) ──────────────────────────────────────
    IpcHandler {
        target: "texteditor"

        function open(path: string): void {
            const p = String(path ?? "").trim();
            if (p.length > 0)
                appStore.openPath(p);
            root.show();
            root.raise();
            root.requestActivate();
        }

        function openMany(pathsJson: string): void {
            try {
                const arr = JSON.parse(String(pathsJson ?? "[]"));
                if (Array.isArray(arr))
                    appStore.openPaths(arr);
            } catch (e) {
                console.warn("[texteditor IPC] invalid openMany JSON:", e);
            }
            root.show();
            root.raise();
            root.requestActivate();
        }

        function newDocument(): void {
            appStore.newDocument("");
            root.show();
            root.raise();
            root.requestActivate();
        }

        function quit(): void {
            if (!root.visible)
                root.show();
            root.raise();
            root.requestActivate();
            appStore.requestQuit();
        }
    }

    // ── State managers ──────────────────────────────────────────────────
    TeSettings {
        id: settingsMgr
        onReadyChanged: if (ready) root._bootstrapStartup()
    }
    TeSession {
        id: sessionMgr
        onSessionLoaded: root._bootstrapStartup()
    }
    TeRecovery {
        id: recoveryMgr
        onRecoveryScanned: items => {
            if (items && items.length > 0) {
                for (let i = 0; i < items.length; i++)
                    appStore.openRecoveredDocument(items[i]);
                appStore.showToast(Translation.tr("Recovered unsaved changes from previous session"));
            }
        }
    }
    TeSystemIntegration { id: integrationMgr }

    TeStore {
        id: appStore
        settings: settingsMgr
        session: sessionMgr
        recovery: recoveryMgr
        integration: integrationMgr

        onReadyToQuit: root._beginFinalQuit()
        onRequestOpenFilePicker: {
            portalPicker.pickFile(Translation.tr("Open file"), settingsMgr.defaultFolder, picked => {
                if (picked && picked.length > 0)
                    appStore.openPath(picked);
            });
        }
        onRequestOpenFolderPicker: callback => {
            portalPicker.pickFolder(Translation.tr("Choose folder"), settingsMgr.defaultFolder, picked => {
                if (typeof callback === "function")
                    callback(picked);
            });
        }
    }

    PortalPicker {
        id: portalPicker
    }

    property bool _bootstrapped: false
    function _bootstrapStartup(): void {
        if (root._bootstrapped || !settingsMgr.ready || !sessionMgr.ready)
            return;
        root._bootstrapped = true;

        const forceNew = String(Quickshell.env("II_TE_FORCE_NEW") ?? "") === "1";
        let initialPaths = [];
        try {
            const raw = String(Quickshell.env("II_TE_INITIAL_PATHS") ?? "[]");
            const parsed = JSON.parse(raw);
            if (Array.isArray(parsed))
                initialPaths = parsed;
        } catch (e) {
            console.warn("[texteditor] invalid II_TE_INITIAL_PATHS:", e);
        }

        appStore.restoreSession();
        if (initialPaths.length > 0)
            appStore.openPaths(initialPaths);
        else if (forceNew)
            appStore.newDocument("");
        else if (!appStore.documents.length)
            appStore.createEmptyTab();

        recoveryMgr.scanAndPurge();
    }

    // ── Global window shortcuts (§9) ────────────────────────────────────
    Shortcut { sequence: "Ctrl+N"; context: Qt.WindowShortcut; onActivated: appStore.newDocument("") }
    Shortcut { sequence: "Ctrl+O"; context: Qt.WindowShortcut; onActivated: appStore.requestOpenFilePicker() }
    Shortcut { sequence: "Ctrl+S"; context: Qt.WindowShortcut; onActivated: if (appStore.activeDoc) appStore.requestSave(appStore.activeDoc.docId) }
    Shortcut { sequence: "Ctrl+Shift+S"; context: Qt.WindowShortcut; onActivated: if (appStore.activeDoc) appStore.openSheet("saveAs", { docId: appStore.activeDoc.docId }) }
    Shortcut { sequence: "Ctrl+W"; context: Qt.WindowShortcut; onActivated: if (appStore.settingsTabActive) appStore.closeSettingsTab(); else if (appStore.activeDoc) appStore.closeTab(appStore.activeDoc.docId, false) }
    Shortcut { sequence: "Ctrl+Shift+T"; context: Qt.WindowShortcut; onActivated: appStore.reopenClosedTab() }
    Shortcut { sequence: "Ctrl+Tab"; context: Qt.WindowShortcut; onActivated: appStore.switchTabRelative(1) }
    Shortcut { sequence: "Ctrl+Shift+Tab"; context: Qt.WindowShortcut; onActivated: appStore.switchTabRelative(-1) }
    Shortcut { sequence: "Alt+1"; context: Qt.WindowShortcut; onActivated: appStore.switchTabByIndex(0) }
    Shortcut { sequence: "Alt+2"; context: Qt.WindowShortcut; onActivated: appStore.switchTabByIndex(1) }
    Shortcut { sequence: "Alt+3"; context: Qt.WindowShortcut; onActivated: appStore.switchTabByIndex(2) }
    Shortcut { sequence: "Alt+4"; context: Qt.WindowShortcut; onActivated: appStore.switchTabByIndex(3) }
    Shortcut { sequence: "Alt+5"; context: Qt.WindowShortcut; onActivated: appStore.switchTabByIndex(4) }
    Shortcut { sequence: "Alt+6"; context: Qt.WindowShortcut; onActivated: appStore.switchTabByIndex(5) }
    Shortcut { sequence: "Alt+7"; context: Qt.WindowShortcut; onActivated: appStore.switchTabByIndex(6) }
    Shortcut { sequence: "Alt+8"; context: Qt.WindowShortcut; onActivated: appStore.switchTabByIndex(7) }
    Shortcut { sequence: "Alt+9"; context: Qt.WindowShortcut; onActivated: appStore.switchTabByIndex(8) }
    Shortcut { sequence: "Ctrl+P"; context: Qt.WindowShortcut; onActivated: appStore.openGoTo("") }
    Shortcut { sequence: "Ctrl+G"; context: Qt.WindowShortcut; onActivated: appStore.openGoTo(":") }
    Shortcut { sequence: "Ctrl+F"; context: Qt.WindowShortcut; onActivated: appStore.openFind(false) }
    Shortcut { sequence: "Ctrl+H"; context: Qt.WindowShortcut; onActivated: appStore.openFind(true) }
    Shortcut { sequence: "Ctrl+1"; context: Qt.WindowShortcut; onActivated: if (appStore.activeDoc) appStore.setMode(appStore.activeDoc.docId, "write") }
    Shortcut { sequence: "Ctrl+2"; context: Qt.WindowShortcut; onActivated: if (appStore.activeDoc && toolbar.tierInfo.allowSplit) appStore.setMode(appStore.activeDoc.docId, "split") }
    Shortcut { sequence: "Ctrl+3"; context: Qt.WindowShortcut; onActivated: if (appStore.activeDoc) appStore.setMode(appStore.activeDoc.docId, "read") }
    Shortcut { sequence: "Ctrl+B"; context: Qt.WindowShortcut; onActivated: if (appStore.activeDoc) appStore.formatActionRequested(appStore.activeDoc.docId, "bold") }
    Shortcut { sequence: "Ctrl+I"; context: Qt.WindowShortcut; onActivated: if (appStore.activeDoc) appStore.formatActionRequested(appStore.activeDoc.docId, "italic") }
    Shortcut { sequence: "Ctrl+K"; context: Qt.WindowShortcut; onActivated: if (appStore.activeDoc) appStore.formatActionRequested(appStore.activeDoc.docId, "link") }
    Shortcut { sequence: "Ctrl+E"; context: Qt.WindowShortcut; onActivated: if (appStore.activeDoc) appStore.formatActionRequested(appStore.activeDoc.docId, "code") }
    Shortcut { sequence: "Ctrl+Shift+H"; context: Qt.WindowShortcut; onActivated: if (appStore.activeDoc) appStore.formatActionRequested(appStore.activeDoc.docId, "heading") }
    Shortcut { sequence: "Ctrl+Return"; context: Qt.WindowShortcut; onActivated: if (appStore.activeDoc) appStore.toggleTask(appStore.activeDoc.docId, appStore.activeDoc.line - 1) }
    Shortcut { sequence: "Ctrl+="; context: Qt.WindowShortcut; onActivated: settingsMgr.adjustFontSize(1) }
    Shortcut { sequence: "Ctrl++"; context: Qt.WindowShortcut; onActivated: settingsMgr.adjustFontSize(1) }
    Shortcut { sequence: "Ctrl+-"; context: Qt.WindowShortcut; onActivated: settingsMgr.adjustFontSize(-1) }
    Shortcut { sequence: "Ctrl+0"; context: Qt.WindowShortcut; onActivated: settingsMgr.resetFontSize() }
    Shortcut { sequence: "Ctrl+,"; context: Qt.WindowShortcut; onActivated: appStore.openSettingsTab() }
    Shortcut { sequence: "F11"; context: Qt.WindowShortcut; onActivated: appStore.toggleFocusMode() }
    Shortcut { sequence: "Escape"; context: Qt.WindowShortcut; onActivated: appStore.handleEscape() }

    // ── Main content wrapped in ScreenFitScale (§4.1) ───────────────────
    ScreenFitScale {
        id: fitScale
        anchors.fill: parent
        focus: true
        screen: root.screen

        Item {
            id: rootCanvas
            anchors.fill: parent

            // Drag & drop files anywhere on the window (§8.9)
            DropArea {
                anchors.fill: parent
                onDropped: drop => {
                    if (drop.hasUrls) {
                        const paths = [];
                        for (let i = 0; i < drop.urls.length; i++)
                            paths.push(String(drop.urls[i]));
                        appStore.openPaths(paths);
                    }
                }
            }

            // Focus mode top-edge hover reveal + always-accessible Exit Focus button (§8.11)
            property bool focusHoverToolbar: false

            Item {
                visible: appStore.focusMode
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: 16
                z: 55

                HoverHandler {
                    onHoveredChanged: {
                        if (hovered)
                            rootCanvas.focusHoverToolbar = true;
                    }
                }
            }

            // Floating Exit Focus pill in top-right while in Focus mode (hidden when toolbar is revealed)
            TeButton {
                id: exitFocusBtn
                visible: appStore.focusMode && !rootCanvas.focusHoverToolbar
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.margins: 16
                z: 65
                symbol: "fullscreen_exit"
                label: Translation.tr("Exit Focus")
                variant: "control"
                colBackground: TeStyle.colPopupSurface
                colBackgroundHover: TeStyle.colPopupControlHover
                opacity: hovered ? 1.0 : 0.72
                onClicked: appStore.focusMode = false

                Behavior on opacity {
                    enabled: !TeStyle.reducedMotion
                    NumberAnimation { duration: 150 }
                }
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: TeStyle.windowPadding
                spacing: 0

                // ── Top tab bar (hidden in Focus mode unless top-edge hover reveals it) ──
                TeTabBar {
                    id: tabBar
                    store: appStore
                    Layout.fillWidth: true
                    visible: !appStore.focusMode || rootCanvas.focusHoverToolbar
                    onCloseWindowRequested: appStore.requestQuit()
                }

                // ── Settings Page (on-demand Loader, §6.2.3) ────────────
                Loader {
                    id: settingsLoader
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    active: appStore.settingsTabActive
                    visible: active
                    asynchronous: true
                    sourceComponent: TeSettingsPage {
                        store: appStore
                    }
                }

                // ── Editor Workspace ────────────────────────────────────
                ColumnLayout {
                    visible: !appStore.settingsTabActive
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: TeStyle.paneGap

                    // Toolbar (shown normally, or revealed on top-edge hover in Focus mode)
                    TeToolbar {
                        id: toolbar
                        store: appStore
                        Layout.fillWidth: true
                        firstTabActive: tabBar.firstTabActive
                        canUndo: editorHost.canUndo
                        canRedo: editorHost.canRedo
                        visible: !appStore.focusMode || rootCanvas.focusHoverToolbar
                        onUndoRequested: editorHost.undo()
                        onRedoRequested: editorHost.redo()

                        HoverHandler {
                            enabled: appStore.focusMode
                            onHoveredChanged: {
                                if (!hovered)
                                    rootCanvas.focusHoverToolbar = false;
                            }
                        }
                    }

                    // Find & Replace bar (on-demand Loader)
                    Loader {
                        id: findBarLoader
                        Layout.fillWidth: true
                        active: appStore.findOpen && !appStore.focusMode
                        visible: active
                        sourceComponent: TeFindBar {
                            store: appStore
                        }
                    }

                    // Document banner (conflict / deleted / error / warning)
                    TeBanner {
                        store: appStore
                        Layout.fillWidth: true
                        visible: !appStore.focusMode && appStore.activeDoc !== null && appStore.activeDoc.bannerKind.length > 0
                    }

                    // Content row: Editor / Preview + Right Side Sheet
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: TeStyle.paneGap

                        // Empty tab state (on-demand Loader, §6.2.3)
                        Loader {
                            id: emptyLoader
                            focus: active
                            onLoaded: if (active) item.forceActiveFocus()
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            active: Boolean(appStore.activeDoc && appStore.activeDoc.isEmptyTab)
                            visible: active
                            asynchronous: true
                            sourceComponent: TeEmptyState {
                                store: appStore
                            }
                        }

                        // Source + Preview panes
                        RowLayout {
                            visible: Boolean(appStore.activeDoc && !appStore.activeDoc.isEmptyTab)
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: TeStyle.paneGap

                            readonly property string effMode: toolbar.effectiveMode
                            readonly property bool showSource: effMode === "write" || effMode === "split"
                            readonly property bool showPreview: effMode === "split" || effMode === "read"

                            // Source editor pane
                            Rectangle {
                                visible: parent.showSource
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: TeStyle.radiusPane
                                color: TeStyle.colPane
                                clip: true

                                TeEditorHost {
                                    id: editorHost
                                    anchors.fill: parent
                                    store: appStore
                                    onActiveScrollLineChanged: line0 => {
                                        if (previewPane.visible)
                                            previewPane.scrollToSourceLine0(line0);
                                    }
                                }

                                // Status pill centered at bottom of source pane
                                TeStatusPill {
                                    store: appStore
                                    typingActive: editorHost.typingActive
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    anchors.bottom: parent.bottom
                                    anchors.bottomMargin: 12
                                    visible: parent.visible && shouldShow
                                }
                            }

                            // Preview pane
                            Rectangle {
                                id: previewCard
                                visible: parent.showPreview
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: TeStyle.radiusPane
                                color: TeStyle.colPane
                                clip: true

                                TePreview {
                                    id: previewPane
                                    anchors.fill: parent
                                    store: appStore
                                    onPreviewScrolledToLine0: line0 => {
                                        if (editorHost.visible)
                                            editorHost.scrollActiveToLine0(line0);
                                    }
                                }

                                // Status pill centered at bottom of preview in Read mode
                                TeStatusPill {
                                    store: appStore
                                    typingActive: false
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    anchors.bottom: parent.bottom
                                    anchors.bottomMargin: 12
                                    visible: !parent.parent.showSource && shouldShow
                                }
                            }
                        }

                        // Right side sheet slot (pushes panes, §8.7)
                        TeSheetHost {
                            store: appStore
                            hostWindowWidth: rootCanvas.width
                            Layout.fillHeight: true
                        }
                    }
                }
            }

            // ── In-window overlays (Loaders, 0 RAM when closed) ─────────
            Loader {
                id: goToLoader
                anchors.fill: parent
                z: 40
                active: appStore.goToOpen
                asynchronous: true
                sourceComponent: TeGoTo {
                    store: appStore
                    anchorX: toolbar.pathPillX
                }
            }

            Loader {
                id: moreMenuLoader
                anchors.fill: parent
                z: 45
                active: appStore.moreMenuOpen || appStore.saveMenuOpen
                asynchronous: true
                sourceComponent: TeMoreMenu {
                    store: appStore
                    menuKind: appStore.saveMenuOpen ? "save" : "more"
                    tierInfo: toolbar.tierInfo
                    onDismissed: {
                        appStore.moreMenuOpen = false;
                        appStore.saveMenuOpen = false;
                    }
                }
            }

            // Subtle transient toast pill
            Rectangle {
                visible: appStore.toastMessage.length > 0
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 62
                z: 60
                implicitHeight: 38
                implicitWidth: toastTxt.implicitWidth + 28
                radius: TeStyle.pill(height)
                color: TeStyle.colPrimary

                StyledText {
                    id: toastTxt
                    anchors.centerIn: parent
                    text: appStore.toastMessage
                    font.family: TeStyle.fontMain
                    font.pixelSize: TeStyle.sizeCaptionBold
                    font.weight: Font.DemiBold
                    color: TeStyle.colOnPrimary
                }
            }
        }
    }
}
