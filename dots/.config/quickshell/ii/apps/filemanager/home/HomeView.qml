pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."

/**
 * Customizable 12-column dense Bento Home Dashboard matching Home.tsx.
 *
 * Places each visible block according to SPANS[id][size] (150px row unit, 12px gap)
 * with smooth spatial reflow on reorder/resize. Supports Edit Mode (sticky banner,
 * dashed outlines, S/M/L resize pills, nudge, hide, drag-to-reorder, hidden recovery bar).
 * Hosted inside a Loader in PanesHost so navigating away from Home frees 100% of its tree.
 */
Item {
    id: root

    required property var store
    property int paneIndex: 0

    readonly property bool editing: root.store?.editHome ?? false

    // Phase 8A + 8B + 8C + 8D + 8E: all 17 Home blocks implemented.
    readonly property var implementedIds: ({
        hero: true,
        disks: true,
        recent: true,
        favorites: true,
        gallery: true,
        phone: true,
        memory: true,
        types: true,
        activity: true,
        continue: true,
        cleanup: true,
        quick: true,
        cloud: true,
        tags: true,
        clipboard: true,
        trash: true,
        contrib: true
    })

    property var homeMedia: null
    property var contributions: null

    function refreshContributions(): void {
        FileManagerService.loadContributions(root.store?.trackedRepos ?? [], res => {
            if (!root)
                return;
            if (res && res.ok)
                root.contributions = res;
        });
    }

    property var homeInsights: null
    property var utilityInfo: null

    function refreshUtilityInfo(): void {
        FileManagerService.loadUtilityInfo(JSON.stringify(root.store?.fileTags ?? {}), res => {
            if (!root)
                return;
            if (res && res.ok)
                root.utilityInfo = res;
        });
    }

    function refreshHomeInsights(): void {
        FileManagerService.loadHomeInsights(res => {
            if (!root)
                return;
            if (res && res.ok)
                root.homeInsights = res;
        });
    }

    function refreshHomeMedia(): void {
        FileManagerService.loadHomeMedia(res => {
            if (!root)
                return;
            if (res && res.ok) {
                root.homeMedia = res;
                const thumbs = [];
                const galItems = res.gallery?.items ?? [];
                for (let i = 0; i < galItems.length; i++)
                    thumbs.push(galItems[i]);
                const phoneFiles = res.phone?.files ?? [];
                for (let i = 0; i < phoneFiles.length; i++)
                    thumbs.push(phoneFiles[i]);
                if (thumbs.length > 0)
                    FileManagerService.requestThumbs(thumbs);
            }
        });
    }

    function blockSizeOf(id: string): string {
        const list = root.store?.homeBlocks ?? [];
        for (let i = 0; i < list.length; i++) {
            if (list[i].id === id)
                return String(list[i].size ?? "M");
        }
        return "M";
    }

    property bool _mediaRequested: false
    property bool _insightsRequested: false
    property bool _utilityRequested: false
    property bool _contribRequested: false
    property bool _gdriveRequested: false

    function ensureDataForBlock(id: string): void {
        if ((id === "gallery" || id === "phone" || id === "memory") && !root._mediaRequested) {
            root._mediaRequested = true;
            root.refreshHomeMedia();
        } else if ((id === "types" || id === "activity" || id === "continue" || id === "cleanup") && !root._insightsRequested) {
            root._insightsRequested = true;
            root.refreshHomeInsights();
        } else if ((id === "quick" || id === "cloud" || id === "tags" || id === "clipboard" || id === "trash") && !root._utilityRequested) {
            root._utilityRequested = true;
            root.refreshUtilityInfo();
        } else if (id === "contrib" && !root._contribRequested) {
            root._contribRequested = true;
            root.refreshContributions();
        }
        if (id === "cloud" && !root._gdriveRequested) {
            root._gdriveRequested = true;
            FileManagerService.loadGoogleDriveStatus();
        }
    }

    Component.onDestruction: FileManagerService.releasePhoneGallery()
    readonly property var blockSpans: ({
        hero:      { S: [6, 2], M: [8, 2], L: [12, 2] },
        contrib:   { M: [8, 2], L: [12, 2] },
        phone:     { S: [4, 3], M: [6, 3] },
        gallery:   { S: [6, 2], M: [8, 2], L: [12, 3] },
        disks:     { S: [4, 2], M: [6, 2], L: [12, 2] },
        recent:    { S: [4, 2], M: [6, 2], L: [8, 3] },
        favorites: { S: [4, 2], M: [6, 2] },
        types:     { S: [4, 1], M: [6, 1], L: [12, 1] },
        activity:  { S: [4, 2], M: [6, 2] },
        continue:  { S: [4, 2], M: [6, 2] },
        memory:    { S: [4, 2], M: [6, 2], L: [8, 3] },
        cleanup:   { S: [4, 2], M: [6, 2] },
        quick:     { S: [6, 1], M: [8, 1], L: [12, 1] },
        cloud:     { S: [4, 1], M: [6, 1] },
        tags:      { S: [4, 1], M: [8, 1] },
        clipboard: { S: [4, 1], M: [6, 1] },
        trash:     { S: [4, 1], M: [6, 1] }
    })

    readonly property var blockTitles: ({
        hero:      Translation.tr("Welcome"),
        contrib:   Translation.tr("Contributions"),
        phone:     Translation.tr("From your phone"),
        gallery:   Translation.tr("Gallery"),
        disks:     Translation.tr("Drives"),
        recent:    Translation.tr("Recently added"),
        favorites: Translation.tr("Starred"),
        types:     Translation.tr("Storage by type"),
        activity:  Translation.tr("This week"),
        continue:  Translation.tr("Pick up where you left off"),
        memory:    Translation.tr("Memories"),
        cleanup:   Translation.tr("Free up space"),
        quick:     Translation.tr("Quick actions"),
        cloud:     Translation.tr("Cloud"),
        tags:      Translation.tr("Tags"),
        clipboard: Translation.tr("Clipboard"),
        trash:     Translation.tr("Trash")
    })

    readonly property var activeBlocks: {
        const all = root.store?.homeBlocks ?? [];
        const out = [];
        for (let i = 0; i < all.length; i++) {
            const b = all[i];
            if (b && root.implementedIds[b.id] && !b.hidden)
                out.push(b);
        }
        return out;
    }

    readonly property var hiddenBlocks: {
        const all = root.store?.homeBlocks ?? [];
        const out = [];
        for (let i = 0; i < all.length; i++) {
            const b = all[i];
            if (b && root.implementedIds[b.id] && b.hidden)
                out.push(b);
        }
        return out;
    }

    // 12-column dense bento packing (collapses gracefully to 6 cols in narrow split panes)
    readonly property int gridCols: bentoCanvas.width < 620 ? 6 : 12
    readonly property real cellGap: 12
    readonly property real rowUnit: 150

    readonly property var layoutCalc: {
        const W = Math.max(240, bentoCanvas.width);
        const cols = root.gridCols;
        const gap = root.cellGap;
        const colW = (W - gap * (cols - 1)) / cols;
        const list = root.activeBlocks;
        const occ = [];
        const rects = {};
        let maxRow = 0;

        function fits(r, c, cs, rs) {
            if (c + cs > cols) return false;
            for (let rr = r; rr < r + rs; rr++) {
                if (!occ[rr]) continue;
                for (let cc = c; cc < c + cs; cc++) {
                    if (occ[rr][cc]) return false;
                }
            }
            return true;
        }
        function mark(r, c, cs, rs) {
            for (let rr = r; rr < r + rs; rr++) {
                if (!occ[rr]) occ[rr] = [];
                for (let cc = c; cc < c + cs; cc++)
                    occ[rr][cc] = true;
            }
            if (r + rs > maxRow) maxRow = r + rs;
        }

        for (let i = 0; i < list.length; i++) {
            const b = list[i];
            const spMap = root.blockSpans[b.id] || { M: [6, 2] };
            const rawSpan = spMap[b.size] || spMap.M || spMap.S || spMap.L || [6, 2];
            const cs = Math.min(cols, cols === 6 ? Math.max(3, Math.round(rawSpan[0] / 2)) : rawSpan[0]);
            const rs = rawSpan[1];
            let placed = false;
            for (let r = 0; r < 60 && !placed; r++) {
                for (let c = 0; c <= cols - cs && !placed; c++) {
                    if (fits(r, c, cs, rs)) {
                        mark(r, c, cs, rs);
                        rects[b.id] = {
                            x: Math.round(c * (colW + gap)),
                            y: Math.round(r * (root.rowUnit + gap)),
                            w: Math.round(cs * colW + (cs - 1) * gap),
                            h: Math.round(rs * root.rowUnit + (rs - 1) * gap)
                        };
                        placed = true;
                    }
                }
            }
        }
        const totalH = maxRow > 0 ? Math.round(maxRow * root.rowUnit + (maxRow - 1) * gap) : 0;
        return { rects: rects, height: totalH };
    }

    property string draggingId: ""

    function hitTestBlockAt(canvasX: real, canvasY: real): string {
        const rects = root.layoutCalc.rects;
        const list = root.activeBlocks;
        for (let i = 0; i < list.length; i++) {
            const id = list[i].id;
            const r = rects[id];
            if (!r) continue;
            if (canvasX >= r.x && canvasX <= r.x + r.w && canvasY >= r.y && canvasY <= r.y + r.h)
                return id;
        }
        return "";
    }

    Flickable {
        id: homeFlick
        anchors.fill: parent
        contentWidth: width
        contentHeight: mainCol.implicitHeight + 48
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        TouchpadScrollHandler {
            flickable: homeFlick
        }

        ScrollBar.vertical: StyledScrollBar {}

        ColumnLayout {
            id: mainCol
            x: 20
            y: 20
            width: Math.max(240, homeFlick.width - 40)
            spacing: 16

            // ── Edit Mode Sticky Banner ─────────────────────────────────
            Rectangle {
                id: editBanner
                visible: root.editing
                Layout.fillWidth: true
                implicitHeight: 62
                radius: 24
                color: FileManagerStyle.colSecondaryContainer
                z: 30

                StyledRectangularShadow {
                    target: editBanner
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 20
                    anchors.rightMargin: 10
                    spacing: 12

                    MaterialSymbol {
                        text: "dashboard_customize"
                        iconSize: 22
                        color: FileManagerStyle.colOnSecondaryContainer
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        StyledText {
                            text: Translation.tr("Editing home")
                            font.pixelSize: 15
                            font.weight: Font.Bold
                            font.variableAxes: FileManagerStyle.axesRound
                            color: FileManagerStyle.colOnSecondaryContainer
                        }
                        StyledText {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: Translation.tr("Drag cards to reorder · pick S, M or L · hide what you don't use")
                            font.pixelSize: 12
                            opacity: 0.82
                            color: FileManagerStyle.colOnSecondaryContainer
                        }
                    }

                    RippleButton {
                        implicitHeight: 36
                        implicitWidth: resetRow.implicitWidth + 24
                        buttonRadius: 18
                        padding: 0
                        colBackground: "transparent"
                        colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSecondaryContainer, 0.12)
                        onClicked: root.store.resetHomeBlocks()

                        contentItem: Item {
                            anchors.fill: parent
                            Row {
                                id: resetRow
                                anchors.centerIn: parent
                                spacing: 6
                                MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "restart_alt"; iconSize: 18; color: FileManagerStyle.colOnSecondaryContainer }
                                StyledText { anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("Reset"); font.pixelSize: 13; font.weight: Font.Bold; color: FileManagerStyle.colOnSecondaryContainer }
                            }
                        }
                    }

                    RippleButton {
                        implicitHeight: 40
                        implicitWidth: doneRow.implicitWidth + 28
                        buttonRadius: 20
                        padding: 0
                        colBackground: FileManagerStyle.colPrimary
                        colBackgroundHover: FileManagerStyle.colPrimaryHover
                        onClicked: root.store.setEditHome(false)

                        contentItem: Item {
                            anchors.fill: parent
                            Row {
                                id: doneRow
                                anchors.centerIn: parent
                                spacing: 6
                                MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "check"; iconSize: 18; color: FileManagerStyle.colOnPrimary }
                                StyledText { anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("Done"); font.pixelSize: 13; font.weight: Font.Bold; color: FileManagerStyle.colOnPrimary }
                            }
                        }
                    }
                }
            }

            // ── 12-Column Dense Bento Canvas ────────────────────────────
            Item {
                id: bentoCanvas
                Layout.fillWidth: true
                implicitHeight: root.layoutCalc.height

                // Fixed block keys keep delegates alive across reorders so x/y animate smoothly!
                Repeater {
                    model: ["hero", "disks", "recent", "favorites", "gallery", "phone", "memory",
                        "types", "activity", "continue", "cleanup",
                        "quick", "cloud", "tags", "clipboard", "trash", "contrib"]
                    delegate: Item {
                        id: blockWrap
                        required property string modelData

                        readonly property var blockObj: {
                            const list = root.store?.homeBlocks ?? [];
                            for (let i = 0; i < list.length; i++) {
                                if (list[i].id === blockWrap.modelData)
                                    return list[i];
                            }
                            return { id: blockWrap.modelData, size: "M", hidden: false };
                        }
                        readonly property var rect: root.layoutCalc.rects[blockWrap.modelData] || null
                        readonly property var availSizes: Object.keys(root.blockSpans[blockWrap.modelData] || { M: [6, 2] })
                        readonly property bool inViewport: visible && homeFlick.height > 0 && (
                            root.editing ||
                            ((y + height) >= (homeFlick.contentY - 220) && y <= (homeFlick.contentY + homeFlick.height + 220))
                        )

                        onInViewportChanged: {
                            if (inViewport)
                                root.ensureDataForBlock(blockWrap.modelData);
                        }
                        Component.onCompleted: {
                            if (inViewport)
                                root.ensureDataForBlock(blockWrap.modelData);
                        }

                        visible: !blockObj.hidden && rect !== null
                        x: rect ? rect.x : 0
                        y: rect ? rect.y : 0
                        width: rect ? rect.w : 200
                        height: rect ? rect.h : 150
                        opacity: root.draggingId === blockWrap.modelData ? 0.45 : 1.0
                        z: root.draggingId === blockWrap.modelData ? 25 : 1

                        Behavior on x {
                            enabled: !FileManagerStyle.reducedMotion
                            NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                        }
                        Behavior on y {
                            enabled: !FileManagerStyle.reducedMotion
                            NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                        }
                        Behavior on width {
                            enabled: !FileManagerStyle.reducedMotion
                            NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                        }
                        Behavior on height {
                            enabled: !FileManagerStyle.reducedMotion
                            NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                        }

                        HoverHandler {
                            id: blockHover
                        }

                        // Dashed edit-mode outline
                        DashedBorder {
                            visible: root.editing
                            anchors.fill: parent
                            anchors.margins: -3
                            color: Qt.alpha(FileManagerStyle.colOutline, 0.7)
                            borderWidth: 2
                            dashLength: 7
                            gapLength: 5
                            radius: 30
                            z: 10
                        }

                        // Lightweight placeholder when scrolled off-screen (0 child QObjects)
                        Rectangle {
                            anchors.fill: parent
                            visible: !blockContentLoader.active
                            radius: 28
                            color: FileManagerStyle.colSurfaceContainer
                        }

                        // Viewport-virtualized Block Content (URL-loaded & async: off-screen cards are never compiled at startup)
                        Loader {
                            id: blockContentLoader
                            anchors.fill: parent
                            asynchronous: true
                            active: blockWrap.inViewport
                            property string _loadedId: ""

                            function syncBlock(): void {
                                if (!active) {
                                    _loadedId = "";
                                    return;
                                }
                                const id = blockWrap.modelData;
                                if (id === _loadedId && item !== null)
                                    return;
                                _loadedId = id;
                                if (id === "hero") {
                                    setSource(Qt.resolvedUrl("HomeHeroBlock.qml"), {
                                        store: root.store,
                                        paneIndex: root.paneIndex
                                    });
                                } else if (id === "disks") {
                                    setSource(Qt.resolvedUrl("HomeDisksBlock.qml"), {
                                        store: root.store,
                                        paneIndex: root.paneIndex
                                    });
                                } else if (id === "recent") {
                                    setSource(Qt.resolvedUrl("HomeRecentBlock.qml"), {
                                        store: root.store,
                                        paneIndex: root.paneIndex
                                    });
                                } else if (id === "favorites") {
                                    setSource(Qt.resolvedUrl("HomeFavoritesBlock.qml"), {
                                        store: root.store,
                                        paneIndex: root.paneIndex
                                    });
                                } else if (id === "gallery" || id === "phone" || id === "memory") {
                                    setSource(Qt.resolvedUrl("HomeMediaBlocks.qml"), {
                                        store: root.store,
                                        paneIndex: root.paneIndex,
                                        blockId: id,
                                        blockSize: root.blockSizeOf(id),
                                        mediaData: root.homeMedia
                                    });
                                } else if (id === "types" || id === "activity" || id === "continue" || id === "cleanup") {
                                    setSource(Qt.resolvedUrl("HomeStorageBlocks.qml"), {
                                        store: root.store,
                                        paneIndex: root.paneIndex,
                                        blockId: id,
                                        insights: root.homeInsights
                                    });
                                } else if (id === "quick" || id === "cloud" || id === "tags" || id === "clipboard" || id === "trash") {
                                    setSource(Qt.resolvedUrl("HomeUtilityBlocks.qml"), {
                                        store: root.store,
                                        paneIndex: root.paneIndex,
                                        blockId: id,
                                        utility: root.utilityInfo
                                    });
                                } else {
                                    setSource(Qt.resolvedUrl("HomeContribBlock.qml"), {
                                        store: root.store,
                                        paneIndex: root.paneIndex,
                                        contribData: root.contributions
                                    });
                                }
                            }

                            onActiveChanged: syncBlock()
                            Component.onCompleted: syncBlock()
                        }

                        Binding {
                            target: blockContentLoader.item
                            property: "paneIndex"
                            value: root.paneIndex
                            when: blockContentLoader.item !== null
                        }
                        Binding {
                            target: blockContentLoader.item
                            property: "blockSize"
                            value: root.blockSizeOf(blockWrap.modelData)
                            when: blockContentLoader.item !== null && (blockWrap.modelData === "gallery" || blockWrap.modelData === "phone" || blockWrap.modelData === "memory")
                        }
                        Binding {
                            target: blockContentLoader.item
                            property: "mediaData"
                            value: root.homeMedia
                            when: blockContentLoader.item !== null && (blockWrap.modelData === "gallery" || blockWrap.modelData === "phone" || blockWrap.modelData === "memory")
                        }
                        Binding {
                            target: blockContentLoader.item
                            property: "insights"
                            value: root.homeInsights
                            when: blockContentLoader.item !== null && (blockWrap.modelData === "types" || blockWrap.modelData === "activity" || blockWrap.modelData === "continue" || blockWrap.modelData === "cleanup")
                        }
                        Binding {
                            target: blockContentLoader.item
                            property: "utility"
                            value: root.utilityInfo
                            when: blockContentLoader.item !== null && (blockWrap.modelData === "quick" || blockWrap.modelData === "cloud" || blockWrap.modelData === "tags" || blockWrap.modelData === "clipboard" || blockWrap.modelData === "trash")
                        }
                        Binding {
                            target: blockContentLoader.item
                            property: "contribData"
                            value: root.contributions
                            when: blockContentLoader.item !== null && blockWrap.modelData === "contrib"
                        }

                        // Top-center Drag Handle (drag-to-reorder)
                        Item {
                            id: dragHandle
                            anchors.top: parent.top
                            anchors.topMargin: 6
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 56
                            height: 20
                            z: 15
                            opacity: (root.editing || blockHover.hovered || root.draggingId === blockWrap.modelData) ? 1.0 : 0.0

                            Behavior on opacity {
                                enabled: !FileManagerStyle.reducedMotion
                                NumberAnimation { duration: 150 }
                            }

                            Rectangle {
                                anchors.centerIn: parent
                                width: 34
                                height: 4
                                radius: 2
                                color: Qt.alpha(FileManagerStyle.colOnSurface, 0.45)
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                                preventStealing: true
                                onPressed: root.draggingId = blockWrap.modelData
                                onPositionChanged: mouse => {
                                    if (!pressed) return;
                                    const pt = mapToItem(bentoCanvas, mouse.x, mouse.y);
                                    const overId = root.hitTestBlockAt(pt.x, pt.y);
                                    if (overId && overId !== blockWrap.modelData)
                                        root.store.moveBlock(blockWrap.modelData, overId);
                                }
                                onReleased: root.draggingId = ""
                                onCanceled: root.draggingId = ""
                            }
                        }

                        // Edit Mode Floating Control Pill (S/M/L + Nudge + Hide)
                        Rectangle {
                            id: editPill
                            visible: root.editing
                            anchors.top: parent.top
                            anchors.right: parent.right
                            anchors.margins: 12
                            implicitHeight: 36
                            implicitWidth: editPillRow.implicitWidth + 8
                            radius: 18
                            color: FileManagerStyle.colSurfaceHighest
                            z: 20

                            StyledRectangularShadow {
                                target: editPill
                            }

                            Row {
                                id: editPillRow
                                anchors.centerIn: parent
                                spacing: 2

                                Repeater {
                                    model: blockWrap.availSizes
                                    delegate: RippleButton {
                                        id: szBtn
                                        required property string modelData
                                        readonly property bool active: blockWrap.blockObj.size === modelData
                                        implicitWidth: 28
                                        implicitHeight: 28
                                        buttonRadius: active ? 9 : 14
                                        padding: 0
                                        toggled: active
                                        colBackground: "transparent"
                                        colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.10)
                                        colBackgroundToggled: FileManagerStyle.colPrimary
                                        onClicked: root.store.sizeBlock(blockWrap.modelData, modelData)

                                        contentItem: Item {
                                            anchors.fill: parent
                                            StyledText {
                                                anchors.centerIn: parent
                                                text: szBtn.modelData
                                                font.pixelSize: 12
                                                font.weight: Font.Bold
                                                color: szBtn.active ? FileManagerStyle.colOnPrimary : FileManagerStyle.colOnSurface
                                            }
                                        }
                                    }
                                }

                                RippleButton {
                                    implicitWidth: 28; implicitHeight: 28; buttonRadius: 14; padding: 0
                                    colBackground: "transparent"; colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.10)
                                    onClicked: root.store.nudgeBlock(blockWrap.modelData, -1)
                                    contentItem: MaterialSymbol { anchors.centerIn: parent; text: "chevron_left"; iconSize: 18; color: FileManagerStyle.colOnSurface }
                                    StyledToolTip { text: Translation.tr("Move back") }
                                }

                                RippleButton {
                                    implicitWidth: 28; implicitHeight: 28; buttonRadius: 14; padding: 0
                                    colBackground: "transparent"; colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.10)
                                    onClicked: root.store.nudgeBlock(blockWrap.modelData, 1)
                                    contentItem: MaterialSymbol { anchors.centerIn: parent; text: "chevron_right"; iconSize: 18; color: FileManagerStyle.colOnSurface }
                                    StyledToolTip { text: Translation.tr("Move forward") }
                                }

                                RippleButton {
                                    implicitWidth: 28; implicitHeight: 28; buttonRadius: 14; padding: 0
                                    colBackground: "transparent"; colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.10)
                                    onClicked: root.store.hideBlock(blockWrap.modelData, true)
                                    contentItem: MaterialSymbol { anchors.centerIn: parent; text: "visibility_off"; iconSize: 17; color: FileManagerStyle.colOnSurface }
                                    StyledToolTip { text: Translation.tr("Hide card") }
                                }
                            }
                        }
                    }
                }
            }

            // ── Hidden Cards Recovery Bar ───────────────────────────────
            Flow {
                visible: root.editing || root.hiddenBlocks.length > 0
                Layout.fillWidth: true
                Layout.topMargin: 6
                spacing: 8

                StyledText {
                    height: 32
                    verticalAlignment: Text.AlignVCenter
                    text: root.hiddenBlocks.length > 0
                        ? Translation.tr("Hidden cards")
                        : Translation.tr("All cards are visible")
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    color: FileManagerStyle.colSubtext
                }

                Repeater {
                    model: root.hiddenBlocks
                    delegate: M3EChip {
                        required property var modelData
                        label: String(root.blockTitles[modelData.id] ?? modelData.id)
                        symbol: "add"
                        onClicked: root.store.hideBlock(modelData.id, false)
                    }
                }

                M3EChip {
                    visible: !root.editing
                    label: Translation.tr("Customize")
                    symbol: "dashboard_customize"
                    onClicked: root.store.setEditHome(true)
                }
            }
        }
    }
}
