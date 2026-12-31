pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell.Widgets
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
    property real sidebarScale: 1.0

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
        // A folder's space page shows the drive that holds the folder.
        if (root.loc.startsWith("space:")) {
            const path = root.loc.slice(6);
            let best = null;
            for (let i = 0; i < list.length; i++) {
                const m = String(list[i]?.mount ?? "");
                const under = m === "/" || path === m || path.startsWith(m + "/");
                if (m.length > 0 && under && (!best || m.length > String(best.mount).length))
                    best = list[i];
            }
            return best;
        }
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
    sheetWidth: Math.round(((root.wide && root.canEnlarge) ? FileManagerStyle.detailsWidthWide : FileManagerStyle.detailsWidthNormal) * Math.max(0.5, root.sidebarScale))
    layoutGap: FileManagerStyle.paneGap

    Loader {
        id: panelLoader
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: parent.right
        width: root.sheetWidth
        active: root.shouldMount

        sourceComponent: Item {
            id: detailsLoaderRoot

            Item {
                id: detailsScaleHost
                readonly property real s: Math.max(0.5, root.sidebarScale)
                width: detailsLoaderRoot.width / s
                height: detailsLoaderRoot.height / s
                scale: s
                transformOrigin: Item.TopLeft

                ClippingRectangle {
                    id: sheetCard
                    anchors.fill: parent
                    radius: FileManagerStyle.radiusPane
                    color: FileManagerStyle.colSurfaceLow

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

                // ── Scrollable Contextual Body (with rounded top/bottom viewport clipping) ─
                ClippingRectangle {
                    id: detailsBodyWrap
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: FileManagerStyle.radiusPane
                    color: "transparent"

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
                            property string _loadedMode: ""
                            property string _activeMode: ""
                            onLoaded: _activeMode = _loadedMode

                            function syncView(): void {
                                const m = root.contextMode;
                                const key = (m === "workspaces" || m === "rules" || m === "games") ? "hub" : m;
                                if (key === _loadedMode && item !== null)
                                    return;
                                _activeMode = "";
                                _loadedMode = key;
                                if (key === "hub") {
                                    setSource(Qt.resolvedUrl("HubDetails.qml"), {
                                        store: root.store,
                                        hubKind: m
                                    });
                                } else if (key === "item") {
                                    setSource(Qt.resolvedUrl("ItemDetails.qml"), {
                                        store: root.store,
                                        item: root.singleItem,
                                        wide: root.wide,
                                        inTrash: root.loc === "trash"
                                    });
                                } else if (key === "multi") {
                                    setSource(Qt.resolvedUrl("MultiDetails.qml"), {
                                        store: root.store,
                                        items: root.selectedObjects
                                    });
                                } else if (key === "disk") {
                                    setSource(Qt.resolvedUrl("DiskDetails.qml"), {
                                        store: root.store,
                                        diskRoot: root.currentDiskRoot
                                    });
                                } else if (key === "home") {
                                    setSource(Qt.resolvedUrl("HomeDetails.qml"), {
                                        store: root.store
                                    });
                                } else if (key === "repos") {
                                    setSource(Qt.resolvedUrl("RepoDetails.qml"), {
                                        store: root.store
                                    });
                                } else {
                                    setSource(Qt.resolvedUrl("FolderCollectionDetails.qml"), {
                                        store: root.store,
                                        loc: root.loc,
                                        items: root.activeItems
                                    });
                                }
                            }

                            Component.onCompleted: syncView()
                            Connections {
                                target: root
                                function onContextModeChanged() { activeViewLoader.syncView(); }
                            }
                        }

                        Binding {
                            target: activeViewLoader.item
                            property: "hubKind"
                            value: root.contextMode
                            when: activeViewLoader.item !== null && activeViewLoader._activeMode === "hub"
                        }
                        Binding {
                            target: activeViewLoader.item
                            property: "item"
                            value: root.singleItem
                            when: activeViewLoader.item !== null && activeViewLoader._activeMode === "item"
                        }
                        Binding {
                            target: activeViewLoader.item
                            property: "wide"
                            value: root.wide
                            when: activeViewLoader.item !== null && activeViewLoader._activeMode === "item"
                        }
                        Binding {
                            target: activeViewLoader.item
                            property: "inTrash"
                            value: root.loc === "trash"
                            when: activeViewLoader.item !== null && activeViewLoader._activeMode === "item"
                        }
                        Binding {
                            target: activeViewLoader.item
                            property: "items"
                            value: root.selectedObjects
                            when: activeViewLoader.item !== null && activeViewLoader._activeMode === "multi"
                        }
                        Binding {
                            target: activeViewLoader.item
                            property: "diskRoot"
                            value: root.currentDiskRoot
                            when: activeViewLoader.item !== null && activeViewLoader._activeMode === "disk"
                        }
                        Binding {
                            target: activeViewLoader.item
                            property: "loc"
                            value: root.loc
                            when: activeViewLoader.item !== null && activeViewLoader._activeMode === "folder"
                        }
                        Binding {
                            target: activeViewLoader.item
                            property: "items"
                            value: root.activeItems
                            when: activeViewLoader.item !== null && activeViewLoader._activeMode === "folder"
                        }
                        Connections {
                            target: activeViewLoader._activeMode === "item" ? activeViewLoader.item : null
                            function onToggleWide() { root.wide = !root.wide; }
                            function onTrashMutated() { root.trashMutated(); }
                        }
                        Connections {
                            target: activeViewLoader._activeMode === "folder" ? activeViewLoader.item : null
                            function onTrashMutated() { root.trashMutated(); }
                        }
                    }
                }
            }
            }
            }
        }
    }
    }
}
