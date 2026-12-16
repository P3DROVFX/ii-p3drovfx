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
 * "Space in <folder>" page (loc `space:<path>`), opened from a folder's status pill.
 * One folder's size breakdown as rings (M3ESunburstChart) or tiles (M3ETreemapChart),
 * with the biggest children listed beside it. Drilling in navigates to the child's own
 * space page, so Back and the breadcrumb work like folders do.
 */
Item {
    id: root

    required property var store
    property int paneIndex: 0

    readonly property var pane: {
        const t = root.store?.activeTab;
        if (!t || !t.panes || t.panes.length === 0)
            return null;
        return t.panes[Math.max(0, Math.min(root.paneIndex, t.panes.length - 1))];
    }
    readonly property string loc: {
        const p = root.pane;
        if (!p || !p.history || p.history.length === 0)
            return "";
        return String(p.history[Math.max(0, Math.min(p.idx ?? 0, p.history.length - 1))] || "");
    }
    readonly property string path: root.loc.startsWith("space:") ? root.loc.slice(6) : ""
    readonly property bool tiles: root.store?.spaceChart === "tiles"

    // Raw trees by scanned path. A child page starts from its subtree in the parent's
    // scan, so drilling in is instant; its own scan then adds the deeper ring.
    property var _trees: ({})
    property var current: null
    property bool loading: false
    property string error: ""
    property real freeBytes: 0
    property var hoveredNode: null
    property string hoveredListId: ""

    function _parentOf(p: string): string {
        const sl = p.lastIndexOf("/");
        return sl <= 0 ? "/" : p.slice(0, sl);
    }

    // Child arrays parsed from JSON can come back as QML lists; copy to a JS array.
    function _kids(node): var {
        const out = [];
        const c = node?.children;
        for (let i = 0; i < (c?.length ?? 0); i++)
            out.push(c[i]);
        return out;
    }

    function _subtree(p: string): var {
        const exact = root._trees[p];
        if (exact)
            return exact;
        for (const k of Object.keys(root._trees)) {
            if (!(k === "/" ? p.startsWith("/") : p.startsWith(k + "/")))
                continue;
            let node = root._trees[k];
            while (node && String(node.id) !== p)
                node = root._kids(node).find(c => p === String(c.id) || p.startsWith(String(c.id) + "/"));
            if (node && root._kids(node).length > 0)
                return node;
        }
        return null;
    }

    function _decorate(raw): var {
        // Colours are dealt here, not by the helper, so a subtree taken from a
        // parent's scan gets its own palette rather than one inherited hue.
        const hues = ["primary", "tertiary", "blue", "amber", "violet", "rose", "secondary"];
        const paint = (node, hue) => {
            const rest = String(node.id) === "__rest";
            const tok = FileManagerStyle.hueTokens(hue);
            return {
                id: String(node.id ?? ""),
                name: rest ? Translation.tr("Smaller items") : String(node.name ?? ""),
                size: Number(node.size || 0),
                isDir: !!node.isDir,
                color: rest ? FileManagerStyle.colOutline : tok.accent,
                container: rest ? FileManagerStyle.colSurfaceHighest : tok.container,
                onContainer: rest ? FileManagerStyle.colOnSurfaceVariant : tok.onContainer,
                children: root._kids(node).map(c => paint(c, hue))
            };
        };
        const kids = root._kids(raw).map((c, i) => paint(c, hues[i % hues.length]));
        return {
            id: String(raw.id ?? root.path),
            name: root.store.locationLabel(root.path),
            size: Number(raw.size || 0),
            isDir: true,
            children: kids
        };
    }

    function load(force: bool): void {
        const p = root.path;
        if (!p)
            return;
        root.error = "";
        root.hoveredNode = null;
        const cached = force ? null : root._subtree(p);
        root.current = cached ? root._decorate(cached) : null;
        root.loading = true;
        FileManagerService.scanFolderSpace(p, force, res => {
            if (p !== root.path)
                return;
            root.loading = false;
            if (!res || !res.ok || !res.tree) {
                root.error = String(res?.error || Translation.tr("Could not measure this folder"));
                return;
            }
            const next = Object.assign({}, root._trees);
            next[p] = res.tree;
            root._trees = next;
            root.freeBytes = Number(res.free || 0);
            root.current = root._decorate(res.tree);
        });
    }

    function openSpace(p: string): void {
        root.store.navigate("space:" + p, root.paneIndex);
    }

    function activate(node): void {
        if (!node || node.id === "__rest")
            return;
        if (node.isDir)
            root.openSpace(node.id);
        else
            root.store.revealItem(node.id, false);
    }

    onPathChanged: root.load(false)
    Component.onCompleted: {
        root.load(false);
        root.forceActiveFocus();
    }
    // Leaving mid-scan (Back, another tab) must not leave a big `du` running.
    Component.onDestruction: if (root.loading) FileManagerService.cancelFolderSpace()

    focus: true
    Keys.onEscapePressed: root.store.back(root.paneIndex)

    readonly property var crumbs: {
        const p = root.path;
        if (!p)
            return [];
        const home = root.store.homePath;
        const out = [];
        let base = "/";
        let rest = p;
        if (p === home || p.startsWith(home + "/")) {
            base = home;
            rest = p.slice(home.length);
        }
        out.push({ path: base, name: root.store.locationLabel(base) });
        let acc = base === "/" ? "" : base;
        for (const seg of rest.split("/").filter(s => s.length > 0)) {
            acc += "/" + seg;
            out.push({ path: acc, name: seg });
        }
        return out;
    }

    readonly property string summary: {
        const n = root.hoveredNode;
        const f = root.current;
        if (n && f && f.size > 0)
            return `${n.name} · ${Fmt.fmtSize(n.size, 1)} · ${Math.round(n.size / f.size * 100)}%`;
        if (!f)
            return root.loading ? Translation.tr("Measuring…") : "";
        const parts = [Fmt.fmtSize(f.size, 1)];
        if (root.freeBytes > 0)
            parts.push(Translation.tr("%1 free on this drive").arg(Fmt.fmtSize(root.freeBytes, 0)));
        if (root.loading)
            parts.push(Translation.tr("measuring deeper…"));
        return parts.join(" · ");
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: 28
        anchors.rightMargin: 28
        anchors.topMargin: 24
        anchors.bottomMargin: 20
        spacing: 14

        // ── Header: caption, folder name, summary · chart choice, rescan, open ──
        RowLayout {
            Layout.fillWidth: true
            spacing: 16

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                StyledText {
                    text: Translation.tr("SPACE IN FOLDER")
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesCaption
                    color: FileManagerStyle.colSubtext
                }

                StyledText {
                    Layout.fillWidth: true
                    elide: Text.ElideMiddle
                    text: root.store.locationLabel(root.path)
                    font.family: FileManagerStyle.fontTitle
                    font.pixelSize: 34
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesDisplay
                    color: FileManagerStyle.colOnSurface
                }

                StyledText {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: root.summary
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    font.variableAxes: FileManagerStyle.axesCondensed
                    color: FileManagerStyle.colOnSurfaceVariant
                }
            }

            Row {
                Layout.alignment: Qt.AlignBottom
                spacing: 6

                M3EChip {
                    anchors.verticalCenter: parent.verticalCenter
                    label: Translation.tr("Rings")
                    symbol: "donut_large"
                    selected: !root.tiles
                    onClicked: {
                        root.store.spaceChart = "rings";
                        root.store.scheduleSave();
                    }
                }

                M3EChip {
                    anchors.verticalCenter: parent.verticalCenter
                    label: Translation.tr("Tiles")
                    symbol: "dashboard"
                    selected: root.tiles
                    onClicked: {
                        root.store.spaceChart = "tiles";
                        root.store.scheduleSave();
                    }
                }

                RippleButton {
                    anchors.verticalCenter: parent.verticalCenter
                    implicitWidth: 36
                    implicitHeight: 36
                    buttonRadius: 18
                    padding: 0
                    colBackground: FileManagerStyle.colSurfaceContainer
                    colBackgroundHover: FileManagerStyle.colSurfaceHigh
                    onClicked: root.load(true)

                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: "refresh"
                        iconSize: 18
                        color: FileManagerStyle.colOnSurfaceVariant
                    }
                    StyledToolTip { text: Translation.tr("Measure again") }
                }

                RippleButtonWithIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    implicitHeight: 36
                    buttonRadius: 18
                    horizontalPadding: 14
                    colBackground: FileManagerStyle.colSecondaryContainer
                    colBackgroundHover: FileManagerStyle.colSecondaryContainerHover
                    colText: FileManagerStyle.colOnSecondaryContainer
                    materialIcon: "folder_open"
                    mainText: Translation.tr("Open folder")
                    onClicked: root.store.navigate(root.path, root.paneIndex)
                }
            }
        }

        // ── Breadcrumb: every segment is that folder's own space page ──
        Flow {
            Layout.fillWidth: true
            spacing: 2

            Repeater {
                model: root.crumbs

                delegate: Row {
                    id: crumb
                    required property var modelData
                    required property int index
                    readonly property bool current: index === root.crumbs.length - 1
                    spacing: 2

                    MaterialSymbol {
                        visible: crumb.index > 0
                        anchors.verticalCenter: parent.verticalCenter
                        text: "chevron_right"
                        iconSize: 16
                        color: FileManagerStyle.colSubtext
                    }

                    RippleButton {
                        implicitHeight: 28
                        implicitWidth: crumbTxt.implicitWidth + 20
                        buttonRadius: 14
                        padding: 0
                        colBackground: "transparent"
                        colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.08)
                        onClicked: if (!crumb.current) root.openSpace(crumb.modelData.path)

                        contentItem: StyledText {
                            id: crumbTxt
                            anchors.centerIn: parent
                            text: String(crumb.modelData.name)
                            font.pixelSize: 13
                            font.weight: crumb.current ? Font.Bold : Font.Medium
                            color: crumb.current ? FileManagerStyle.colOnSurface : FileManagerStyle.colOnSurfaceVariant
                        }
                    }
                }
            }
        }

        // ── Body: biggest-first list beside the chart; stacked when narrow ──
        GridLayout {
            id: body
            Layout.fillWidth: true
            Layout.fillHeight: true
            readonly property bool wide: root.width >= 760
            columns: wide ? 2 : 1
            columnSpacing: 12
            rowSpacing: 12

            Rectangle {
                id: listCard
                Layout.fillHeight: body.wide
                Layout.fillWidth: !body.wide
                Layout.preferredWidth: body.wide ? Math.max(260, Math.min(360, root.width * 0.3)) : -1
                Layout.preferredHeight: body.wide ? -1 : Math.min(240, listView.contentHeight + 16)
                radius: FileManagerStyle.radiusPane
                color: FileManagerStyle.colSurfaceContainer

                ListView {
                    id: listView
                    anchors.fill: parent
                    anchors.margins: 8
                    // Rows clip at the inset, which stays inside the card's rounded corners.
                    clip: true
                    spacing: 2
                    boundsBehavior: Flickable.StopAtBounds
                    model: root.current?.children ?? []
                    ScrollBar.vertical: StyledScrollBar {}

                    TouchpadScrollHandler {
                        flickable: listView
                    }

                    delegate: RippleButton {
                        id: row
                        required property var modelData
                        required property int index
                        readonly property bool first: index === 0
                        readonly property bool last: index === listView.count - 1
                        readonly property bool rest: modelData.id === "__rest"
                        readonly property real share: (root.current?.size ?? 0) > 0 ? modelData.size / root.current.size : 0

                        width: listView.width
                        implicitHeight: 52
                        padding: 0
                        // Grouped list: outer corners round, joins tight.
                        topLeftRadius: first ? FileManagerStyle.radiusLarge : Appearance.rounding.verysmall
                        topRightRadius: first ? FileManagerStyle.radiusLarge : Appearance.rounding.verysmall
                        bottomLeftRadius: last ? FileManagerStyle.radiusLarge : Appearance.rounding.verysmall
                        bottomRightRadius: last ? FileManagerStyle.radiusLarge : Appearance.rounding.verysmall
                        colBackground: FileManagerStyle.colSurfaceHigh
                        colBackgroundHover: row.rest ? FileManagerStyle.colSurfaceHigh : FileManagerStyle.colSurfaceHighest
                        pointingHandCursor: !row.rest
                        rippleEnabled: !row.rest
                        onHoveredChanged: {
                            if (hovered) {
                                root.hoveredListId = modelData.id;
                                root.hoveredNode = modelData;
                            } else if (root.hoveredListId === modelData.id) {
                                root.hoveredListId = "";
                                root.hoveredNode = null;
                            }
                        }
                        onClicked: root.activate(modelData)

                        contentItem: RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 12
                            spacing: 10

                            // Same colour pair as the node's tile, so list and chart read as one.
                            Rectangle {
                                implicitWidth: 32
                                implicitHeight: 32
                                radius: Appearance.rounding.verysmall
                                color: row.modelData.container

                                MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: row.rest ? "more_horiz" : (row.modelData.isDir ? "folder" : "draft")
                                    iconSize: 18
                                    fill: 1
                                    color: row.modelData.onContainer
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0

                                StyledText {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: String(row.modelData.name)
                                    font.pixelSize: 13
                                    font.weight: Font.Bold
                                    color: FileManagerStyle.colOnSurface
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: `${Fmt.fmtSize(row.modelData.size, 1)} · ${row.share < 0.01 ? "<1" : Math.round(row.share * 100)}%`
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    font.variableAxes: FileManagerStyle.axesCondensed
                                    color: FileManagerStyle.colOnSurfaceVariant
                                }
                            }
                        }
                    }
                }
            }

            Rectangle {
                id: chartCard
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: 280
                radius: FileManagerStyle.radiusPane
                color: FileManagerStyle.colSurfaceContainer

                M3ESunburstChart {
                    visible: !root.tiles && !!root.current && root.current.children.length > 0
                    anchors.centerIn: parent
                    readonly property real dim: Math.max(200, Math.min(chartCard.width, chartCard.height) - 32)
                    width: dim
                    height: dim
                    focusNode: root.current
                    rootIcon: "folder"
                    rootShape: MaterialShape.Shape.Cookie7Sided
                    atRoot: root.path === "/"
                    drillAnyFolder: true
                    externalHoverId: root.hoveredListId
                    onNodeHovered: node => root.hoveredNode = node
                    onDrillDown: node => root.activate(node)
                    onGoUp: root.openSpace(root._parentOf(root.path))
                }

                M3ETreemapChart {
                    visible: root.tiles && !!root.current && root.current.children.length > 0
                    anchors.fill: parent
                    anchors.margins: 12
                    focusNode: root.current
                    externalHoverId: root.hoveredListId
                    onNodeHovered: node => root.hoveredNode = node
                    onDrillDown: node => root.activate(node)
                }

                // First scan with nothing cached yet
                Column {
                    visible: root.loading && !root.current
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
                        elide: Text.ElideMiddle
                        text: Translation.tr("Measuring %1…").arg(root.store.locationLabel(root.path))
                        font.pixelSize: 13
                        font.weight: Font.Medium
                        color: FileManagerStyle.colSubtext
                    }
                }

                // Failure, or a folder with nothing in it
                ColumnLayout {
                    visible: !root.loading && (root.error.length > 0 || (!!root.current && root.current.children.length === 0))
                    anchors.centerIn: parent
                    width: Math.min(parent.width - 48, 360)
                    spacing: 10

                    MaterialShapeWrappedMaterialSymbol {
                        Layout.alignment: Qt.AlignHCenter
                        shape: MaterialShape.Shape.SoftBurst
                        text: root.error.length > 0 ? "error" : "folder_open"
                        iconSize: 26
                        padding: 14
                        color: root.error.length > 0 ? FileManagerStyle.colErrorContainer : FileManagerStyle.colSurfaceHighest
                        colSymbol: root.error.length > 0 ? FileManagerStyle.colOnErrorContainer : FileManagerStyle.colOnSurfaceVariant
                    }

                    StyledText {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        text: root.error.length > 0 ? root.error : Translation.tr("This folder is empty")
                        font.pixelSize: 15
                        font.weight: Font.Bold
                        color: FileManagerStyle.colOnSurface
                    }

                    RippleButtonWithIcon {
                        visible: root.error.length > 0
                        Layout.alignment: Qt.AlignHCenter
                        implicitHeight: 40
                        buttonRadius: 20
                        horizontalPadding: 18
                        colBackground: FileManagerStyle.colSecondaryContainer
                        colBackgroundHover: FileManagerStyle.colSecondaryContainerHover
                        colText: FileManagerStyle.colOnSecondaryContainer
                        materialIcon: "refresh"
                        mainText: Translation.tr("Try again")
                        onClicked: root.load(true)
                    }
                }
            }
        }
    }
}
