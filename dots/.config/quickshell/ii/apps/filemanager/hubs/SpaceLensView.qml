pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."
import "../FileManagerFormat.js" as Fmt
import "../views"

/**
 * Space Lens storage analyzer matching Expressive File Manager's SpaceLens.tsx.
 * Displays real drive selector chips, clickable sunburst drill-down, top-8 legend,
 * 3 KPI cards (Reclaimable / Duplicates / Untouched 1 yr+), and actionable
 * Duplicates, Huge files, and Forgotten sections backed by spacelens_helper.py.
 */
Item {
    id: root

    required property var store
    property int paneIndex: 0

    signal trashMutated()

    property bool loading: false
    property var scanData: null
    property var focusStack: []         // array of tree nodes from root down to current focus
    property string hoveredLegendId: ""

    readonly property var mountedRoots: {
        const list = FileManagerService.roots ?? [];
        const out = [];
        for (let i = 0; i < list.length; i++) {
            const r = list[i];
            if (r && r.mounted !== false && String(r.mount ?? "").length > 0)
                out.push(r);
        }
        return out;
    }

    readonly property var activeRoot: {
        const list = root.mountedRoots;
        const target = String(root.store?.lensRoot ?? "");
        for (let i = 0; i < list.length; i++) {
            if (String(list[i].mount) === target)
                return list[i];
        }
        return list.length > 0 ? list[0] : null;
    }

    readonly property string activeMount: String(root.activeRoot?.mount ?? "/")
    readonly property var focusNode: root.focusStack.length > 0 ? root.focusStack[root.focusStack.length - 1] : null

    function _colorForHue(h: string): color {
        if (h === "outline")
            return FileManagerStyle.colOutline;
        return FileManagerStyle.hueTokens(h || "primary").accent;
    }

    function _decorateTree(node): var {
        if (!node)
            return null;
        const ch = [];
        const kids = Array.isArray(node.children) ? node.children : [];
        for (let i = 0; i < kids.length; i++)
            ch.push(root._decorateTree(kids[i]));
        return {
            id: String(node.id ?? ""),
            name: String(node.name ?? ""),
            size: Number(node.size || 0),
            isDir: !!node.isDir,
            hue: String(node.hue ?? "primary"),
            color: root._colorForHue(String(node.hue ?? "primary")),
            children: ch
        };
    }

    function runScan(force: bool): void {
        const mnt = root.activeMount;
        if (!mnt)
            return;
        if (root.store && root.store.lensRoot !== mnt)
            root.store.setLensRoot(mnt);
        root.loading = true;
        // Clear previous drive's data immediately when switching mounts so loading state is shown clearly
        if (!root.scanData || String(root.scanData.mount ?? "") !== mnt || force) {
            root.scanData = null;
            root.focusStack = [];
            root.hoveredLegendId = "";
        }
        FileManagerService.scanSpaceLens(mnt, !!force, res => {
            if (mnt !== root.activeMount)
                return;
            root.loading = false;
            if (res && res.ok && res.tree) {
                root.scanData = res;
                const decorated = root._decorateTree(res.tree);
                if (decorated && root.activeRoot && root.activeRoot.label)
                    decorated.name = String(root.activeRoot.label);
                root.focusStack = decorated ? [decorated] : [];
            } else {
                root.scanData = null;
                root.focusStack = [];
            }
        });
    }

    function drillInto(node): void {
        if (!node || !node.isDir || !Array.isArray(node.children) || node.children.length === 0)
            return;
        const next = root.focusStack.slice();
        next.push(node);
        root.focusStack = next;
    }

    function jumpToStackIndex(idx: int): void {
        if (idx < 0 || idx >= root.focusStack.length)
            return;
        root.focusStack = root.focusStack.slice(0, idx + 1);
    }

    function revealItem(item): void {
        if (!item || !item.parent)
            return;
        root.store.navigate(String(item.parent), root.paneIndex);
        root.store.setSel([String(item.path)], String(item.path), root.paneIndex);
    }

    function trashPaths(paths, msg: string): void {
        const list = Array.isArray(paths) ? paths.filter(Boolean) : [];
        if (list.length === 0)
            return;
        FileManagerService.trashItems(list, res => {
            if (res && res.ok) {
                root.store.recordTrash(list);
                root.trashMutated();
                root.store.showToast(msg, "delete", Translation.tr("Undo"), () => root.store.undo());
                root.runScan(true);
            } else {
                root.store.showToast(String(res?.error ?? Translation.tr("Failed to move to trash")), "error", "", null);
            }
        });
    }

    onActiveMountChanged: root.runScan(false)
    Component.onCompleted: root.runScan(false)

    Flickable {
        id: lensFlick
        anchors.fill: parent
        contentWidth: width
        contentHeight: lensCol.implicitHeight + 64
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        TouchpadScrollHandler {
            flickable: lensFlick
        }

        ScrollBar.vertical: StyledScrollBar {}

        ColumnLayout {
            id: lensCol
            width: lensFlick.width
            spacing: 0

            // ── Header (Caption + "Space Lens" + Drive Chips + Rescan) ──
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 28
                Layout.rightMargin: 28
                Layout.topMargin: 24
                spacing: 16

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    StyledText {
                        text: Translation.tr("STORAGE ANALYZER")
                        font.pixelSize: 11
                        font.weight: Font.Bold
                        font.variableAxes: FileManagerStyle.axesCaption
                        color: FileManagerStyle.colSubtext
                    }

                    StyledText {
                        text: Translation.tr("Space Lens")
                        font.family: FileManagerStyle.fontTitle
                        font.pixelSize: 42
                        font.weight: Font.Bold
                        font.variableAxes: FileManagerStyle.axesDisplay
                        color: FileManagerStyle.colOnSurface
                    }
                }

                Flow {
                    Layout.alignment: Qt.AlignBottom
                    Layout.maximumWidth: Math.round(lensCol.width * 0.56)
                    spacing: 6
                    layoutDirection: Qt.RightToLeft

                    RippleButton {
                        implicitWidth: 36
                        implicitHeight: 36
                        buttonRadius: 18
                        padding: 0
                        colBackground: FileManagerStyle.colSurfaceContainer
                        colBackgroundHover: FileManagerStyle.colSurfaceHigh
                        onClicked: root.runScan(true)

                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: "refresh"
                            iconSize: 18
                            color: FileManagerStyle.colOnSurfaceVariant
                        }
                        StyledToolTip { text: Translation.tr("Rescan drive") }
                    }

                    Repeater {
                        model: root.mountedRoots

                        delegate: M3EChip {
                            required property var modelData
                            label: String(modelData.label || modelData.mount)
                            symbol: String(modelData.icon || "hard_drive_2")
                            selected: String(modelData.mount) === root.activeMount
                            onClicked: {
                                root.store.setLensRoot(String(modelData.mount));
                            }
                        }
                    }
                }
            }

            // ── Main 2-column grid (1.15fr : 1fr, SpaceLens.tsx:111) ────
            GridLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 28
                Layout.rightMargin: 28
                Layout.topMargin: 20
                columns: root.width >= 920 ? 2 : 1
                columnSpacing: 12
                rowSpacing: 12

                // ── Left Card: Sunburst + Breadcrumb + Legend ───────────
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredWidth: root.width >= 920 ? Math.round((lensCol.width - 68) * 0.535) : (lensCol.width - 56)
                    Layout.alignment: Qt.AlignTop
                    implicitHeight: sunburstCol.implicitHeight + 32
                    radius: Math.round(28 * Appearance.rounding.scale)
                    color: FileManagerStyle.colSurfaceContainer

                    ColumnLayout {
                        id: sunburstCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 16
                        spacing: 10

                        // Drill-down breadcrumb
                        Flow {
                            Layout.fillWidth: true
                            spacing: 2

                            Repeater {
                                model: root.focusStack

                                delegate: Row {
                                    required property var modelData
                                    required property int index
                                    spacing: 2

                                    MaterialSymbol {
                                        visible: index > 0
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "chevron_right"
                                        iconSize: 16
                                        color: FileManagerStyle.colSubtext
                                    }

                                    RippleButton {
                                        implicitHeight: 28
                                        implicitWidth: bcTxt.implicitWidth + 20
                                        buttonRadius: 14
                                        padding: 0
                                        colBackground: "transparent"
                                        colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.08)
                                        onClicked: root.jumpToStackIndex(index)

                                        contentItem: StyledText {
                                            id: bcTxt
                                            anchors.centerIn: parent
                                            text: String(modelData.name || "")
                                            font.pixelSize: 13
                                            font.weight: index === (root.focusStack.length - 1) ? Font.Bold : Font.Medium
                                            color: index === (root.focusStack.length - 1)
                                                ? FileManagerStyle.colOnSurface
                                                : FileManagerStyle.colOnSurfaceVariant
                                        }
                                    }
                                }
                            }
                        }

                        // Loading indicator (centered horizontally & vertically inside the sunburst card)
                        Item {
                            visible: root.loading && !root.focusNode
                            Layout.fillWidth: true
                            Layout.preferredHeight: 420

                            Column {
                                anchors.centerIn: parent
                                width: Math.min(260, parent.width - 32)
                                spacing: 14

                                M3EWavyProgressBar {
                                    width: parent.width
                                    value: 0.65
                                    running: root.loading
                                    indicatorColor: FileManagerStyle.colPrimary
                                    trackColor: FileManagerStyle.colSurfaceHighest
                                }
                                StyledText {
                                    width: parent.width
                                    horizontalAlignment: Text.AlignHCenter
                                    text: Translation.tr("Analyzing %1…").arg(String(root.activeRoot?.label || root.activeMount))
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                    color: FileManagerStyle.colSubtext
                                }
                            }
                        }

                        // Interactive 3-ring sunburst chart
                        M3ESunburstChart {
                            visible: !!root.focusNode
                            Layout.alignment: Qt.AlignHCenter
                            readonly property real dim: Math.min(440, Math.max(280, sunburstCol.width - 12))
                            Layout.preferredWidth: dim
                            Layout.preferredHeight: dim
                            focusNode: root.focusNode
                            rootIcon: String(root.activeRoot?.icon ?? "hard_drive_2")
                            atRoot: root.focusStack.length <= 1
                            rootTotalText: root.scanData?.total > 0 ? Fmt.fmtSize(root.scanData.total, 0) : ""
                            externalHoverId: root.hoveredLegendId
                            onDrillDown: node => root.drillInto(node)
                            onGoUp: {
                                if (root.focusStack.length > 1)
                                    root.jumpToStackIndex(root.focusStack.length - 2);
                            }
                        }

                        // 2-column top-8 legend (SpaceLens.tsx:162-170)
                        GridLayout {
                            visible: !!root.focusNode && (root.focusNode.children?.length ?? 0) > 0
                            Layout.fillWidth: true
                            Layout.leftMargin: 6
                            Layout.rightMargin: 6
                            Layout.topMargin: 4
                            columns: 2
                            columnSpacing: 16
                            rowSpacing: 4

                            Repeater {
                                model: (root.focusNode?.children ?? []).slice(0, 8)

                                delegate: RippleButton {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    implicitHeight: 28
                                    buttonRadius: 10
                                    padding: 0
                                    colBackground: "transparent"
                                    colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.06)
                                    onHoveredChanged: {
                                        if (hovered)
                                            root.hoveredLegendId = String(modelData.id ?? "");
                                        else if (root.hoveredLegendId === String(modelData.id ?? ""))
                                            root.hoveredLegendId = "";
                                    }
                                    onClicked: root.drillInto(modelData)

                                    contentItem: RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 6
                                        anchors.rightMargin: 6
                                        spacing: 8

                                        Rectangle {
                                            width: 10
                                            height: 10
                                            radius: 5
                                            color: modelData.color ?? FileManagerStyle.colPrimary
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            elide: Text.ElideRight
                                            text: String(modelData.name ?? "")
                                            font.pixelSize: 12
                                            color: FileManagerStyle.colOnSurface
                                        }

                                        StyledText {
                                            text: Fmt.fmtSize(modelData.size, 0)
                                            font.pixelSize: 12
                                            font.weight: Font.Bold
                                            font.variableAxes: FileManagerStyle.axesCondensed
                                            color: FileManagerStyle.colOnSurface
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ── Right Column: 3 KPI Cards + Duplicates + Huge + Forgotten ─
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.preferredWidth: root.width >= 920 ? Math.round((lensCol.width - 68) * 0.465) : (lensCol.width - 56)
                    Layout.alignment: Qt.AlignTop
                    spacing: 12

                    // 3 connected KPI cards (SpaceLens.tsx:174-187)
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        readonly property real rOuter: Math.round(22 * Appearance.rounding.scale)
                        readonly property real rInner: Math.round(6 * Appearance.rounding.scale)

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 82
                            topLeftRadius: parent.rOuter
                            bottomLeftRadius: parent.rOuter
                            topRightRadius: parent.rInner
                            bottomRightRadius: parent.rInner
                            color: FileManagerStyle.colPrimaryContainer

                            Column {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.margins: 16
                                spacing: 4

                                StyledText {
                                    text: Translation.tr("Reclaimable")
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                    color: FileManagerStyle.colOnPrimaryContainer
                                    opacity: 0.8
                                }
                                StyledText {
                                    text: Fmt.fmtSize(root.scanData?.reclaimableBytes ?? 0, 0)
                                    font.pixelSize: 30
                                    font.weight: Font.Bold
                                    font.variableAxes: FileManagerStyle.axesDigits
                                    color: FileManagerStyle.colOnPrimaryContainer
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 82
                            radius: parent.rInner
                            color: FileManagerStyle.colSurfaceContainer

                            Column {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.margins: 16
                                spacing: 4

                                StyledText {
                                    text: Translation.tr("Duplicates")
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                    color: FileManagerStyle.colOnSurfaceVariant
                                }
                                StyledText {
                                    text: Fmt.fmtSize(root.scanData?.wastedBytes ?? 0, 0)
                                    font.pixelSize: 30
                                    font.weight: Font.Bold
                                    font.variableAxes: FileManagerStyle.axesDigits
                                    color: FileManagerStyle.colOnSurface
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 82
                            topLeftRadius: parent.rInner
                            bottomLeftRadius: parent.rInner
                            topRightRadius: parent.rOuter
                            bottomRightRadius: parent.rOuter
                            color: FileManagerStyle.colSurfaceContainer

                            Column {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.margins: 16
                                spacing: 4

                                StyledText {
                                    text: Translation.tr("Untouched 1 yr+")
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                    color: FileManagerStyle.colOnSurfaceVariant
                                }
                                StyledText {
                                    text: Fmt.fmtSize(root.scanData?.staleBytes ?? 0, 0)
                                    font.pixelSize: 30
                                    font.weight: Font.Bold
                                    font.variableAxes: FileManagerStyle.axesDigits
                                    color: FileManagerStyle.colOnSurface
                                }
                            }
                        }
                    }

                    // ── Duplicates section ──────────────────────────────
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: dupCol.implicitHeight + 24
                        radius: Math.round(26 * Appearance.rounding.scale)
                        color: FileManagerStyle.colSurfaceContainer

                        ColumnLayout {
                            id: dupCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 12
                            spacing: 4

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.leftMargin: 8
                                Layout.rightMargin: 8
                                Layout.bottomMargin: 4
                                spacing: 8

                                MaterialSymbol { text: "content_copy"; iconSize: 18; color: FileManagerStyle.colPrimary }
                                StyledText { text: Translation.tr("Duplicates"); font.pixelSize: 14; font.weight: Font.Bold; font.variableAxes: FileManagerStyle.axesRound; color: FileManagerStyle.colOnSurface }
                                StyledText {
                                    text: `${(root.scanData?.dupGroups ?? []).length} ${Translation.tr("groups")}`
                                    font.pixelSize: 12
                                    color: FileManagerStyle.colSubtext
                                }
                            }

                            StyledText {
                                visible: !root.loading && (root.scanData?.dupGroups ?? []).length === 0
                                Layout.leftMargin: 8
                                Layout.bottomMargin: 4
                                text: Translation.tr("No verified duplicates found on this drive.")
                                font.pixelSize: 12
                                color: FileManagerStyle.colSubtext
                            }

                            Repeater {
                                model: (root.scanData?.dupGroups ?? []).slice(0, 4)

                                delegate: RowLayout {
                                    required property var modelData
                                    readonly property var firstFile: (modelData.files && modelData.files.length > 0) ? modelData.files[0] : null
                                    Layout.fillWidth: true
                                    spacing: 8

                                    RippleButton {
                                        Layout.fillWidth: true
                                        implicitHeight: 48
                                        buttonRadius: 16
                                        padding: 0
                                        colBackground: "transparent"
                                        colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.05)
                                        onClicked: root.revealItem(parent.firstFile)

                                        contentItem: RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 6
                                            anchors.rightMargin: 6
                                            spacing: 10

                                            FileThumb {
                                                Layout.preferredWidth: 36
                                                Layout.preferredHeight: 36
                                                radius: 11
                                                item: parent.parent.parent.firstFile ?? ({})
                                                thumbBucket: 128
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 1
                                                StyledText {
                                                    Layout.fillWidth: true
                                                    elide: Text.ElideRight
                                                    text: String(parent.parent.parent.parent.firstFile?.name ?? "")
                                                    font.pixelSize: 13
                                                    font.weight: Font.DemiBold
                                                    color: FileManagerStyle.colOnSurface
                                                }
                                                StyledText {
                                                    Layout.fillWidth: true
                                                    elide: Text.ElideRight
                                                    text: {
                                                        const fs = modelData.files ?? [];
                                                        const dirs = fs.map(x => x.parentName).slice(0, 3).join(", ");
                                                        return `${fs.length} ${Translation.tr("copies")} · ${Fmt.fmtSize(modelData.wasted)} ${Translation.tr("wasted")} · ${dirs}`;
                                                    }
                                                    font.pixelSize: 11
                                                    color: FileManagerStyle.colSubtext
                                                }
                                            }
                                        }
                                    }

                                    RippleButton {
                                        implicitHeight: 32
                                        implicitWidth: keepLbl.implicitWidth + 24
                                        buttonRadius: 16
                                        padding: 0
                                        colBackground: FileManagerStyle.colSecondaryContainer
                                        colBackgroundHover: FileManagerStyle.colSecondaryContainerHover
                                        onClicked: {
                                            const fs = modelData.files ?? [];
                                            if (fs.length < 2)
                                                return;
                                            const toTrash = fs.slice(1).map(x => x.path);
                                            root.trashPaths(toTrash, Translation.tr("Moved %1 duplicate copies to trash").arg(toTrash.length));
                                        }

                                        contentItem: StyledText {
                                            id: keepLbl
                                            anchors.centerIn: parent
                                            text: Translation.tr("Keep newest")
                                            font.pixelSize: 12
                                            font.weight: Font.Bold
                                            color: FileManagerStyle.colOnSecondaryContainer
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ── Huge files section ──────────────────────────────
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: hugeCol.implicitHeight + 24
                        radius: Math.round(26 * Appearance.rounding.scale)
                        color: FileManagerStyle.colSurfaceContainer

                        ColumnLayout {
                            id: hugeCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 12
                            spacing: 4

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.leftMargin: 8
                                Layout.rightMargin: 8
                                Layout.bottomMargin: 4
                                spacing: 8

                                MaterialSymbol { text: "weight"; iconSize: 18; color: FileManagerStyle.colPrimary }
                                StyledText { text: Translation.tr("Huge files"); font.pixelSize: 14; font.weight: Font.Bold; font.variableAxes: FileManagerStyle.axesRound; color: FileManagerStyle.colOnSurface }
                                StyledText { text: Translation.tr("over 1 GB"); font.pixelSize: 12; color: FileManagerStyle.colSubtext }
                            }

                            StyledText {
                                visible: !root.loading && (root.scanData?.huge ?? []).length === 0
                                Layout.leftMargin: 8
                                Layout.bottomMargin: 4
                                text: Translation.tr("No files over 1 GB found.")
                                font.pixelSize: 12
                                color: FileManagerStyle.colSubtext
                            }

                            Repeater {
                                model: (root.scanData?.huge ?? []).slice(0, 6)

                                delegate: RowLayout {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    spacing: 6

                                    RippleButton {
                                        Layout.fillWidth: true
                                        implicitHeight: 46
                                        buttonRadius: 16
                                        padding: 0
                                        colBackground: "transparent"
                                        colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.05)
                                        onClicked: root.revealItem(modelData)

                                        contentItem: RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 6
                                            anchors.rightMargin: 6
                                            spacing: 10

                                            FileThumb {
                                                Layout.preferredWidth: 36
                                                Layout.preferredHeight: 36
                                                radius: 11
                                                item: modelData
                                                thumbBucket: 128
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 1
                                                StyledText {
                                                    Layout.fillWidth: true
                                                    elide: Text.ElideRight
                                                    text: String(modelData.name ?? "")
                                                    font.pixelSize: 13
                                                    font.weight: Font.DemiBold
                                                    color: FileManagerStyle.colOnSurface
                                                }
                                                StyledText {
                                                    Layout.fillWidth: true
                                                    elide: Text.ElideRight
                                                    text: `${Fmt.fmtSize(modelData.size)} · ${modelData.parentName}`
                                                    font.pixelSize: 11
                                                    color: FileManagerStyle.colSubtext
                                                }
                                            }
                                        }
                                    }

                                    RippleButton {
                                        implicitWidth: 32
                                        implicitHeight: 32
                                        buttonRadius: 16
                                        padding: 0
                                        colBackground: "transparent"
                                        colBackgroundHover: FileManagerStyle.colErrorContainer
                                        onClicked: root.trashPaths([modelData.path], Translation.tr("Moved %1 to trash").arg(modelData.name))

                                        contentItem: MaterialSymbol {
                                            anchors.centerIn: parent
                                            text: "delete"
                                            iconSize: 17
                                            color: FileManagerStyle.colOnSurfaceVariant
                                        }
                                        StyledToolTip { text: Translation.tr("Move to trash") }
                                    }
                                }
                            }
                        }
                    }

                    // ── Forgotten section ───────────────────────────────
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: forgCol.implicitHeight + 24
                        radius: Math.round(26 * Appearance.rounding.scale)
                        color: FileManagerStyle.colSurfaceContainer

                        ColumnLayout {
                            id: forgCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 12
                            spacing: 4

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.leftMargin: 8
                                Layout.rightMargin: 8
                                Layout.bottomMargin: 4
                                spacing: 8

                                MaterialSymbol { text: "hourglass_bottom"; iconSize: 18; color: FileManagerStyle.colPrimary }
                                StyledText { text: Translation.tr("Forgotten"); font.pixelSize: 14; font.weight: Font.Bold; font.variableAxes: FileManagerStyle.axesRound; color: FileManagerStyle.colOnSurface }
                                StyledText { text: Translation.tr("not touched in over a year"); font.pixelSize: 12; color: FileManagerStyle.colSubtext }
                            }

                            StyledText {
                                visible: !root.loading && (root.scanData?.forgotten ?? []).length === 0
                                Layout.leftMargin: 8
                                Layout.bottomMargin: 4
                                text: Translation.tr("No large untouched files over 1 year old.")
                                font.pixelSize: 12
                                color: FileManagerStyle.colSubtext
                            }

                            Repeater {
                                model: (root.scanData?.forgotten ?? []).slice(0, 6)

                                delegate: RowLayout {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    spacing: 6

                                    RippleButton {
                                        Layout.fillWidth: true
                                        implicitHeight: 46
                                        buttonRadius: 16
                                        padding: 0
                                        colBackground: "transparent"
                                        colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.05)
                                        onClicked: root.revealItem(modelData)

                                        contentItem: RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 6
                                            anchors.rightMargin: 6
                                            spacing: 10

                                            FileThumb {
                                                Layout.preferredWidth: 36
                                                Layout.preferredHeight: 36
                                                radius: 11
                                                item: modelData
                                                thumbBucket: 128
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 1
                                                StyledText {
                                                    Layout.fillWidth: true
                                                    elide: Text.ElideRight
                                                    text: String(modelData.name ?? "")
                                                    font.pixelSize: 13
                                                    font.weight: Font.DemiBold
                                                    color: FileManagerStyle.colOnSurface
                                                }
                                                StyledText {
                                                    Layout.fillWidth: true
                                                    elide: Text.ElideRight
                                                    text: `${Fmt.fmtSize(modelData.size)} · ${Translation.tr("last changed")} ${Fmt.fmtAgo(modelData.mtimeMs)}`
                                                    font.pixelSize: 11
                                                    color: FileManagerStyle.colSubtext
                                                }
                                            }
                                        }
                                    }

                                    RippleButton {
                                        implicitWidth: 32
                                        implicitHeight: 32
                                        buttonRadius: 16
                                        padding: 0
                                        colBackground: "transparent"
                                        colBackgroundHover: FileManagerStyle.colErrorContainer
                                        onClicked: root.trashPaths([modelData.path], Translation.tr("Moved %1 to trash").arg(modelData.name))

                                        contentItem: MaterialSymbol {
                                            anchors.centerIn: parent
                                            text: "delete"
                                            iconSize: 17
                                            color: FileManagerStyle.colOnSurfaceVariant
                                        }
                                        StyledToolTip { text: Translation.tr("Move to trash") }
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
