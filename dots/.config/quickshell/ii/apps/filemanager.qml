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

    ScreenFitScale {
        anchors.fill: parent
        screen: root.screen

        // Phase 0 M3E window frame matching App.tsx (Sidebar + TabBar/Toolbar/Panes/Details slots).
        RowLayout {
            anchors.fill: parent
            anchors.margins: FileManagerStyle.paneGap
            spacing: FileManagerStyle.paneGap

            // ── Sidebar slot (implemented in Phase 2) ───────────────────
            Rectangle {
                id: sidebarSlot
                Layout.fillHeight: true
                Layout.preferredWidth: store.railCollapsed
                    ? FileManagerStyle.railWidthCollapsed
                    : FileManagerStyle.railWidthExpanded
                radius: FileManagerStyle.radiusPane
                color: FileManagerStyle.colSurfaceLow

                Behavior on Layout.preferredWidth {
                    enabled: !FileManagerStyle.reducedMotion
                    animation: FileManagerStyle.motionDefault.numberAnimation.createObject(this)
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 12

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        MaterialShapeWrappedMaterialSymbol {
                            visible: !store.railCollapsed
                            shape: MaterialShape.Shape.Cookie9Sided
                            text: "folder_open"
                            iconSize: 22
                            padding: 11
                            color: FileManagerStyle.colPrimary
                            colSymbol: FileManagerStyle.colOnPrimary
                        }

                        ColumnLayout {
                            visible: !store.railCollapsed
                            Layout.fillWidth: true
                            spacing: 2

                            StyledText {
                                text: Translation.tr("Files")
                                font.family: FileManagerStyle.fontTitle
                                font.pixelSize: 22
                                font.variableAxes: FileManagerStyle.axesDisplay
                                color: FileManagerStyle.colOnSurface
                            }
                            StyledText {
                                text: store.homePath
                                elide: Text.ElideMiddle
                                Layout.fillWidth: true
                                font.pixelSize: 11
                                font.variableAxes: FileManagerStyle.axesCondensed
                                color: FileManagerStyle.colSubtext
                            }
                        }

                        RippleButton {
                            Layout.alignment: store.railCollapsed ? Qt.AlignHCenter : Qt.AlignVCenter
                            implicitWidth: 38
                            implicitHeight: 38
                            buttonRadius: FileManagerStyle.pill(38)
                            colBackground: "transparent"
                            colBackgroundHover: FileManagerStyle.colLayer2Hover
                            onClicked: store.setRail(!store.railCollapsed)

                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: store.railCollapsed ? "left_panel_open" : "left_panel_close"
                                iconSize: 20
                                color: FileManagerStyle.colOnSurfaceVariant
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }
                }
            }

            // ── Main content column ─────────────────────────────────────
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: FileManagerStyle.paneGap

                // Top chrome slot (TabBar + Toolbar implemented in Phase 3)
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 64
                    radius: FileManagerStyle.radiusToolbar
                    color: FileManagerStyle.colSurfaceLow

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 16
                        anchors.rightMargin: 12
                        spacing: 12

                        MaterialSymbol {
                            text: store.locationIcon(store.currentLocation)
                            iconSize: 20
                            fill: 1
                            color: FileManagerStyle.colPrimary
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: store.locationLabel(store.currentLocation)
                            elide: Text.ElideMiddle
                            font.pixelSize: 15
                            font.variableAxes: FileManagerStyle.axesRound
                            color: FileManagerStyle.colOnSurface
                        }

                        RippleButton {
                            implicitWidth: 40
                            implicitHeight: 40
                            buttonRadius: store.detailsVisible ? 12 : 20
                            toggled: store.detailsVisible
                            colBackground: "transparent"
                            colBackgroundHover: FileManagerStyle.colLayer2Hover
                            colBackgroundToggled: FileManagerStyle.colSecondaryContainer
                            onClicked: store.setDetails(store.detailsVisible ? "off" : "pinned")

                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: "side_navigation"
                                rotation: 180
                                iconSize: 20
                                color: store.detailsVisible
                                    ? FileManagerStyle.colOnSecondaryContainer
                                    : FileManagerStyle.colOnSurfaceVariant
                            }
                        }

                        RippleButton {
                            implicitWidth: 40
                            implicitHeight: 40
                            buttonRadius: 20
                            colBackground: FileManagerStyle.colLayer2
                            colBackgroundHover: FileManagerStyle.colRoseContainer
                            onClicked: Qt.quit()

                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: "close"
                                iconSize: 20
                                color: FileManagerStyle.colOnSurface
                            }
                        }
                    }
                }

                // Panes + Details row
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: FileManagerStyle.paneGap

                    // Panes host slot (FolderView / Home / Repos implemented in Phases 4–9)
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: FileManagerStyle.radiusPane
                        color: FileManagerStyle.colSurfaceLow

                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: 14

                            MaterialShapeWrappedMaterialSymbol {
                                Layout.alignment: Qt.AlignHCenter
                                shape: MaterialShape.Shape.Flower
                                text: "folder_open"
                                iconSize: 44
                                padding: 24
                                color: FileManagerStyle.colPrimaryContainer
                                colSymbol: FileManagerStyle.colOnPrimaryContainer
                            }

                            StyledText {
                                Layout.alignment: Qt.AlignHCenter
                                text: Translation.tr("File Manager")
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
                                        text: store.locationLabel(store.currentLocation)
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
    }
}
