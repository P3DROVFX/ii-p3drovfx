pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."
import "../FileManagerFormat.js" as Fmt

/**
 * Push-layout contextual Details Side Sheet matching Details.tsx:DetailsPanel.
 *
 * Uses M3ESideSheetSlot + a lazy Loader so hidden details consume 0 RAM and
 * trigger gc() when closed. Supports all 8 contextual modes + wide image preview.
 */
M3ESideSheetSlot {
    id: root

    required property var store

    signal trashMutated()

    property bool wide: false

    readonly property string loc: root.store?.currentLocation ?? "home"
    readonly property var selPaths: root.store?.activePane?.sel ?? []
    readonly property var activeItems: root.store?.activeItems ?? []

    readonly property var selectedObjects: {
        const paths = root.selPaths ?? [];
        if (paths.length === 0)
            return [];
        const list = root.activeItems ?? [];
        const map = {};
        for (let i = 0; i < list.length; i++)
            map[list[i].path] = list[i];
        const out = [];
        for (let i = 0; i < paths.length; i++) {
            if (map[paths[i]])
                out.push(map[paths[i]]);
        }
        return out;
    }

    readonly property var singleItem: root.selectedObjects.length === 1 ? root.selectedObjects[0] : null
    readonly property bool canEnlarge: !!(root.singleItem && !(root.singleItem.isDir || root.singleItem.kind === "folder") && (root.singleItem.kind === "image" || root.singleItem.kind === "video"))

    readonly property var currentDiskRoot: {
        if (root.selectedObjects.length > 0)
            return null;
        const list = FileManagerService.roots ?? [];
        const target = root.loc === "spacelens"
            ? (String(root.store?.lensRoot ?? "") || "/")
            : root.loc;
        for (let i = 0; i < list.length; i++) {
            if (list[i].mount === target)
                return list[i];
        }
        return (root.loc === "spacelens" && list.length > 0) ? list[0] : null;
    }

    readonly property string contextMode: {
        if (root.loc === "workspaces") return "workspaces";
        if (root.loc === "rules") return "rules";
        if (root.loc === "games") return "games";
        if (root.singleItem) return "item";
        if (root.selectedObjects.length > 1) return "multi";
        if (root.currentDiskRoot) return "disk";
        if (root.loc === "repos") return "repos";
        if (root.loc === "home") return "home";
        return "folder"; // handles folder, recent, starred, trash
    }

    readonly property string contextLabel: {
        if (root.singleItem) {
            const isDir = !!(root.singleItem.isDir || root.singleItem.kind === "folder");
            return isDir ? Translation.tr("Folder") : Translation.tr(Fmt.kindInfo(root.singleItem.kind).label);
        }
        if (root.selectedObjects.length > 1) return Translation.tr("Selection");
        if (root.currentDiskRoot) return Translation.tr("Drive");
        if (root.loc === "repos") return root.store?.repoSel ? Translation.tr("Repository") : Translation.tr("Git overview");
        if (root.loc === "home") return Translation.tr("Overview");
        if (root.store?.isVirtual(root.loc)) return Translation.tr(root.store.locationLabel(root.loc));
        return Translation.tr("This folder");
    }

    readonly property string contextKey: {
        if (root.singleItem) return "item:" + String(root.singleItem.path ?? "");
        if (root.selectedObjects.length > 1) return "multi:" + root.selectedObjects.length;
        return root.contextMode + ":" + root.loc + ":" + String(root.store?.repoSel ?? "");
    }

    onCanEnlargeChanged: if (!canEnlarge && wide) wide = false

    open: root.store?.detailsVisible ?? false
    sheetWidth: (root.wide && root.canEnlarge) ? FileManagerStyle.detailsWidthWide : FileManagerStyle.detailsWidthNormal
    layoutGap: FileManagerStyle.paneGap

    Loader {
        id: panelLoader
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: parent.right
        width: root.sheetWidth
        active: root.shouldMount

        sourceComponent: Rectangle {
            radius: FileManagerStyle.radiusPane
            color: FileManagerStyle.colSurfaceHigh
            clip: true

            // Mask all 4 rounded corners over scrolled body content (0 FBO overhead)
            CornerCutouts {
                anchors.fill: parent
                radius: FileManagerStyle.radiusPane
                color: FileManagerStyle.colSurface
                z: 50
            }

            ColumnLayout {
                anchors.fill: parent
                spacing: 0

                // ── Header (64px) ───────────────────────────────────────
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 64
                    Layout.minimumHeight: 64

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 20
                        anchors.rightMargin: 12
                        spacing: 4

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            spacing: 1

                            StyledText {
                                text: Translation.tr("DETAILS")
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                font.variableAxes: FileManagerStyle.axesCaption
                                color: FileManagerStyle.colOnSurfaceVariant
                            }

                            StyledText {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: root.contextLabel
                                font.pixelSize: 16
                                font.weight: Font.Bold
                                font.variableAxes: FileManagerStyle.axesRound
                                color: FileManagerStyle.colOnSurface
                            }
                        }

                        // Enlarge / Shrink preview toggle (images/videos)
                        RippleButton {
                            visible: root.canEnlarge
                            Layout.alignment: Qt.AlignVCenter
                            implicitWidth: 38
                            implicitHeight: 38
                            buttonRadius: 19
                            padding: 0
                            colBackground: "transparent"
                            colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.08)
                            onClicked: root.wide = !root.wide

                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: root.wide ? "close_fullscreen" : "open_in_full"
                                iconSize: 20
                                color: FileManagerStyle.colOnSurfaceVariant
                            }
                            StyledToolTip { text: root.wide ? Translation.tr("Shrink preview") : Translation.tr("Enlarge preview") }
                        }

                        // Pin / Auto toggle
                        RippleButton {
                            Layout.alignment: Qt.AlignVCenter
                            implicitWidth: 38
                            implicitHeight: 38
                            buttonRadius: 19
                            padding: 0
                            toggled: root.store?.detailsMode === "pinned"
                            colBackground: "transparent"
                            colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.08)
                            colBackgroundToggled: FileManagerStyle.colSecondaryContainer
                            onClicked: root.store.setDetails(root.store.detailsMode === "pinned" ? "auto" : "pinned")

                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: "push_pin"
                                iconSize: 19
                                fill: root.store?.detailsMode === "pinned" ? 1 : 0
                                color: root.store?.detailsMode === "pinned" ? FileManagerStyle.colOnSecondaryContainer : FileManagerStyle.colOnSurfaceVariant
                            }
                            StyledToolTip {
                                text: root.store?.detailsMode === "pinned"
                                    ? Translation.tr("Unpin (show only on selection)")
                                    : Translation.tr("Pin panel")
                            }
                        }

                        // Close details
                        RippleButton {
                            Layout.alignment: Qt.AlignVCenter
                            implicitWidth: 38
                            implicitHeight: 38
                            buttonRadius: 19
                            padding: 0
                            colBackground: "transparent"
                            colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.08)
                            onClicked: root.store.setDetails("off")

                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: "close"
                                iconSize: 20
                                color: FileManagerStyle.colOnSurfaceVariant
                            }
                            StyledToolTip { text: Translation.tr("Hide details") }
                        }
                    }
                }

                // ── Scrollable Contextual Body (with rounded top/bottom viewport mask) ─
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true

                    CornerCutouts {
                        anchors.fill: parent
                        radius: FileManagerStyle.radiusPane
                        color: FileManagerStyle.colSurfaceHigh
                        z: 50
                    }

                    Flickable {
                        id: detailsFlick
                        anchors.fill: parent
                        contentWidth: width
                        contentHeight: bodyHost.implicitHeight + 24
                        boundsBehavior: Flickable.StopAtBounds
                        clip: true

                        TouchpadScrollHandler {
                            flickable: detailsFlick
                        }

                        ScrollBar.vertical: StyledScrollBar {}

                        Item {
                            id: bodyHost
                            x: 16
                            width: Math.max(0, detailsFlick.width - 32)
                            implicitHeight: activeViewLoader.item ? activeViewLoader.item.implicitHeight : 0

                        property real shiftY: 0
                        transform: Translate { y: bodyHost.shiftY }

                        ParallelAnimation {
                            id: detailsSwapAnim
                            NumberAnimation {
                                target: bodyHost
                                property: "opacity"
                                from: 0.35
                                to: 1.0
                                duration: 200
                                easing.type: Easing.OutCubic
                            }
                            NumberAnimation {
                                target: bodyHost
                                property: "shiftY"
                                from: 10
                                to: 0
                                duration: 260
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: Appearance.animationCurves.emphasizedDecel
                            }
                        }

                        Connections {
                            target: root
                            function onContextKeyChanged() {
                                detailsFlick.contentY = 0;
                                if (FileManagerStyle.reducedMotion) {
                                    bodyHost.opacity = 1.0;
                                    bodyHost.shiftY = 0;
                                    return;
                                }
                                detailsSwapAnim.restart();
                            }
                        }

                        Loader {
                            id: activeViewLoader
                            width: parent.width
                            sourceComponent: {
                                if (root.contextMode === "workspaces" || root.contextMode === "rules" || root.contextMode === "games") return compHub;
                                if (root.contextMode === "item") return compItem;
                                if (root.contextMode === "multi") return compMulti;
                                if (root.contextMode === "disk") return compDisk;
                                if (root.contextMode === "home") return compHome;
                                if (root.contextMode === "repos") return compRepo;
                                return compFolder;
                            }
                        }
                    }
                }
            }
        }
    }
    }

    Component {
        id: compItem
        ItemDetails {
            store: root.store
            item: root.singleItem
            wide: root.wide
            inTrash: root.loc === "trash"
            onToggleWide: root.wide = !root.wide
            onTrashMutated: root.trashMutated()
        }
    }

    Component {
        id: compMulti
        MultiDetails {
            store: root.store
            items: root.selectedObjects
        }
    }

    Component {
        id: compDisk
        DiskDetails {
            store: root.store
            diskRoot: root.currentDiskRoot
        }
    }

    Component {
        id: compFolder
        FolderCollectionDetails {
            store: root.store
            loc: root.loc
            items: root.activeItems
            onTrashMutated: root.trashMutated()
        }
    }

    Component {
        id: compHome
        HomeDetails {
            store: root.store
        }
    }

    Component {
        id: compRepo
        RepoDetails {
            store: root.store
        }
    }

    Component {
        id: compHub
        HubDetails {
            store: root.store
            hubKind: root.contextMode
        }
    }
}
