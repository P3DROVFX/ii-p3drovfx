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

ApplicationWindow {
    id: root

    visible: true
    width: Math.min(1600, Math.round((Screen.width || 1920) * 0.88))
    height: Math.min(900, Math.round((Screen.height || 1080) * 0.84))
    minimumWidth: 880
    minimumHeight: 560
    title: "File Manager"
    color: FileManagerStyle.colSurface

    onClosing: Qt.quit()

    readonly property alias fmStore: store

    FileManagerStore {
        id: store
        onNavigationChanged: gcTimer.restart()
        onTabSwitched: gcTimer.restart()
        onDetailsVisibilityChanged: if (!store.detailsVisible) gcTimer.restart()
    }

    Component.onCompleted: FileManagerService.loadRoots(null)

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
                            if (folderLoader.item)
                                folderLoader.item.createNewFolder();
                        }

                        onCreateFileRequested: name => {
                            if (folderLoader.item)
                                folderLoader.item.createNewFile(name);
                        }

                        onCopyRequested: cut => {
                            const sel = store.activePane?.sel ?? [];
                            if (sel.length > 0)
                                store.setClip(sel, cut ? "cut" : "copy");
                        }

                        onRenameRequested: {
                            const sel = store.activePane?.sel ?? [];
                            if (sel.length === 1)
                                store.setPane({ renaming: sel[0] });
                        }

                        onTrashRequested: {
                            if (folderLoader.item)
                                folderLoader.item.trashSelection(store.activePane?.sel ?? []);
                        }

                        onSelectAllRequested: {
                            if (folderLoader.item)
                                folderLoader.item.selectAll();
                        }

                        onInvertSelectionRequested: {
                            if (folderLoader.item)
                                folderLoader.item.invertSelection();
                        }
                    }

                    // Panes + Details row
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.topMargin: FileManagerStyle.paneGap
                        spacing: FileManagerStyle.paneGap

                        // Panes host (unloads FolderView when viewing Home or Repos -> minimal RAM)
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: FileManagerStyle.radiusPane
                            color: FileManagerStyle.colSurfaceLow
                            clip: true

                            readonly property bool isFolderPage: store.currentLocation !== "home" && store.currentLocation !== "repos"

                            Loader {
                                id: folderLoader
                                anchors.fill: parent
                                active: parent.isFolderPage
                                sourceComponent: FolderView {
                                    store: root.fmStore
                                    menuHost: contextMenu
                                    paneIndex: root.fmStore.activeTab?.active ?? 0
                                    split: root.fmStore.splitActive
                                    onTrashMutated: sidebar.refreshTrashCount()
                                }
                            }

                            // Placeholder for Home / Repos (implemented in Phases 8 & 9)
                            ColumnLayout {
                                visible: !parent.isFolderPage
                                anchors.centerIn: parent
                                spacing: 14

                                MaterialShapeWrappedMaterialSymbol {
                                    Layout.alignment: Qt.AlignHCenter
                                    shape: MaterialShape.Shape.Flower
                                    text: store.locationIcon(store.currentLocation)
                                    iconSize: 44
                                    padding: 24
                                    color: FileManagerStyle.colPrimaryContainer
                                    colSymbol: FileManagerStyle.colOnPrimaryContainer
                                }

                                StyledText {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: Translation.tr(store.locationLabel(store.currentLocation))
                                    font.family: FileManagerStyle.fontTitle
                                    font.pixelSize: 32
                                    font.variableAxes: FileManagerStyle.axesDisplay
                                    color: FileManagerStyle.colOnSurface
                                }

                                StyledText {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: store.currentLocation
                                    font.pixelSize: 13
                                    font.variableAxes: FileManagerStyle.axesCondensed
                                    color: FileManagerStyle.colSubtext
                                }
                            }
                        }

                        // Details side sheet slot (lazily loaded; 0 RAM when hidden)
                        Item {
                            Layout.fillHeight: true
                            Layout.preferredWidth: store.detailsVisible ? FileManagerStyle.detailsWidthNormal : 0
                            clip: true

                            Behavior on Layout.preferredWidth {
                                enabled: !FileManagerStyle.reducedMotion
                                animation: FileManagerStyle.motionDefault.numberAnimation.createObject(this)
                            }

                            Loader {
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                anchors.right: parent.right
                                width: FileManagerStyle.detailsWidthNormal
                                active: store.detailsVisible || parent.width > 1
                                sourceComponent: Rectangle {
                                    radius: FileManagerStyle.radiusPane
                                    color: FileManagerStyle.colSurfaceHigh

                                    ColumnLayout {
                                        anchors.fill: parent
                                        anchors.margins: 18
                                        spacing: 8

                                        StyledText {
                                            text: Translation.tr("DETAILS")
                                            font.pixelSize: 11
                                            font.variableAxes: FileManagerStyle.axesCaption
                                            color: FileManagerStyle.colOnSurfaceVariant
                                        }

                                        StyledText {
                                            text: Translation.tr(store.locationLabel(store.currentLocation))
                                            font.pixelSize: 16
                                            font.variableAxes: FileManagerStyle.axesRound
                                            color: FileManagerStyle.colOnSurface
                                        }

                                        Item { Layout.fillHeight: true }
                                    }
                                }
                            }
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
