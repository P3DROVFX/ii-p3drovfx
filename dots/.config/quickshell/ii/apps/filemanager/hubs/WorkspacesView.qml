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
        const clean = String(p ?? "");
        const slash = clean.lastIndexOf("/");
        const name = slash >= 0 ? clean.slice(slash + 1) : clean;
        const parent = slash > 0 ? clean.slice(0, slash) : "/";
        const pSlash = parent.lastIndexOf("/");
        const parentName = pSlash >= 0 ? (parent.slice(pSlash + 1) || "/") : parent;
        const dot = name.lastIndexOf(".");
        const ext = dot > 0 ? name.slice(dot + 1).toLowerCase() : "";
        let kind = "text";
        if (["png", "jpg", "jpeg", "webp", "gif", "svg"].indexOf(ext) >= 0) kind = "image";
        else if (["mp4", "mkv", "webm", "mov"].indexOf(ext) >= 0) kind = "video";
        else if (["mp3", "flac", "ogg", "wav"].indexOf(ext) >= 0) kind = "audio";
        else if (ext === "pdf") kind = "pdf";
        else if (["doc", "docx", "odt"].indexOf(ext) >= 0) kind = "doc";
        else if (["xls", "xlsx", "csv"].indexOf(ext) >= 0) kind = "sheet";
        else if (["ppt", "pptx"].indexOf(ext) >= 0) kind = "slides";
        else if (["zip", "tar", "gz", "xz", "7z"].indexOf(ext) >= 0) kind = "archive";
        else if (["py", "js", "ts", "tsx", "qml", "cpp", "rs", "go", "md", "json"].indexOf(ext) >= 0) kind = "code";
        return { path: clean, name: name, parent: parent, parentName: parentName, isDir: false, kind: kind, ext: ext };
    }

    function openLinkedFile(p: string): void {
        const obj = root.fileObjFromPath(p);
        root.store.navigate(obj.parent, root.paneIndex);
        root.store.setSel([obj.path], obj.path, root.paneIndex);
    }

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

                MaterialShapeWrappedMaterialSymbol {
                    Layout.alignment: Qt.AlignTop
                    shape: MaterialShape.Shape.Cookie6Sided
                    text: String(wsDetailCol.ws?.icon ?? "workspaces")
                    iconSize: 26
                    padding: 13
                    color: wsDetailCol.hue.container
                    colSymbol: wsDetailCol.hue.onContainer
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
                        text: `${(wsDetailCol.ws?.items ?? []).length} ${Translation.tr("linked items")} · ${(wsDetailCol.ws?.columns ?? []).length} ${Translation.tr("columns")}`
                        font.pixelSize: 12
                        color: FileManagerStyle.colSubtext
                    }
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

            // ── Kanban Board (Workspaces.tsx:151-257) ───────────────────
            Flickable {
                Layout.fillWidth: true
                Layout.topMargin: 16
                Layout.leftMargin: 28
                Layout.rightMargin: 28
                implicitHeight: kanbanRow.implicitHeight + 8
                contentWidth: kanbanRow.implicitWidth
                contentHeight: height
                clip: true

                Row {
                    id: kanbanRow
                    spacing: 12

                    Repeater {
                        model: wsDetailCol.ws?.columns ?? []

                        delegate: Rectangle {
                            id: colBox
                            required property var modelData
                            required property int index
                            readonly property var colsArr: wsDetailCol.ws?.columns ?? []

                            width: 260
                            implicitHeight: colContent.implicitHeight + 20
                            radius: Math.round(26 * Appearance.rounding.scale)
                            color: FileManagerStyle.colSurfaceContainer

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
                                    Layout.rightMargin: 8
                                    spacing: 8

                                    Rectangle {
                                        width: 10
                                        height: 10
                                        radius: 5
                                        color: colBox.index === (colBox.colsArr.length - 1)
                                            ? FileManagerStyle.colPrimary
                                            : (colBox.index === 0 ? FileManagerStyle.colOutline : FileManagerStyle.colAmber)
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: String(colBox.modelData.title || "")
                                        font.pixelSize: 14
                                        font.weight: Font.Bold
                                        font.variableAxes: FileManagerStyle.axesRound
                                        color: FileManagerStyle.colOnSurface
                                    }

                                    StyledText {
                                        text: String((colBox.modelData.cards ?? []).length)
                                        font.pixelSize: 18
                                        font.weight: Font.Bold
                                        font.variableAxes: FileManagerStyle.axesDigits
                                        color: FileManagerStyle.colSubtext
                                    }
                                }

                                // Cards
                                Repeater {
                                    model: colBox.modelData.cards ?? []

                                    delegate: Rectangle {
                                        id: cardRect
                                        required property var modelData
                                        Layout.fillWidth: true
                                        implicitHeight: cardInner.implicitHeight + 22
                                        radius: Math.round(18 * Appearance.rounding.scale)
                                        color: FileManagerStyle.colSurfaceHigh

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
                                                    wrapMode: Text.WordWrap
                                                    text: String(cardRect.modelData.title || "")
                                                    font.pixelSize: 13
                                                    font.weight: Font.DemiBold
                                                    font.strikeout: !!cardRect.modelData.done
                                                    color: cardRect.modelData.done ? FileManagerStyle.colSubtext : FileManagerStyle.colOnSurface
                                                }
                                            }

                                            // Move column left/right + delete card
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
                            StyledText { text: Translation.tr("linked, not moved"); font.pixelSize: 12; color: FileManagerStyle.colSubtext }
                        }

                        StyledText {
                            visible: (wsDetailCol.ws?.items ?? []).length === 0
                            Layout.fillWidth: true
                            Layout.topMargin: 28
                            horizontalAlignment: Text.AlignHCenter
                            text: Translation.tr("Use “Add files” above to link files from any folder.")
                            font.pixelSize: 13
                            color: FileManagerStyle.colSubtext
                        }

                        Flow {
                            visible: (wsDetailCol.ws?.items ?? []).length > 0
                            Layout.fillWidth: true
                            spacing: 10

                            Repeater {
                                model: wsDetailCol.ws?.items ?? []

                                delegate: Item {
                                    id: linkedTile
                                    required property var modelData
                                    readonly property var obj: root.fileObjFromPath(String(modelData))
                                    width: 98
                                    height: 126

                                    RippleButton {
                                        anchors.fill: parent
                                        buttonRadius: 18
                                        padding: 0
                                        colBackground: "transparent"
                                        colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.06)
                                        onClicked: root.openLinkedFile(String(linkedTile.modelData))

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
                                        anchors.top: parent.top
                                        anchors.right: parent.right
                                        anchors.margins: 4
                                        z: 5
                                        implicitWidth: 22
                                        implicitHeight: 22
                                        buttonRadius: 11
                                        padding: 0
                                        colBackground: Qt.rgba(0, 0, 0, 0.55)
                                        colBackgroundHover: FileManagerStyle.colErrorContainer
                                        onClicked: if (wsDetailCol.ws) root.store.removeFromWs(wsDetailCol.ws.id, String(linkedTile.modelData))
                                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: "close"; iconSize: 13; color: "#ffffff" }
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
