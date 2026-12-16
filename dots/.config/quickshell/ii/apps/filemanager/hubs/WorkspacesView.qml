pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."
import "../FileManagerFormat.js" as Fmt
import "../views"

/**
 * Workspaces page matching Expressive File Manager's Workspaces.tsx.
 * Lets users group files from anywhere without moving them, organize tasks on
 * a Kanban board, and keep auto-saved notes per project/context.
 */
Item {
    id: root

    required property var store
    required property var menuHost
    property int paneIndex: 0

    readonly property var workspaces: root.store?.workspaces ?? []
    readonly property var selectedWs: {
        const sid = String(root.store?.wsSel ?? "");
        if (!sid)
            return null;
        for (let i = 0; i < root.workspaces.length; i++) {
            if (root.workspaces[i] && root.workspaces[i].id === sid)
                return root.workspaces[i];
        }
        return null;
    }

    function fileObjFromPath(p: string): var {
        const clean = String(p ?? "").replace(/\/+$/, "") || "/";
        const slash = clean.lastIndexOf("/");
        const name = slash >= 0 ? clean.slice(slash + 1) : clean;
        const parent = slash > 0 ? clean.slice(0, slash) : "/";
        const pSlash = parent.lastIndexOf("/");
        const parentName = pSlash >= 0 ? (parent.slice(pSlash + 1) || "/") : parent;
        const dot = name.lastIndexOf(".");
        const ext = dot > 0 ? name.slice(dot + 1).toLowerCase() : "";
        let isDir = ext === "" && name !== "Makefile" && name !== "Dockerfile" && name !== "LICENSE" && name !== "README";
        let kind = isDir ? "folder" : "text";
        if (!isDir) {
            if (["png", "jpg", "jpeg", "webp", "gif", "svg", "avif"].indexOf(ext) >= 0) kind = "image";
            else if (["mp4", "mkv", "webm", "mov", "avi"].indexOf(ext) >= 0) kind = "video";
            else if (["mp3", "flac", "ogg", "wav", "m4a"].indexOf(ext) >= 0) kind = "audio";
            else if (ext === "pdf") kind = "pdf";
            else if (["doc", "docx", "odt", "rtf"].indexOf(ext) >= 0) kind = "doc";
            else if (["xls", "xlsx", "csv", "ods"].indexOf(ext) >= 0) kind = "sheet";
            else if (["ppt", "pptx", "odp"].indexOf(ext) >= 0) kind = "slides";
            else if (["zip", "tar", "gz", "xz", "zst", "7z", "rar", "iso"].indexOf(ext) >= 0) kind = "archive";
            else if (["py", "js", "ts", "tsx", "jsx", "qml", "cpp", "c", "h", "rs", "go", "md", "json", "toml", "yaml", "yml", "sh", "lua", "css", "html"].indexOf(ext) >= 0) kind = "code";
        }
        return { path: clean, name: name, parent: parent, parentName: parentName, isDir: isDir, kind: kind, ext: ext };
    }

    function openLinkedFile(p: string): void {
        const obj = root.fileObjFromPath(p);
        if (obj.isDir) {
            root.store.navigate(obj.path, root.paneIndex);
        } else {
            FileManagerService.openWithDefault(obj.path);
        }
    }

    function revealLinkedFile(p: string): void {
        root.store.revealItem(p, false);
    }

    function _extractDropPaths(drop): var {
        const out = [];
        if (drop && drop.hasUrls && drop.urls) {
            for (let i = 0; i < drop.urls.length; i++) {
                let u = String(drop.urls[i] ?? "");
                if (u.startsWith("file://"))
                    u = decodeURIComponent(u.slice(7));
                if (u.startsWith("/"))
                    out.push(u);
            }
        }
        if (out.length === 0 && root.store?.dragActive && Array.isArray(root.store.dragPaths)) {
            for (let i = 0; i < root.store.dragPaths.length; i++)
                out.push(String(root.store.dragPaths[i]));
        }
        return out;
    }

    function openPrimaryTerminal(ws): void {
        const items = ws?.items ?? [];
        let dir = FileManagerService.homeDir || "/home";
        for (let i = 0; i < items.length; i++) {
            const obj = root.fileObjFromPath(String(items[i]));
            dir = obj.isDir ? obj.path : obj.parent;
            break;
        }
        FileManagerService.openInTerminal(dir);
        root.store.showToast(Translation.tr("Opened terminal in %1").arg(dir.split("/").pop() || dir), "terminal", "", null);
    }

    function openAppearanceMenu(anchorItem: Item, ws): void {
        if (!root.menuHost || !anchorItem || !ws)
            return;
        const hues = [
            { k: "blue", l: "Blue" }, { k: "amber", l: "Amber" },
            { k: "tertiary", l: "Teal" }, { k: "violet", l: "Violet" },
            { k: "rose", l: "Rose" }, { k: "primary", l: "Primary" }
        ];
        const icons = [
            { i: "workspaces", l: "Workspaces" }, { i: "inbox", l: "Inbox / Triage" },
            { i: "code_blocks", l: "Code / Git" }, { i: "school", l: "Study / Docs" },
            { i: "rocket_launch", l: "Launch" }, { i: "photo_library", l: "Media" },
            { i: "palette", l: "Design" }, { i: "folder_special", l: "Archive" }
        ];
        const g1 = hues.map(h => ({
            icon: ws.hue === h.k ? "check_circle" : "circle",
            label: Translation.tr("Color: %1").arg(h.l),
            onClick: () => root.store.patchWs(ws.id, { hue: h.k })
        }));
        const g2 = icons.map(ic => ({
            icon: ic.i,
            label: ic.l,
            checked: ws.icon === ic.i,
            onClick: () => root.store.patchWs(ws.id, { icon: ic.i })
        }));
        root.menuHost.openAtItem(anchorItem, [g1, g2], 230, "left");
    }

    function _fmtDueOffset(days: int): string {
        const d = new Date(Date.now() + days * 86400000);
        const months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
        return `${months[d.getMonth()]} ${d.getDate()}`;
    }

    function openCardMenu(anchorItem: Item, ws, col, card): void {
        if (!root.menuHost || !anchorItem || !ws || !card)
            return;
        const gDue = [
            { id: "dueToday", icon: "today", label: Translation.tr("Due today"), onClick: () => root.store.patchWsCard(ws.id, card.id, { due: root._fmtDueOffset(0) }) },
            { id: "dueTomorrow", icon: "event", label: Translation.tr("Due tomorrow"), onClick: () => root.store.patchWsCard(ws.id, card.id, { due: root._fmtDueOffset(1) }) },
            { id: "due3", icon: "date_range", label: Translation.tr("Due in 3 days"), onClick: () => root.store.patchWsCard(ws.id, card.id, { due: root._fmtDueOffset(3) }) },
            { id: "due7", icon: "calendar_month", label: Translation.tr("Due in 7 days"), onClick: () => root.store.patchWsCard(ws.id, card.id, { due: root._fmtDueOffset(7) }) }
        ];
        if (card.due)
            gDue.push({ id: "clearDue", icon: "event_busy", label: Translation.tr("Clear due date"), onClick: () => root.store.patchWsCard(ws.id, card.id, { due: "" }) });

        const curFiles = Array.isArray(card.files) ? card.files : [];
        const wsItems = (ws.items ?? []).filter(p => curFiles.indexOf(String(p)) < 0).slice(0, 6);
        const gAttach = wsItems.map(p => {
            const obj = root.fileObjFromPath(String(p));
            return {
                id: "attach:" + obj.path,
                icon: obj.isDir ? "folder" : "attach_file",
                label: Translation.tr("Attach %1").arg(obj.name),
                onClick: () => root.store.attachFilesToWsCard(ws.id, card.id, [obj.path])
            };
        });

        const gMove = (ws.columns ?? []).filter(c => c.id !== col.id).map(c => ({
            id: "move:" + c.id,
            icon: "arrow_forward",
            label: Translation.tr("Move to %1").arg(c.title),
            onClick: () => root.store.moveWsCard(ws.id, card.id, c.id)
        }));

        const entries = gDue.slice();
        if (gAttach.length > 0) entries.push({ id: "attach", items: gAttach });
        if (gMove.length > 0) entries.push({ id: "move", items: gMove });
        entries.push({ id: "remove", icon: "delete", label: Translation.tr("Delete task"), danger: true, onClick: () => root.store.deleteWsCard(ws.id, card.id) });
        root.menuHost.openContextAtItem("fileManagerTask", anchorItem, entries, { target: String(card.title ?? "") });
    }

    function openLinkedFileMenu(anchorItem: Item, ws, path: string): void {
        if (!root.menuHost || !anchorItem || !ws)
            return;
        const obj = root.fileObjFromPath(path);
        const g1 = [
            { id: "open", icon: obj.isDir ? "folder_open" : "open_in_new", label: Translation.tr("Open"), onClick: () => root.openLinkedFile(path) },
            { id: "reveal", icon: "my_location", label: Translation.tr("Reveal in folder"), onClick: () => root.revealLinkedFile(path) },
            { id: "newTab", icon: "tab", label: Translation.tr("Open folder in new tab"), onClick: () => root.store.newTab(obj.isDir ? obj.path : obj.parent) }
        ];
        const firstCol = (ws.columns ?? [])[0];
        const g2 = [];
        if (firstCol) {
            g2.push({
                id: "task",
                icon: "add_task",
                label: Translation.tr("Create task card with file"),
                onClick: () => root.store.addWsCardWithFiles(ws.id, firstCol.id, obj.name, [obj.path])
            });
        }
        g2.push({
            id: "remove",
            icon: "link_off",
            label: Translation.tr("Remove from workspace"),
            danger: true,
            onClick: () => root.store.removeFromWs(ws.id, path)
        });
        root.menuHost.openContextAtItem("fileManagerWorkspaceFile", anchorItem, g1.concat(g2), { target: path });
    }

    property string filesFilter: "all" // "all" | "folder" | "image" | "video" | "doc" | "code"

    property bool pickerOpen: false
    property string pickerDir: ""
    property string pickerQuery: ""
    property var pickerEntries: []
    property bool pickerLoading: false

    readonly property var filteredPickerEntries: {
        const list = root.pickerEntries ?? [];
        const q = root.pickerQuery.trim().toLowerCase();
        if (!q) return list;
        return list.filter(e => String(e?.name || "").toLowerCase().indexOf(q) >= 0);
    }

    function openNewWsMenu(anchorItem: Item): void {
        if (!root.menuHost || !anchorItem)
            return;
        const g1 = [
            { icon: "add", label: Translation.tr("Blank workspace"), onClick: () => root.store.addWs(root.paneIndex) }
        ];
        const g2 = [
            { icon: "code_blocks", label: Translation.tr("Preset: Active Projects"), onClick: () => root.store.addWsPreset("ws-projects", root.paneIndex) },
            { icon: "inbox", label: Translation.tr("Preset: Downloads Triage"), onClick: () => root.store.addWsPreset("ws-downloads", root.paneIndex) },
            { icon: "school", label: Translation.tr("Preset: Documents & Study"), onClick: () => root.store.addWsPreset("ws-docs", root.paneIndex) }
        ];
        root.menuHost.openAtItem(anchorItem, [g1, g2], 260, "right");
    }

    function loadPickerDir(dir: string): void {
        const target = String(dir || FileManagerService.homeDir || "/home");
        root.pickerDir = target;
        root.pickerQuery = "";
        root.pickerLoading = true;
        FileManagerService.listDir(target, false, res => {
            root.pickerLoading = false;
            root.pickerEntries = (res && res.ok && Array.isArray(res.items)) ? res.items : [];
        });
    }

    function openFilePicker(): void {
        root.pickerOpen = !root.pickerOpen;
        if (root.pickerOpen) {
            root.loadPickerDir(root.pickerDir || FileManagerService.homeDir || "/home");
        }
    }

    // Whole-workspace DropArea: drop files from split pane or external apps to link them
    DropArea {
        id: wsPageDropArea
        anchors.fill: parent
        enabled: !!root.selectedWs
        z: 1
        onDropped: drop => {
            const paths = root._extractDropPaths(drop);
            if (paths.length > 0 && root.selectedWs) {
                root.store.addToWs(root.selectedWs.id, paths);
                root.store.internalDropHandled = true;
                drop.accept();
            }
        }
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        Flickable {
            id: wsFlick
            Layout.fillWidth: true
            Layout.fillHeight: true
        contentWidth: width
        contentHeight: (root.selectedWs ? wsDetailCol.implicitHeight : wsOverviewCol.implicitHeight) + 80
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        TouchpadScrollHandler {
            flickable: wsFlick
        }

        ScrollBar.vertical: StyledScrollBar {}

        // ═════════════════════════════════════════════════════════════════
        // 1. OVERVIEW (All workspaces)
        // ═════════════════════════════════════════════════════════════════
        ColumnLayout {
            id: wsOverviewCol
            visible: !root.selectedWs
            width: wsFlick.width
            spacing: 0

            // Header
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
                        text: Translation.tr("PROJECTS & CONTEXTS")
                        font.pixelSize: 11
                        font.weight: Font.Bold
                        font.variableAxes: FileManagerStyle.axesCaption
                        color: FileManagerStyle.colSubtext
                    }

                    StyledText {
                        text: Translation.tr("Workspaces")
                        font.family: FileManagerStyle.fontTitle
                        font.pixelSize: 42
                        font.weight: Font.Bold
                        font.variableAxes: FileManagerStyle.axesDisplay
                        color: FileManagerStyle.colOnSurface
                    }

                    StyledText {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: Translation.tr("Group files from anywhere without moving them — plus a board and notes for each context.")
                        font.pixelSize: 13
                        color: FileManagerStyle.colSubtext
                    }
                }

                RippleButton {
                    id: newWsBtn
                    Layout.alignment: Qt.AlignBottom
                    implicitHeight: 46
                    implicitWidth: newWsRow.implicitWidth + 36
                    buttonRadius: 23
                    padding: 0
                    colBackground: FileManagerStyle.colPrimary
                    colBackgroundHover: FileManagerStyle.colPrimaryHover
                    onClicked: root.openNewWsMenu(newWsBtn)

                    contentItem: Item {
                        anchors.fill: parent
                        Row {
                            id: newWsRow
                            anchors.centerIn: parent
                            spacing: 6
                            MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "add"; iconSize: 20; color: FileManagerStyle.colOnPrimary }
                            StyledText { anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("New workspace"); font.pixelSize: 14; font.weight: Font.Bold; font.variableAxes: FileManagerStyle.axesRound; color: FileManagerStyle.colOnPrimary }
                            MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "keyboard_arrow_down"; iconSize: 18; color: FileManagerStyle.colOnPrimary }
                        }
                    }
                }
            }

            // Responsive card grid (uniformCellWidths ensures + New workspace wraps cleanly onto row 2)
            GridLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 28
                Layout.rightMargin: 28
                Layout.topMargin: 24
                readonly property int cols: Math.max(1, Math.floor((wsFlick.width - 56 + 12) / 360))
                columns: cols
                uniformCellWidths: true
                columnSpacing: 12
                rowSpacing: 12

                Repeater {
                    model: root.workspaces

                    delegate: RippleButton {
                        id: wsCard
                        required property var modelData
                        readonly property var hue: FileManagerStyle.hueTokens(String(modelData.hue || "blue"))
                        readonly property var items: modelData.items ?? []
                        readonly property var colsList: modelData.columns ?? []
                        readonly property int totalCards: {
                            let c = 0;
                            for (let i = 0; i < colsList.length; i++)
                                c += (colsList[i]?.cards ?? []).length;
                            return c;
                        }
                        readonly property int doneCards: {
                            let d = 0;
                            for (let i = 0; i < colsList.length; i++) {
                                const cs = colsList[i]?.cards ?? [];
                                for (let j = 0; j < cs.length; j++)
                                    if (cs[j]?.done) d++;
                            }
                            return d;
                        }

                        Layout.fillWidth: true
                        implicitHeight: 250
                        buttonRadius: Math.round(28 * Appearance.rounding.scale)
                        padding: 0
                        colBackground: FileManagerStyle.colSurfaceContainer
                        colBackgroundHover: FileManagerStyle.colSurfaceHigh
                        onClicked: root.store.openWs(String(modelData.id), root.paneIndex)

                        contentItem: Item {
                            anchors.fill: parent

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 20
                                spacing: 12

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12

                                    MaterialShapeWrappedMaterialSymbol {
                                        shape: MaterialShape.Shape.Cookie6Sided
                                        text: String(wsCard.modelData.icon || "workspaces")
                                        iconSize: 22
                                        padding: 11
                                        color: wsCard.hue.container
                                        colSymbol: wsCard.hue.onContainer
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        StyledText {
                                            Layout.fillWidth: true
                                            elide: Text.ElideRight
                                            text: String(wsCard.modelData.name || Translation.tr("Workspace"))
                                            font.family: FileManagerStyle.fontTitle
                                            font.pixelSize: 21
                                            font.weight: Font.Bold
                                            font.variableAxes: FileManagerStyle.axesDisplay
                                            color: FileManagerStyle.colOnSurface
                                        }
                                        StyledText {
                                            Layout.fillWidth: true
                                            elide: Text.ElideRight
                                            text: String(wsCard.modelData.desc || "")
                                            font.pixelSize: 12
                                            color: FileManagerStyle.colSubtext
                                        }
                                    }
                                }

                                // Up to 6 mini file thumbnails
                                Row {
                                    spacing: 5
                                    Repeater {
                                        model: wsCard.items.slice(0, 6)
                                        delegate: FileThumb {
                                            required property var modelData
                                            width: 40
                                            height: 40
                                            radius: 12
                                            item: root.fileObjFromPath(String(modelData))
                                            thumbBucket: 128
                                        }
                                    }
                                }

                                StyledText {
                                    visible: wsCard.items.length === 0
                                    text: Translation.tr("No linked files yet")
                                    font.pixelSize: 12
                                    color: FileManagerStyle.colSubtext
                                }

                                Item { Layout.fillHeight: true }

                                // Segmented Kanban progress bar + done/total digits
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10

                                    RowLayout {
                                        Layout.fillWidth: true
                                        implicitHeight: 8
                                        spacing: 3

                                        Repeater {
                                            model: wsCard.colsList
                                            delegate: Rectangle {
                                                required property var modelData
                                                required property int index
                                                Layout.fillWidth: true
                                                Layout.preferredWidth: Math.max(1, (modelData.cards ?? []).length * 10)
                                                implicitHeight: 8
                                                radius: 4
                                                color: index === (wsCard.colsList.length - 1)
                                                    ? FileManagerStyle.colPrimary
                                                    : (index === 0 ? FileManagerStyle.colSurfaceHighest : FileManagerStyle.colAmber)
                                            }
                                        }
                                    }

                                    StyledText {
                                        text: `${wsCard.doneCards}/${wsCard.totalCards}`
                                        font.pixelSize: 18
                                        font.weight: Font.Bold
                                        font.variableAxes: FileManagerStyle.axesDigits
                                        color: FileManagerStyle.colOnSurface
                                    }
                                }
                            }
                        }
                    }
                }

                // Dashed "+ New workspace" card (Workspaces.tsx:85-91)
                Item {
                    Layout.fillWidth: true
                    implicitHeight: 250

                    DashedBorder {
                        anchors.fill: parent
                        radius: Math.round(28 * Appearance.rounding.scale)
                        borderWidth: 2
                        color: Qt.alpha(FileManagerStyle.colOutline, 0.5)
                        dashLength: 7
                        gapLength: 5
                    }

                    RippleButton {
                        anchors.fill: parent
                        buttonRadius: Math.round(28 * Appearance.rounding.scale)
                        colBackground: "transparent"
                        colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.04)
                        onClicked: root.store.addWs(root.paneIndex)

                        contentItem: Item {
                            anchors.fill: parent
                            Column {
                                anchors.centerIn: parent
                                spacing: 12
                                MaterialShapeWrappedMaterialSymbol {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    shape: MaterialShape.Shape.Cookie12Sided
                                    text: "add"
                                    iconSize: 30
                                    padding: 17
                                    color: FileManagerStyle.colSecondaryContainer
                                    colSymbol: FileManagerStyle.colOnSecondaryContainer
                                }
                                StyledText {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: Translation.tr("New workspace")
                                    font.pixelSize: 15
                                    font.weight: Font.Bold
                                    font.variableAxes: FileManagerStyle.axesRound
                                    color: FileManagerStyle.colOnSurface
                                }
                            }
                        }
                    }
                }
            }
        }

        // ═════════════════════════════════════════════════════════════════
        // 2. WORKSPACE DETAIL PAGE (Kanban + Linked Files + Notes)
        // ═════════════════════════════════════════════════════════════════
        ColumnLayout {
            id: wsDetailCol
            visible: !!root.selectedWs
            width: wsFlick.width
            spacing: 0

            readonly property var ws: root.selectedWs
            readonly property var hue: FileManagerStyle.hueTokens(String(ws?.hue ?? "blue"))
            readonly property var wsStats: {
                const cols = ws?.columns ?? [];
                let totalCards = 0, doneCards = 0;
                for (let i = 0; i < cols.length; i++) {
                    const cs = cols[i]?.cards ?? [];
                    totalCards += cs.length;
                    for (let j = 0; j < cs.length; j++)
                        if (cs[j]?.done) doneCards++;
                }
                const items = ws?.items ?? [];
                const folderSet = {};
                let folderCount = 0;
                for (let i = 0; i < items.length; i++) {
                    const obj = root.fileObjFromPath(String(items[i]));
                    const key = obj.isDir ? obj.path : obj.parent;
                    if (!folderSet[key]) { folderSet[key] = true; folderCount++; }
                }
                return { totalCards: totalCards, doneCards: doneCards, folderCount: folderCount };
            }

            // Header
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 28
                Layout.rightMargin: 28
                Layout.topMargin: 20
                spacing: 14

                RippleButton {
                    Layout.alignment: Qt.AlignTop
                    Layout.topMargin: 4
                    implicitWidth: 40
                    implicitHeight: 40
                    buttonRadius: 20
                    padding: 0
                    colBackground: "transparent"
                    colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.08)
                    onClicked: root.store.openWs("", root.paneIndex)
                    contentItem: MaterialSymbol { anchors.centerIn: parent; text: "arrow_back"; iconSize: 20; color: FileManagerStyle.colOnSurface }
                    StyledToolTip { text: Translation.tr("All workspaces") }
                }

                RippleButton {
                    id: wsIconBtn
                    Layout.alignment: Qt.AlignTop
                    implicitWidth: 52
                    implicitHeight: 52
                    buttonRadius: 26
                    padding: 0
                    colBackground: "transparent"
                    colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.06)
                    onClicked: root.openAppearanceMenu(wsIconBtn, wsDetailCol.ws)
                    contentItem: MaterialShapeWrappedMaterialSymbol {
                        anchors.centerIn: parent
                        shape: MaterialShape.Shape.Cookie6Sided
                        text: String(wsDetailCol.ws?.icon ?? "workspaces")
                        iconSize: 26
                        padding: 13
                        color: wsDetailCol.hue.container
                        colSymbol: wsDetailCol.hue.onContainer
                    }
                    StyledToolTip { text: Translation.tr("Customize icon & color") }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    TextInput {
                        Layout.fillWidth: true
                        text: String(wsDetailCol.ws?.name ?? "")
                        font.family: FileManagerStyle.fontTitle
                        font.pixelSize: 32
                        font.weight: Font.Bold
                        color: FileManagerStyle.colOnSurface
                        selectionColor: FileManagerStyle.colPrimaryContainer
                        selectedTextColor: FileManagerStyle.colOnPrimaryContainer
                        clip: true
                        onEditingFinished: if (wsDetailCol.ws) root.store.patchWs(wsDetailCol.ws.id, { name: text.trim() || wsDetailCol.ws.name })
                    }

                    TextInput {
                        Layout.fillWidth: true
                        text: String(wsDetailCol.ws?.desc ?? "")
                        font.family: FileManagerStyle.fontMain
                        font.pixelSize: 13
                        color: FileManagerStyle.colOnSurfaceVariant
                        selectionColor: FileManagerStyle.colPrimaryContainer
                        selectedTextColor: FileManagerStyle.colOnPrimaryContainer
                        clip: true
                        onEditingFinished: if (wsDetailCol.ws) root.store.patchWs(wsDetailCol.ws.id, { desc: text })
                    }

                    StyledText {
                        text: `${(wsDetailCol.ws?.items ?? []).length} ${Translation.tr("items")} · ${wsDetailCol.wsStats.folderCount} ${Translation.tr("folders")} · ${wsDetailCol.wsStats.doneCards}/${wsDetailCol.wsStats.totalCards} ${Translation.tr("done")}`
                        font.pixelSize: 12
                        color: FileManagerStyle.colSubtext
                    }
                }

                // Quick context actions: Open all folders in tabs + Open in terminal
                RippleButton {
                    Layout.alignment: Qt.AlignTop
                    implicitHeight: 40
                    implicitWidth: openTabsRow.implicitWidth + 24
                    buttonRadius: 20
                    padding: 0
                    colBackground: FileManagerStyle.colSurfaceContainer
                    colBackgroundHover: FileManagerStyle.colSurfaceHigh
                    onClicked: if (wsDetailCol.ws) root.store.openWorkspaceFoldersInTabs(wsDetailCol.ws.id)
                    contentItem: Row {
                        id: openTabsRow
                        anchors.centerIn: parent
                        spacing: 6
                        MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "tab"; iconSize: 17; color: FileManagerStyle.colOnSurface }
                        StyledText { anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("Open tabs"); font.pixelSize: 12; font.weight: Font.Bold; color: FileManagerStyle.colOnSurface }
                    }
                    StyledToolTip { text: Translation.tr("Open linked folders in new tabs") }
                }

                RippleButton {
                    Layout.alignment: Qt.AlignTop
                    implicitWidth: 40
                    implicitHeight: 40
                    buttonRadius: 20
                    padding: 0
                    colBackground: FileManagerStyle.colSurfaceContainer
                    colBackgroundHover: FileManagerStyle.colSurfaceHigh
                    onClicked: root.openPrimaryTerminal(wsDetailCol.ws)
                    contentItem: MaterialSymbol { anchors.centerIn: parent; text: "terminal"; iconSize: 19; color: FileManagerStyle.colOnSurface }
                    StyledToolTip { text: Translation.tr("Open terminal in workspace") }
                }

                RippleButton {
                    id: addFilesBtn
                    Layout.alignment: Qt.AlignTop
                    implicitHeight: 40
                    implicitWidth: addFilesRow.implicitWidth + 28
                    buttonRadius: 20
                    padding: 0
                    colBackground: root.pickerOpen ? FileManagerStyle.colPrimary : FileManagerStyle.colSecondaryContainer
                    colBackgroundHover: root.pickerOpen ? FileManagerStyle.colPrimaryHover : FileManagerStyle.colSecondaryContainerHover
                    onClicked: root.openFilePicker()

                    contentItem: Item {
                        anchors.fill: parent
                        Row {
                            id: addFilesRow
                            anchors.centerIn: parent
                            spacing: 6
                            MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: root.pickerOpen ? "close" : "note_stack_add"; iconSize: 18; color: root.pickerOpen ? FileManagerStyle.colOnPrimary : FileManagerStyle.colOnSecondaryContainer }
                            StyledText { anchors.verticalCenter: parent.verticalCenter; text: root.pickerOpen ? Translation.tr("Done") : Translation.tr("Add files"); font.pixelSize: 13; font.weight: Font.Bold; color: root.pickerOpen ? FileManagerStyle.colOnPrimary : FileManagerStyle.colOnSecondaryContainer }
                        }
                    }
                }

                RippleButton {
                    Layout.alignment: Qt.AlignTop
                    implicitWidth: 40
                    implicitHeight: 40
                    buttonRadius: 20
                    padding: 0
                    colBackground: "transparent"
                    colBackgroundHover: FileManagerStyle.colErrorContainer
                    onClicked: if (wsDetailCol.ws) root.store.deleteWs(wsDetailCol.ws.id)
                    contentItem: MaterialSymbol { anchors.centerIn: parent; text: "delete"; iconSize: 20; color: FileManagerStyle.colOnSurfaceVariant }
                    StyledToolTip { text: Translation.tr("Delete workspace") }
                }
            }

            // ── Kanban Board (Workspaces.tsx:151-257 + Drag & Add Column) ────
            Flickable {
                id: kanbanFlick
                Layout.fillWidth: true
                Layout.topMargin: 16
                Layout.leftMargin: 28
                Layout.rightMargin: 28
                implicitHeight: Math.max(180, kanbanRow.implicitHeight + 12)
                contentWidth: kanbanRow.implicitWidth
                contentHeight: height
                interactive: !kanbanRow.draggingActive
                clip: true

                Row {
                    id: kanbanRow
                    spacing: 12

                    property string dragCardId: ""
                    property string dragCardTitle: ""
                    property string dragFromColId: ""
                    property string dragOverColId: ""
                    property real dragX: 0
                    property real dragY: 0
                    readonly property bool draggingActive: dragCardId.length > 0

                    function resolveColAt(rowX: real): string {
                        const cols = wsDetailCol.ws?.columns ?? [];
                        const stride = 260 + kanbanRow.spacing;
                        const idx = Math.floor(rowX / stride);
                        if (idx >= 0 && idx < cols.length)
                            return String(cols[idx].id ?? "");
                        return "";
                    }

                    function endDrag(commit: bool): void {
                        const cid = kanbanRow.dragCardId;
                        const fromId = kanbanRow.dragFromColId;
                        const toId = kanbanRow.dragOverColId;
                        kanbanRow.dragCardId = "";
                        kanbanRow.dragCardTitle = "";
                        kanbanRow.dragFromColId = "";
                        kanbanRow.dragOverColId = "";
                        if (commit && cid && toId && toId !== fromId && wsDetailCol.ws)
                            root.store.moveWsCard(wsDetailCol.ws.id, cid, toId);
                    }

                    Repeater {
                        model: wsDetailCol.ws?.columns ?? []

                        delegate: Rectangle {
                            id: colBox
                            required property var modelData
                            required property int index
                            readonly property var colsArr: wsDetailCol.ws?.columns ?? []
                            readonly property bool isDropTarget: kanbanRow.draggingActive
                                && kanbanRow.dragOverColId === String(colBox.modelData.id ?? "")
                                && kanbanRow.dragFromColId !== String(colBox.modelData.id ?? "")

                            width: 260
                            implicitHeight: colContent.implicitHeight + 20
                            radius: Math.round(26 * Appearance.rounding.scale)
                            color: colBox.isDropTarget ? FileManagerStyle.colPrimaryContainer : FileManagerStyle.colSurfaceContainer
                            clip: true

                            Behavior on color {
                                enabled: !FileManagerStyle.reducedMotion
                                ColorAnimation { duration: 140 }
                            }

                            ColumnLayout {
                                id: colContent
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 10
                                spacing: 8

                                // Column header
                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 8
                                    Layout.rightMargin: 4
                                    spacing: 8

                                    Rectangle {
                                        width: 10
                                        height: 10
                                        radius: 5
                                        color: colBox.index === (colBox.colsArr.length - 1)
                                            ? FileManagerStyle.colPrimary
                                            : (colBox.index === 0 ? FileManagerStyle.colOutline : FileManagerStyle.colAmber)
                                    }

                                    TextInput {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: String(colBox.modelData.title || "")
                                        font.family: FileManagerStyle.fontMain
                                        font.pixelSize: 14
                                        font.weight: Font.Bold
                                        font.variableAxes: FileManagerStyle.axesRound
                                        color: colBox.isDropTarget ? FileManagerStyle.colOnPrimaryContainer : FileManagerStyle.colOnSurface
                                        selectionColor: FileManagerStyle.colPrimaryContainer
                                        selectedTextColor: FileManagerStyle.colOnPrimaryContainer
                                        clip: true
                                        onEditingFinished: if (wsDetailCol.ws) root.store.renameWsColumn(wsDetailCol.ws.id, colBox.modelData.id, text)
                                    }

                                    StyledText {
                                        text: String((colBox.modelData.cards ?? []).length)
                                        font.pixelSize: 18
                                        font.weight: Font.Bold
                                        font.variableAxes: FileManagerStyle.axesDigits
                                        color: colBox.isDropTarget ? FileManagerStyle.colOnPrimaryContainer : FileManagerStyle.colSubtext
                                    }

                                    RippleButton {
                                        visible: colBox.colsArr.length > 1
                                        implicitWidth: 24
                                        implicitHeight: 24
                                        buttonRadius: 12
                                        padding: 0
                                        colBackground: "transparent"
                                        colBackgroundHover: FileManagerStyle.colErrorContainer
                                        onClicked: if (wsDetailCol.ws) root.store.deleteWsColumn(wsDetailCol.ws.id, colBox.modelData.id)
                                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: "close"; iconSize: 14; color: colBox.isDropTarget ? FileManagerStyle.colOnPrimaryContainer : FileManagerStyle.colSubtext }
                                        StyledToolTip { text: Translation.tr("Remove column") }
                                    }
                                }

                                // Cards
                                Repeater {
                                    model: colBox.modelData.cards ?? []

                                    delegate: Rectangle {
                                        id: cardRect
                                        required property var modelData
                                        readonly property bool isBeingDragged: kanbanRow.dragCardId === String(cardRect.modelData.id ?? "")

                                        Layout.fillWidth: true
                                        implicitHeight: cardInner.implicitHeight + 22
                                        radius: Math.round(18 * Appearance.rounding.scale)
                                        color: FileManagerStyle.colSurfaceHigh
                                        opacity: cardRect.isBeingDragged ? 0.35 : 1.0
                                        clip: true

                                        // Drag handler on the card surface (behind interactive buttons)
                                        MouseArea {
                                            id: cardDragArea
                                            anchors.fill: parent
                                            acceptedButtons: Qt.LeftButton
                                            cursorShape: kanbanRow.draggingActive ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                                            property real startX: 0
                                            property real startY: 0
                                            property bool started: false

                                            onPressed: mouse => {
                                                startX = mouse.x;
                                                startY = mouse.y;
                                                started = false;
                                            }
                                            onPositionChanged: mouse => {
                                                if (!(mouse.buttons & Qt.LeftButton))
                                                    return;
                                                if (!started) {
                                                    const dx = mouse.x - startX;
                                                    const dy = mouse.y - startY;
                                                    if (dx * dx + dy * dy < 36)
                                                        return;
                                                    started = true;
                                                    kanbanRow.dragCardId = String(cardRect.modelData.id ?? "");
                                                    kanbanRow.dragCardTitle = String(cardRect.modelData.title ?? "");
                                                    kanbanRow.dragFromColId = String(colBox.modelData.id ?? "");
                                                }
                                                const pt = cardDragArea.mapToItem(kanbanRow, mouse.x, mouse.y);
                                                kanbanRow.dragX = pt.x;
                                                kanbanRow.dragY = pt.y;
                                                kanbanRow.dragOverColId = kanbanRow.resolveColAt(pt.x);
                                            }
                                            onReleased: {
                                                if (started)
                                                    kanbanRow.endDrag(true);
                                                started = false;
                                            }
                                            onCanceled: {
                                                if (started)
                                                    kanbanRow.endDrag(false);
                                                started = false;
                                            }
                                        }

                                        ColumnLayout {
                                            id: cardInner
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.top: parent.top
                                            anchors.margins: 11
                                            spacing: 8

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 8

                                                // Morphing done checkbox
                                                Item {
                                                    Layout.alignment: Qt.AlignTop
                                                    Layout.topMargin: 1
                                                    implicitWidth: 20
                                                    implicitHeight: 20

                                                    DashedBorder {
                                                        visible: !cardRect.modelData.done
                                                        anchors.fill: parent
                                                        radius: 10
                                                        borderWidth: 1
                                                        color: FileManagerStyle.colOutline
                                                    }

                                                    RippleButton {
                                                        anchors.fill: parent
                                                        buttonRadius: cardRect.modelData.done ? 7 : 10
                                                        padding: 0
                                                        colBackground: cardRect.modelData.done ? FileManagerStyle.colPrimary : "transparent"
                                                        colBackgroundHover: cardRect.modelData.done ? FileManagerStyle.colPrimaryHover : Qt.alpha(FileManagerStyle.colOnSurface, 0.08)
                                                        onClicked: if (wsDetailCol.ws) root.store.patchWsCard(wsDetailCol.ws.id, cardRect.modelData.id, { done: !cardRect.modelData.done })
                                                        contentItem: MaterialSymbol {
                                                            visible: !!cardRect.modelData.done
                                                            anchors.centerIn: parent
                                                            text: "check"
                                                            iconSize: 14
                                                            color: FileManagerStyle.colOnPrimary
                                                        }
                                                    }
                                                }

                                                StyledText {
                                                    Layout.fillWidth: true
                                                    Layout.minimumWidth: 0
                                                    wrapMode: Text.WrapAnywhere
                                                    maximumLineCount: 3
                                                    elide: Text.ElideRight
                                                    text: String(cardRect.modelData.title || "")
                                                    font.pixelSize: 13
                                                    font.weight: Font.DemiBold
                                                    font.strikeout: !!cardRect.modelData.done
                                                    color: cardRect.modelData.done ? FileManagerStyle.colSubtext : FileManagerStyle.colOnSurface
                                                }
                                            }

                                            // Attached files inside the Kanban card (Workspaces.tsx:219-228)
                                            ColumnLayout {
                                                visible: Array.isArray(cardRect.modelData.files) && cardRect.modelData.files.length > 0
                                                Layout.fillWidth: true
                                                spacing: 4

                                                Repeater {
                                                    model: Array.isArray(cardRect.modelData.files) ? cardRect.modelData.files : []
                                                    delegate: Rectangle {
                                                        id: cardFileRow
                                                        required property var modelData
                                                        readonly property var fObj: root.fileObjFromPath(String(modelData))
                                                        Layout.fillWidth: true
                                                        implicitHeight: 28
                                                        radius: 10
                                                        color: FileManagerStyle.colSurfaceHighest

                                                        RowLayout {
                                                            anchors.fill: parent
                                                            anchors.leftMargin: 6
                                                            anchors.rightMargin: 4
                                                            spacing: 6

                                                            MaterialSymbol {
                                                                text: Fmt.iconForItem(cardFileRow.fObj)
                                                                iconSize: 15
                                                                color: cardFileRow.fObj.isDir ? FileManagerStyle.colPrimary : FileManagerStyle.colOnSurfaceVariant
                                                            }

                                                            StyledText {
                                                                Layout.fillWidth: true
                                                                Layout.minimumWidth: 0
                                                                elide: Text.ElideMiddle
                                                                text: cardFileRow.fObj.name
                                                                font.pixelSize: 11
                                                                font.weight: Font.Medium
                                                                color: FileManagerStyle.colOnSurface
                                                            }

                                                            RippleButton {
                                                                implicitWidth: 20
                                                                implicitHeight: 20
                                                                buttonRadius: 10
                                                                padding: 0
                                                                colBackground: "transparent"
                                                                colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.12)
                                                                onClicked: root.openLinkedFile(cardFileRow.fObj.path)
                                                                contentItem: MaterialSymbol { anchors.centerIn: parent; text: "open_in_new"; iconSize: 12; color: FileManagerStyle.colSubtext }
                                                                StyledToolTip { text: Translation.tr("Open") }
                                                            }

                                                            RippleButton {
                                                                implicitWidth: 20
                                                                implicitHeight: 20
                                                                buttonRadius: 10
                                                                padding: 0
                                                                colBackground: "transparent"
                                                                colBackgroundHover: FileManagerStyle.colErrorContainer
                                                                onClicked: if (wsDetailCol.ws) root.store.detachFileFromWsCard(wsDetailCol.ws.id, cardRect.modelData.id, cardFileRow.fObj.path)
                                                                contentItem: MaterialSymbol { anchors.centerIn: parent; text: "close"; iconSize: 12; color: FileManagerStyle.colSubtext }
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                            // Due date pill (Workspaces.tsx:229-234)
                                            Rectangle {
                                                visible: String(cardRect.modelData.due || "").length > 0
                                                implicitHeight: 22
                                                implicitWidth: duePillRow.implicitWidth + 14
                                                radius: 11
                                                color: FileManagerStyle.colAmberContainer

                                                Row {
                                                    id: duePillRow
                                                    anchors.centerIn: parent
                                                    spacing: 4
                                                    MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "event"; iconSize: 13; color: FileManagerStyle.colOnAmberContainer }
                                                    StyledText { anchors.verticalCenter: parent.verticalCenter; text: String(cardRect.modelData.due || ""); font.pixelSize: 11; font.weight: Font.Bold; color: FileManagerStyle.colOnAmberContainer }
                                                }
                                            }

                                            // Move column left/right + card actions menu (due, attach, move, delete)
                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 4

                                                RippleButton {
                                                    visible: colBox.index > 0
                                                    implicitWidth: 24
                                                    implicitHeight: 24
                                                    buttonRadius: 12
                                                    padding: 0
                                                    colBackground: "transparent"
                                                    colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.10)
                                                    onClicked: {
                                                        const prevCol = colBox.colsArr[colBox.index - 1];
                                                        if (wsDetailCol.ws && prevCol)
                                                            root.store.moveWsCard(wsDetailCol.ws.id, cardRect.modelData.id, prevCol.id);
                                                    }
                                                    contentItem: MaterialSymbol { anchors.centerIn: parent; text: "chevron_left"; iconSize: 16; color: FileManagerStyle.colSubtext }
                                                    StyledToolTip { text: Translation.tr("Move left") }
                                                }

                                                RippleButton {
                                                    visible: colBox.index < (colBox.colsArr.length - 1)
                                                    implicitWidth: 24
                                                    implicitHeight: 24
                                                    buttonRadius: 12
                                                    padding: 0
                                                    colBackground: "transparent"
                                                    colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.10)
                                                    onClicked: {
                                                        const nextCol = colBox.colsArr[colBox.index + 1];
                                                        if (wsDetailCol.ws && nextCol)
                                                            root.store.moveWsCard(wsDetailCol.ws.id, cardRect.modelData.id, nextCol.id);
                                                    }
                                                    contentItem: MaterialSymbol { anchors.centerIn: parent; text: "chevron_right"; iconSize: 16; color: FileManagerStyle.colSubtext }
                                                    StyledToolTip { text: Translation.tr("Move right") }
                                                }

                                                Item { Layout.fillWidth: true }

                                                RippleButton {
                                                    id: cardMoreBtn
                                                    implicitWidth: 24
                                                    implicitHeight: 24
                                                    buttonRadius: 12
                                                    padding: 0
                                                    colBackground: "transparent"
                                                    colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.10)
                                                    onClicked: root.openCardMenu(cardMoreBtn, wsDetailCol.ws, colBox.modelData, cardRect.modelData)
                                                    contentItem: MaterialSymbol { anchors.centerIn: parent; text: "more_horiz"; iconSize: 16; color: FileManagerStyle.colSubtext }
                                                    StyledToolTip { text: Translation.tr("Due date, attach file, move…") }
                                                }

                                                RippleButton {
                                                    implicitWidth: 24
                                                    implicitHeight: 24
                                                    buttonRadius: 12
                                                    padding: 0
                                                    colBackground: "transparent"
                                                    colBackgroundHover: FileManagerStyle.colErrorContainer
                                                    onClicked: if (wsDetailCol.ws) root.store.deleteWsCard(wsDetailCol.ws.id, cardRect.modelData.id)
                                                    contentItem: MaterialSymbol { anchors.centerIn: parent; text: "close"; iconSize: 14; color: FileManagerStyle.colSubtext }
                                                }
                                            }
                                        }

                                        // Drop files directly onto a card to attach them!
                                        DropArea {
                                            anchors.fill: parent
                                            onDropped: drop => {
                                                const paths = root._extractDropPaths(drop);
                                                if (paths.length > 0 && wsDetailCol.ws) {
                                                    root.store.attachFilesToWsCard(wsDetailCol.ws.id, cardRect.modelData.id, paths);
                                                    root.store.internalDropHandled = true;
                                                    drop.accept();
                                                }
                                            }
                                        }
                                    }
                                }

                                // Inline "+ Add card" input
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 38
                                    radius: 14
                                    color: addCardInput.activeFocus ? FileManagerStyle.colSurfaceHigh : "transparent"

                                    TextInput {
                                        id: addCardInput
                                        anchors.fill: parent
                                        anchors.leftMargin: 12
                                        anchors.rightMargin: 12
                                        verticalAlignment: Text.AlignVCenter
                                        font.family: FileManagerStyle.fontMain
                                        font.pixelSize: 13
                                        font.weight: Font.DemiBold
                                        color: FileManagerStyle.colOnSurface
                                        selectionColor: FileManagerStyle.colPrimaryContainer
                                        selectedTextColor: FileManagerStyle.colOnPrimaryContainer
                                        onAccepted: {
                                            if (wsDetailCol.ws && text.trim().length > 0) {
                                                root.store.addWsCard(wsDetailCol.ws.id, colBox.modelData.id, text.trim());
                                                text = "";
                                            }
                                        }

                                        StyledText {
                                            visible: addCardInput.text.length === 0
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: Translation.tr("+ Add card")
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                            color: FileManagerStyle.colSubtext
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // "+ Add column" card at the end of the Kanban board
                    Item {
                        width: 230
                        height: 62

                        DashedBorder {
                            visible: !addColInput.activeFocus
                            anchors.fill: parent
                            radius: Math.round(22 * Appearance.rounding.scale)
                            borderWidth: 1
                            color: Qt.alpha(FileManagerStyle.colOutline, 0.55)
                        }

                        Rectangle {
                            anchors.fill: parent
                            radius: Math.round(22 * Appearance.rounding.scale)
                            color: addColInput.activeFocus ? FileManagerStyle.colSurfaceContainer : "transparent"

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 14
                                anchors.rightMargin: 12
                                spacing: 8

                                MaterialSymbol {
                                    text: "add_column_right"
                                    iconSize: 18
                                    color: addColInput.activeFocus ? FileManagerStyle.colPrimary : FileManagerStyle.colSubtext
                                }

                                TextInput {
                                    id: addColInput
                                    Layout.fillWidth: true
                                    verticalAlignment: Text.AlignVCenter
                                    font.family: FileManagerStyle.fontMain
                                    font.pixelSize: 13
                                    font.weight: Font.Bold
                                    color: FileManagerStyle.colOnSurface
                                    selectionColor: FileManagerStyle.colPrimaryContainer
                                    selectedTextColor: FileManagerStyle.colOnPrimaryContainer
                                    clip: true
                                    onAccepted: {
                                        if (wsDetailCol.ws && text.trim().length > 0) {
                                            root.store.addWsColumn(wsDetailCol.ws.id, text.trim());
                                            text = "";
                                        }
                                    }

                                    StyledText {
                                        visible: addColInput.text.length === 0
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: Translation.tr("+ Add column")
                                        font.pixelSize: 13
                                        font.weight: Font.Bold
                                        color: FileManagerStyle.colSubtext
                                    }
                                }
                            }
                        }
                    }
                }

                // Floating M3E Drag Ghost Pill while dragging a Kanban task
                Rectangle {
                    visible: kanbanRow.draggingActive
                    z: 100
                    x: Math.max(0, Math.min(kanbanRow.implicitWidth - width, kanbanRow.dragX - width / 2))
                    y: Math.max(0, kanbanRow.dragY - height / 2)
                    width: Math.min(240, ghostRow.implicitWidth + 28)
                    height: 38
                    radius: 19
                    color: FileManagerStyle.colPrimaryContainer
                    clip: true

                    Row {
                        id: ghostRow
                        anchors.centerIn: parent
                        spacing: 6
                        MaterialSymbol {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "drag_indicator"
                            iconSize: 16
                            color: FileManagerStyle.colOnPrimaryContainer
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(185, implicitWidth)
                            elide: Text.ElideRight
                            text: kanbanRow.dragCardTitle
                            font.pixelSize: 12
                            font.weight: Font.Bold
                            color: FileManagerStyle.colOnPrimaryContainer
                        }
                    }
                }
            }

            // ── Bottom 2-column: Linked Files + Notes (Workspaces.tsx:260-311) ─
            GridLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 28
                Layout.rightMargin: 28
                Layout.topMargin: 16
                columns: root.width >= 860 ? 2 : 1
                columnSpacing: 12
                rowSpacing: 12

                // Linked files card
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredWidth: root.width >= 860 ? Math.round((wsFlick.width - 68) * 0.58) : (wsFlick.width - 56)
                    Layout.alignment: Qt.AlignTop
                    implicitHeight: Math.max(240, filesCardCol.implicitHeight + 40)
                    radius: Math.round(28 * Appearance.rounding.scale)
                    color: FileManagerStyle.colSurfaceContainer

                    ColumnLayout {
                        id: filesCardCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 20
                        spacing: 12

                        RowLayout {
                            Layout.fillWidth: true
                            StyledText { text: Translation.tr("Files"); font.pixelSize: 15; font.weight: Font.Bold; font.variableAxes: FileManagerStyle.axesRound; color: FileManagerStyle.colOnSurface }
                            Item { Layout.fillWidth: true }
                            StyledText { text: Translation.tr("linked, not moved · drag files here"); font.pixelSize: 12; color: FileManagerStyle.colSubtext }
                        }

                        // Filter chips by file type
                        Flow {
                            visible: (wsDetailCol.ws?.items ?? []).length > 0
                            Layout.fillWidth: true
                            spacing: 6

                            Repeater {
                                model: [
                                    { k: "all", l: Translation.tr("All") },
                                    { k: "folder", l: Translation.tr("Folders") },
                                    { k: "image", l: Translation.tr("Images") },
                                    { k: "video", l: Translation.tr("Videos") },
                                    { k: "doc", l: Translation.tr("Docs") },
                                    { k: "code", l: Translation.tr("Code") }
                                ]
                                delegate: M3EChip {
                                    required property var modelData
                                    label: modelData.l
                                    selected: root.filesFilter === modelData.k
                                    onClicked: root.filesFilter = modelData.k
                                }
                            }
                        }

                        StyledText {
                            visible: (wsDetailCol.ws?.items ?? []).length === 0
                            Layout.fillWidth: true
                            Layout.topMargin: 28
                            horizontalAlignment: Text.AlignHCenter
                            text: Translation.tr("Drag files here from any pane, or use “Add files” above.")
                            font.pixelSize: 13
                            color: FileManagerStyle.colSubtext
                        }

                        // Grouped by source folder (Workspaces.tsx:268-296)
                        ColumnLayout {
                            id: groupedFilesCol
                            visible: (wsDetailCol.ws?.items ?? []).length > 0
                            Layout.fillWidth: true
                            spacing: 14

                            readonly property var groups: {
                                const raw = wsDetailCol.ws?.items ?? [];
                                const f = root.filesFilter;
                                const byParent = {};
                                const order = [];
                                for (let i = 0; i < raw.length; i++) {
                                    const obj = root.fileObjFromPath(String(raw[i]));
                                    if (f === "folder" && !obj.isDir) continue;
                                    if (f === "image" && obj.kind !== "image") continue;
                                    if (f === "video" && obj.kind !== "video") continue;
                                    if (f === "doc" && ["pdf", "doc", "sheet", "slides", "text"].indexOf(obj.kind) < 0) continue;
                                    if (f === "code" && obj.kind !== "code") continue;
                                    const key = obj.parent;
                                    if (!byParent[key]) {
                                        byParent[key] = { parentPath: obj.parent, parentName: obj.parentName, items: [] };
                                        order.push(key);
                                    }
                                    byParent[key].items.push(obj);
                                }
                                return order.map(k => byParent[k]);
                            }

                            Repeater {
                                model: groupedFilesCol.groups
                                delegate: ColumnLayout {
                                    id: fGroup
                                    required property var modelData
                                    Layout.fillWidth: true
                                    spacing: 6

                                    RippleButton {
                                        implicitHeight: 24
                                        implicitWidth: fgHdrRow.implicitWidth + 12
                                        buttonRadius: 12
                                        padding: 0
                                        colBackground: "transparent"
                                        colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.06)
                                        onClicked: root.store.navigate(fGroup.modelData.parentPath, root.paneIndex)
                                        contentItem: Row {
                                            id: fgHdrRow
                                            anchors.centerIn: parent
                                            spacing: 5
                                            MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "folder"; iconSize: 14; color: FileManagerStyle.colSubtext }
                                            StyledText { anchors.verticalCenter: parent.verticalCenter; text: `${Translation.tr("from")} ${fGroup.modelData.parentName}`; font.pixelSize: 12; font.weight: Font.DemiBold; color: FileManagerStyle.colSubtext }
                                        }
                                    }

                                    Flow {
                                        Layout.fillWidth: true
                                        spacing: 10

                                        Repeater {
                                            model: fGroup.modelData.items

                                            delegate: Item {
                                                id: linkedTile
                                                required property var modelData
                                                readonly property var obj: modelData
                                                width: 98
                                                height: 126

                                                RippleButton {
                                                    anchors.fill: parent
                                                    buttonRadius: 18
                                                    padding: 0
                                                    colBackground: "transparent"
                                                    colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.06)
                                                    onClicked: root.openLinkedFile(linkedTile.obj.path)

                                                    contentItem: Item {
                                                        anchors.fill: parent
                                                        Column {
                                                            anchors.fill: parent
                                                            anchors.margins: 6
                                                            spacing: 6

                                                            FileThumb {
                                                                width: 86
                                                                height: 86
                                                                radius: 14
                                                                item: linkedTile.obj
                                                                thumbBucket: 128
                                                            }

                                                            StyledText {
                                                                width: 86
                                                                horizontalAlignment: Text.AlignHCenter
                                                                elide: Text.ElideRight
                                                                text: linkedTile.obj.name
                                                                font.pixelSize: 11
                                                                font.weight: Font.Medium
                                                                color: FileManagerStyle.colOnSurface
                                                            }
                                                        }
                                                    }
                                                }

                                                RippleButton {
                                                    id: tileMenuBtn
                                                    anchors.top: parent.top
                                                    anchors.right: parent.right
                                                    anchors.margins: 4
                                                    z: 5
                                                    implicitWidth: 22
                                                    implicitHeight: 22
                                                    buttonRadius: 11
                                                    padding: 0
                                                    colBackground: Qt.rgba(0, 0, 0, 0.55)
                                                    colBackgroundHover: FileManagerStyle.colPrimary
                                                    onClicked: root.openLinkedFileMenu(tileMenuBtn, wsDetailCol.ws, linkedTile.obj.path)
                                                    contentItem: MaterialSymbol { anchors.centerIn: parent; text: "more_vert"; iconSize: 13; color: "#ffffff" }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Notes card (live M3E container tokens — zero hardcoded light hex)
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredWidth: root.width >= 860 ? Math.round((wsFlick.width - 68) * 0.42) : (wsFlick.width - 56)
                    Layout.alignment: Qt.AlignTop
                    implicitHeight: 260
                    radius: Math.round(28 * Appearance.rounding.scale)
                    color: FileManagerStyle.colTertiaryContainer

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 20
                        spacing: 8

                        RowLayout {
                            spacing: 8
                            MaterialSymbol { text: "sticky_note_2"; iconSize: 20; color: FileManagerStyle.colOnTertiaryContainer }
                            StyledText { text: Translation.tr("Notes"); font.pixelSize: 15; font.weight: Font.Bold; font.variableAxes: FileManagerStyle.axesRound; color: FileManagerStyle.colOnTertiaryContainer }
                        }

                        TextArea {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            text: String(wsDetailCol.ws?.notes ?? "")
                            placeholderText: Translation.tr("Write anything about this workspace…")
                            placeholderTextColor: Qt.alpha(FileManagerStyle.colOnTertiaryContainer, 0.5)
                            color: FileManagerStyle.colOnTertiaryContainer
                            font.family: FileManagerStyle.fontMain
                            font.pixelSize: 14
                            wrapMode: TextArea.Wrap
                            background: null
                            onEditingFinished: if (wsDetailCol.ws) root.store.patchWs(wsDetailCol.ws.id, { notes: text })
                        }
                    }
                }
            }
        }
        }

        // ── Right slide-out Add Files Sheet (380px M3E side sheet) ──────
        Rectangle {
            visible: !!root.selectedWs && root.pickerOpen
            Layout.fillHeight: true
            Layout.preferredWidth: visible ? 380 : 0
            Layout.margins: 12
            Layout.leftMargin: 0
            radius: Math.round(28 * Appearance.rounding.scale)
            color: FileManagerStyle.colSurfaceContainer

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 18
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Link files")
                        font.family: FileManagerStyle.fontTitle
                        font.pixelSize: 22
                        font.weight: Font.Bold
                        color: FileManagerStyle.colOnSurface
                    }
                    RippleButton {
                        implicitWidth: 34
                        implicitHeight: 34
                        buttonRadius: 17
                        colBackground: "transparent"
                        colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.1)
                        onClicked: root.pickerOpen = false
                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: "close"; iconSize: 18; color: FileManagerStyle.colOnSurfaceVariant }
                    }
                }

                // Search filter inside current folder
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 40
                    radius: 20
                    color: FileManagerStyle.colSurfaceHigh

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 10
                        spacing: 8
                        MaterialSymbol { text: "search"; iconSize: 17; color: FileManagerStyle.colSubtext }
                        TextInput {
                            id: pkSearch
                            Layout.fillWidth: true
                            text: root.pickerQuery
                            onTextChanged: root.pickerQuery = text
                            font.family: FileManagerStyle.fontMain
                            font.pixelSize: 13
                            color: FileManagerStyle.colOnSurface
                            clip: true
                            StyledText {
                                visible: pkSearch.text.length === 0
                                anchors.verticalCenter: parent.verticalCenter
                                text: Translation.tr("Filter this folder…")
                                font.pixelSize: 13
                                color: FileManagerStyle.colSubtext
                            }
                        }
                    }
                }

                // Quick folder chips
                Flow {
                    Layout.fillWidth: true
                    spacing: 6
                    Repeater {
                        model: [
                            { label: "Home", path: FileManagerService.homeDir || "/home" },
                            { label: "Downloads", path: (FileManagerService.homeDir || "/home") + "/Downloads" },
                            { label: "Documents", path: (FileManagerService.homeDir || "/home") + "/Documents" },
                            { label: "Pictures", path: (FileManagerService.homeDir || "/home") + "/Pictures" },
                            { label: "Projects", path: (FileManagerService.homeDir || "/home") + "/Projects" }
                        ]
                        delegate: RippleButton {
                            id: qfChip
                            required property var modelData
                            readonly property bool activeDir: root.pickerDir === qfChip.modelData.path
                            implicitHeight: 28
                            implicitWidth: qfLbl.implicitWidth + 18
                            buttonRadius: 14
                            colBackground: activeDir ? FileManagerStyle.colSecondaryContainer : FileManagerStyle.colSurfaceHigh
                            colBackgroundHover: FileManagerStyle.colSurfaceHighest
                            onClicked: root.loadPickerDir(qfChip.modelData.path)
                            contentItem: Item {
                                anchors.fill: parent
                                StyledText {
                                    id: qfLbl
                                    anchors.centerIn: parent
                                    text: qfChip.modelData.label
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                    color: qfChip.activeDir ? FileManagerStyle.colOnSecondaryContainer : FileManagerStyle.colOnSurfaceVariant
                                }
                            }
                        }
                    }
                }

                // Current path + Up button
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    RippleButton {
                        implicitWidth: 30
                        implicitHeight: 30
                        buttonRadius: 15
                        colBackground: FileManagerStyle.colSurfaceHigh
                        colBackgroundHover: FileManagerStyle.colSurfaceHighest
                        onClicked: {
                            const p = root.pickerDir;
                            const sl = p.lastIndexOf("/");
                            root.loadPickerDir(sl > 0 ? p.slice(0, sl) : "/");
                        }
                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: "arrow_upward"; iconSize: 16; color: FileManagerStyle.colOnSurface }
                    }
                    StyledText {
                        Layout.fillWidth: true
                        elide: Text.ElideMiddle
                        text: root.pickerDir
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                        color: FileManagerStyle.colSubtext
                    }
                }

                // Virtualized clean file & folder list
                ListView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: 4
                    model: root.filteredPickerEntries
                    ScrollBar.vertical: StyledScrollBar {}

                    delegate: RippleButton {
                        id: pkItem
                        required property var modelData
                        readonly property bool isDir: !!modelData.isDir
                        readonly property bool linked: (wsDetailCol.ws?.items ?? []).indexOf(String(modelData.path || "")) >= 0
                        width: ListView.view ? ListView.view.width : 320
                        height: 44
                        buttonRadius: 14
                        padding: 0
                        colBackground: linked ? FileManagerStyle.colPrimaryContainer : "transparent"
                        colBackgroundHover: linked ? FileManagerStyle.colPrimaryContainerHover : FileManagerStyle.colSurfaceHigh
                        onClicked: {
                            if (pkItem.isDir) {
                                root.loadPickerDir(String(pkItem.modelData.path));
                            } else if (wsDetailCol.ws) {
                                const p = String(pkItem.modelData.path || "");
                                if (pkItem.linked)
                                    root.store.removeFromWs(wsDetailCol.ws.id, p);
                                else
                                    root.store.addToWs(wsDetailCol.ws.id, [p]);
                            }
                        }

                        contentItem: Item {
                            anchors.fill: parent
                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 44
                                spacing: 10

                                MaterialSymbol {
                                    text: pkItem.isDir ? "folder" : "description"
                                    iconSize: 19
                                    color: pkItem.linked
                                        ? FileManagerStyle.colOnPrimaryContainer
                                        : (pkItem.isDir ? FileManagerStyle.colPrimary : FileManagerStyle.colOnSurfaceVariant)
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: String(pkItem.modelData.name || "")
                                    font.pixelSize: 13
                                    font.weight: pkItem.linked ? Font.Bold : Font.Medium
                                    color: pkItem.linked ? FileManagerStyle.colOnPrimaryContainer : FileManagerStyle.colOnSurface
                                }
                            }
                        }

                        RippleButton {
                            anchors.right: parent.right
                            anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            z: 10
                            implicitWidth: 28
                            implicitHeight: 28
                            buttonRadius: 14
                            padding: 0
                            colBackground: pkItem.linked ? FileManagerStyle.colPrimary : Qt.alpha(FileManagerStyle.colOnSurface, 0.08)
                            colBackgroundHover: pkItem.linked ? FileManagerStyle.colPrimaryHover : Qt.alpha(FileManagerStyle.colOnSurface, 0.16)
                            onClicked: {
                                if (!wsDetailCol.ws) return;
                                const p = String(pkItem.modelData.path || "");
                                if (pkItem.linked)
                                    root.store.removeFromWs(wsDetailCol.ws.id, p);
                                else
                                    root.store.addToWs(wsDetailCol.ws.id, [p]);
                            }
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: pkItem.linked ? "check" : "add"
                                iconSize: 16
                                color: pkItem.linked ? FileManagerStyle.colOnPrimary : FileManagerStyle.colOnSurface
                            }
                        }
                    }
                }
            }
        }
    }
}
