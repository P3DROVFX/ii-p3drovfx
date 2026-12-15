pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.texteditor
import "../logic/TeFind.js" as TeFind
import "../logic/TeMarkdown.js" as TeMarkdown
import "../logic/TeText.js" as TeText

/**
 * Go to palette anchored below TePathPill (§8.3 StatePalette).
 * Loaded on demand via Loader when `store.goToOpen` is true.
 *
 * Prefixes:
 *   `#` headings only
 *   `>` commands
 *   `:` go to line
 *   none: headings in active file + open tabs + recent files
 */
Item {
    id: root

    required property TeStore store
    property real anchorX: 80

    anchors.fill: parent

    property string query: store.goToPrefix
    property int selectedIndex: 0

    readonly property TeDocument doc: store.activeDoc
    readonly property var activeHeading: doc ? TeMarkdown.activeHeadingForLine(doc.outline, doc.line - 1) : null

    readonly property var commandsList: [
        { title: Translation.tr("New document"), subtitle: "Ctrl+N", icon: "note_add", run: () => root.store.newDocument("") },
        { title: Translation.tr("Open file…"), subtitle: "Ctrl+O", icon: "folder_open", run: () => root.store.requestOpenFilePicker() },
        { title: Translation.tr("Save"), subtitle: "Ctrl+S", icon: "save", run: () => { if (root.doc) root.store.requestSave(root.doc.docId); } },
        { title: Translation.tr("Save as…"), subtitle: "Ctrl+Shift+S", icon: "save_as", run: () => { if (root.doc) root.store.openSheet("saveAs", { docId: root.doc.docId }); } },
        { title: Translation.tr("Mode: Write"), subtitle: "Ctrl+1", icon: "edit", run: () => { if (root.doc) root.store.setMode(root.doc.docId, "write"); } },
        { title: Translation.tr("Mode: Split"), subtitle: "Ctrl+2", icon: "vertical_split", run: () => { if (root.doc) root.store.setMode(root.doc.docId, "split"); } },
        { title: Translation.tr("Mode: Read"), subtitle: "Ctrl+3", icon: "chrome_reader_mode", run: () => { if (root.doc) root.store.setMode(root.doc.docId, "read"); } },
        { title: Translation.tr("Toggle Focus mode"), subtitle: "F11", icon: "center_focus_strong", run: () => root.store.toggleFocusMode() },
        { title: Translation.tr("Find & replace"), subtitle: "Ctrl+H", icon: "find_replace", run: () => root.store.openFind(true) },
        { title: Translation.tr("Settings"), subtitle: "Ctrl+,", icon: "settings", run: () => root.store.openSettingsTab() }
    ]

    readonly property var results: {
        const raw = String(root.query ?? "");
        const trimmed = raw.trim();
        const out = [];

        // `:` Go to line mode
        if (trimmed.indexOf(":") === 0) {
            const num = parseInt(trimmed.slice(1).trim(), 10);
            const targetLine = isNaN(num) ? (root.doc ? root.doc.line : 1) : Math.max(1, num);
            out.push({
                kind: "line",
                title: Translation.tr("Go to line ") + targetLine,
                subtitle: root.doc ? root.doc.displayName : "",
                icon: "pin_drop",
                indent: 0,
                isHere: false,
                line: targetLine
            });
            return out;
        }

        // `>` Commands mode
        if (trimmed.indexOf(">") === 0) {
            const q = trimmed.slice(1).trim();
            for (let i = 0; i < root.commandsList.length; i++) {
                const c = root.commandsList[i];
                const sc = TeFind.fuzzyScore(q, c.title);
                if (sc >= 0) {
                    out.push({
                        kind: "command",
                        title: c.title,
                        subtitle: c.subtitle,
                        icon: c.icon,
                        indent: 0,
                        isHere: false,
                        score: sc,
                        run: c.run
                    });
                }
            }
            out.sort((a, b) => b.score - a.score);
            return out;
        }

        const headingsOnly = trimmed.indexOf("#") === 0;
        const q = headingsOnly ? trimmed.slice(1).trim() : trimmed;

        // Headings in active document
        if (root.doc && root.doc.outline) {
            for (let h = 0; h < root.doc.outline.length; h++) {
                const hd = root.doc.outline[h];
                const sc = TeFind.fuzzyScore(q, hd.title);
                if (sc >= 0) {
                    const isHere = Boolean(root.activeHeading && root.activeHeading.line === hd.line);
                    out.push({
                        kind: "heading",
                        title: hd.title,
                        subtitle: "H" + hd.level + " · " + Translation.tr("Ln ") + (hd.line + 1),
                        icon: "tag",
                        indent: hd.level >= 3 ? 40 : (hd.level === 2 ? 16 : 0),
                        isHere: isHere,
                        line: hd.line + 1,
                        score: sc + 10
                    });
                }
            }
        }

        if (!headingsOnly) {
            // Open tabs
            for (let t = 0; t < root.store.documents.length; t++) {
                const d = root.store.documents[t];
                if (d.isEmptyTab || (root.doc && d.docId === root.doc.docId))
                    continue;
                const sc = TeFind.fuzzyScore(q, d.displayName + " " + d.path);
                if (sc >= 0) {
                    out.push({
                        kind: "tab",
                        title: d.displayName,
                        subtitle: d.path ? TeText.displayFolder(d.path, "") : Translation.tr("Open tab"),
                        icon: "description",
                        indent: 0,
                        isHere: false,
                        docId: d.docId,
                        score: sc + 5
                    });
                }
            }

            // Recent files matching query when typing
            if (q.length > 0 && root.store.session.recentFiles) {
                for (let r = 0; r < root.store.session.recentFiles.length; r++) {
                    const rp = root.store.session.recentFiles[r];
                    const name = TeText.baseName(rp);
                    const sc = TeFind.fuzzyScore(q, name + " " + rp);
                    if (sc >= 0) {
                        out.push({
                            kind: "recent",
                            title: name,
                            subtitle: rp,
                            icon: "history",
                            indent: 0,
                            isHere: false,
                            path: rp,
                            score: sc
                        });
                    }
                }
            }
        }

        return out;
    }

    function activateItem(item): void {
        if (!item)
            return;
        root.store.closeGoTo();
        if (item.kind === "heading" || item.kind === "line") {
            if (root.doc)
                root.store.gotoLineRequested(root.doc.docId, item.line);
        } else if (item.kind === "command" && typeof item.run === "function") {
            item.run();
        } else if (item.kind === "tab") {
            root.store.switchTab(item.docId);
        } else if (item.kind === "recent") {
            root.store.openPath(item.path);
        }
    }

    onResultsChanged: {
        if (selectedIndex >= results.length)
            selectedIndex = Math.max(0, results.length - 1);
    }

    // Click outside closes without scrim (§8.3)
    MouseArea {
        anchors.fill: parent
        onClicked: root.store.closeGoTo()
    }

    Rectangle {
        id: card
        readonly property real maxW: Math.max(320, Math.min(640, root.width - 140))
        x: Math.max(16, Math.min(root.anchorX, root.width - maxW - 16))
        y: 124
        width: maxW
        height: Math.min(root.height - 160, cardCol.implicitHeight + 24)
        radius: TeStyle.radiusSheet
        color: TeStyle.colPopupSurface
        clip: true

        MouseArea {
            anchors.fill: parent
            // Swallow clicks inside the palette
        }

        ColumnLayout {
            id: cardCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 12
            spacing: 12

            // Search input pill (height 52, colPopupField)
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 52
                radius: TeStyle.pill(height)
                color: TeStyle.colPopupField

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    spacing: 10

                    MaterialSymbol {
                        width: 20
                        height: 20
                        iconSize: 20
                        text: "search"
                        color: TeStyle.colSubtext
                    }

                    TextInput {
                        id: searchField
                        Layout.fillWidth: true
                        text: root.query
                        onTextChanged: root.query = text
                        color: TeStyle.colOnSurface
                        selectionColor: TeStyle.colPrimaryContainer
                        selectedTextColor: TeStyle.colOnPrimaryContainer
                        font.family: TeStyle.fontMain
                        font.pixelSize: TeStyle.sizeBody
                        verticalAlignment: TextInput.AlignVCenter
                        clip: true

                        StyledText {
                            visible: searchField.text.length === 0
                            anchors.verticalCenter: parent.verticalCenter
                            text: Translation.tr("Jump to heading (#), command (>), line (:), or file…")
                            font.family: TeStyle.fontMain
                            font.pixelSize: TeStyle.sizeBody
                            color: TeStyle.colSubtext
                        }

                        Keys.onUpPressed: {
                            if (root.results.length > 0)
                                root.selectedIndex = (root.selectedIndex - 1 + root.results.length) % root.results.length;
                        }
                        Keys.onDownPressed: {
                            if (root.results.length > 0)
                                root.selectedIndex = (root.selectedIndex + 1) % root.results.length;
                        }
                        Keys.onReturnPressed: {
                            if (root.selectedIndex >= 0 && root.selectedIndex < root.results.length)
                                root.activateItem(root.results[root.selectedIndex]);
                        }
                        Keys.onEscapePressed: root.store.closeGoTo()
                    }

                    StyledText {
                        text: "Ctrl+P"
                        font.family: TeStyle.fontMono
                        font.pixelSize: TeStyle.sizeCaptionBold
                        color: TeStyle.colSubtext
                    }
                }
            }

            // Section header
            StyledText {
                visible: root.results.length > 0
                Layout.leftMargin: 6
                text: root.query.trim().indexOf(">") === 0
                    ? Translation.tr("Commands")
                    : (root.query.trim().indexOf(":") === 0
                        ? Translation.tr("Go to line")
                        : (root.doc ? (Translation.tr("Headings in ") + root.doc.displayName) : Translation.tr("Results")))
                font.family: TeStyle.fontMain
                font.pixelSize: TeStyle.sizeCaptionBold
                font.weight: Font.DemiBold
                color: TeStyle.colSubtext
            }

            // Virtualized results ListView
            ListView {
                id: resList
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(280, contentHeight)
                clip: true
                spacing: 4
                model: root.results
                currentIndex: root.selectedIndex

                delegate: RippleButton {
                    id: resRow
                    required property var modelData
                    required property int index

                    readonly property bool isFirst: index === 0
                    readonly property bool isLast: index === root.results.length - 1
                    readonly property bool isSelected: index === root.selectedIndex

                    width: resList.width
                    height: 48
                    padding: 0
                    colBackground: modelData.isHere ? TeStyle.colTonal : (isSelected ? TeStyle.colPopupControlHover : TeStyle.colPopupControl)
                    colBackgroundHover: TeStyle.colPopupControlHover

                    topLeftRadius: isFirst ? TeStyle.radiusLarge : TeStyle.radiusVerySmall
                    topRightRadius: isFirst ? TeStyle.radiusLarge : TeStyle.radiusVerySmall
                    bottomLeftRadius: isLast ? TeStyle.radiusLarge : TeStyle.radiusVerySmall
                    bottomRightRadius: isLast ? TeStyle.radiusLarge : TeStyle.radiusVerySmall

                    onClicked: root.activateItem(modelData)

                    contentItem: Item {
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14 + (resRow.modelData.indent || 0)
                            anchors.rightMargin: 14
                            spacing: 10

                            MaterialSymbol {
                                width: 18
                                height: 18
                                iconSize: 18
                                text: String(resRow.modelData.icon ?? "tag")
                                color: resRow.modelData.isHere ? TeStyle.colOnTonal : TeStyle.colSubtext
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: String(resRow.modelData.title ?? "")
                                elide: Text.ElideRight
                                font.family: TeStyle.fontMain
                                font.pixelSize: TeStyle.sizeButton
                                font.weight: Font.DemiBold
                                color: resRow.modelData.isHere ? TeStyle.colOnTonal : TeStyle.colOnControl
                            }

                            Rectangle {
                                visible: Boolean(resRow.modelData.isHere)
                                implicitHeight: 24
                                implicitWidth: hereTxt.implicitWidth + 14
                                radius: TeStyle.pill(height)
                                color: TeStyle.colPrimary

                                StyledText {
                                    id: hereTxt
                                    anchors.centerIn: parent
                                    text: Translation.tr("You are here")
                                    font.family: TeStyle.fontMain
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                    color: TeStyle.colOnPrimary
                                }
                            }

                            StyledText {
                                visible: !resRow.modelData.isHere && String(resRow.modelData.subtitle ?? "").length > 0
                                text: String(resRow.modelData.subtitle ?? "")
                                font.family: TeStyle.fontMono
                                font.pixelSize: TeStyle.sizeCaptionBold
                                color: TeStyle.colSubtext
                            }
                        }
                    }
                }
            }

            // Recent files chips + "Open from Files" dashed chip
            ColumnLayout {
                visible: root.query.trim().length === 0
                Layout.fillWidth: true
                spacing: 8

                StyledText {
                    Layout.leftMargin: 6
                    text: Translation.tr("Recent files")
                    font.family: TeStyle.fontMain
                    font.pixelSize: TeStyle.sizeCaptionBold
                    font.weight: Font.DemiBold
                    color: TeStyle.colSubtext
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 8

                    Repeater {
                        model: (root.store.session.recentFiles ?? []).slice(0, 5)
                        delegate: TeChip {
                            required property var modelData
                            label: TeText.baseName(String(modelData))
                            leadingIcon: "description"
                            selected: false
                            onClicked: {
                                root.store.closeGoTo();
                                root.store.openPath(String(modelData));
                            }
                        }
                    }

                    TeChip {
                        label: Translation.tr("Open from Files")
                        leadingIcon: "folder_open"
                        selected: false
                        onClicked: {
                            root.store.closeGoTo();
                            root.store.requestOpenFilePicker();
                        }
                    }
                }
            }

            // Footer keyboard hints
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 6
                Layout.rightMargin: 6
                spacing: 14

                StyledText {
                    text: Translation.tr("# headings  ·  > commands  ·  : line  ·  ↑↓ navigate  ·  Esc close")
                    font.family: TeStyle.fontMain
                    font.pixelSize: TeStyle.sizeCaptionBold
                    color: TeStyle.colSubtext
                }
            }
        }
    }

    Component.onCompleted: {
        searchField.forceActiveFocus();
        searchField.cursorPosition = searchField.text.length;
    }
}
