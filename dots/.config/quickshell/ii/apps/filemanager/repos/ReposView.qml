pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."

/**
 * Host for Git Repositories Overview vs RepoPage + animated 400px RegisterSheet side sheet.
 * Matches Expressive File Manager's Repos.tsx:ReposView.
 */
Item {
    id: root

    required property var store
    required property var menuHost
    property int paneIndex: 0

    property bool sheetOpen: false

    readonly property var selectedRepo: {
        const sel = String(root.store?.repoSel ?? "");
        if (!sel) return null;
        return GitService.repoById(sel);
    }

    Component.onCompleted: {
        GitService.ensureLoaded(root.store?.trackedRepos ?? []);
    }

    Connections {
        target: root.store
        function onTrackedReposChanged() {
            GitService.refresh(root.store?.trackedRepos ?? []);
        }
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true

            Loader {
                id: overviewLoader
                anchors.fill: parent
                active: !root.selectedRepo
                sourceComponent: ReposOverview {
                    store: root.store
                    paneIndex: root.paneIndex
                    onOpenRegister: root.sheetOpen = true
                }
            }

            Loader {
                id: repoPageLoader
                anchors.fill: parent
                active: !!root.selectedRepo
                sourceComponent: RepoPage {
                    store: root.store
                    menuHost: root.menuHost
                    paneIndex: root.paneIndex
                    repo: root.selectedRepo
                }
            }
        }

        // Animated 400px push side sheet slot (URL-loaded on demand so RegisterSheet is never compiled until opened)
        M3ESideSheetSlot {
            Layout.fillHeight: true
            open: root.sheetOpen
            sheetWidth: 352
            layoutGap: 0

            Loader {
                id: registerSheetLoader
                anchors.fill: parent
                anchors.leftMargin: 12
                active: root.sheetOpen
                onActiveChanged: {
                    if (active)
                        setSource(Qt.resolvedUrl("RegisterSheet.qml"), { store: root.store });
                    else
                        source = "";
                }
                Connections {
                    target: registerSheetLoader.item
                    function onCloseRequested() { root.sheetOpen = false; }
                }
            }
        }
    }
}
