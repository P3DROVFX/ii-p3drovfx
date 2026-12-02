pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."

/**
 * Lazy-loaded M3E Batch Rename side sheet (Phase 15, triggered by F2 on 2+ items).
 * Supports Find & Replace (plain/regex), Prefix/Suffix, Sequential Numbering ({n:03}),
 * Case Transform, live before -> after preview, collision warnings, and full Ctrl+Z Undo.
 */
M3ESideSheetSlot {
    id: root

    required property var store

    open: !!(root.store && root.store.batchRenameOpen && (root.store.batchRenameItems?.length ?? 0) >= 2)
    sheetWidth: 420
    layoutGap: 12
    Layout.fillHeight: true

    Loader {
        anchors.fill: parent
        active: root.shouldMount
        sourceComponent: sheetContent
    }

    Component {
        id: sheetContent
        Rectangle {
            radius: FileManagerStyle.radiusCard
            color: FileManagerStyle.colSurfaceHigh
            clip: true

        ColumnLayout {
            id: sheet
            anchors.fill: parent
            anchors.margins: 18
            spacing: 12

            property string findText: ""
            property string replaceText: ""
            property bool useRegex: false
            property string prefixText: ""
            property string suffixText: ""
            property string caseMode: "keep" // "keep" | "lower" | "upper" | "title"
            property int startNum: 1
            property bool busy: false

            readonly property var items: root.store?.batchRenameItems ?? []

            function _splitName(name: string, isDir: bool): var {
                if (isDir)
                    return { stem: name, ext: "" };
                const dot = name.lastIndexOf(".");
                if (dot <= 0)
                    return { stem: name, ext: "" };
                return { stem: name.slice(0, dot), ext: name.slice(dot) };
            }

            function _applyNumTemplate(tpl: string, idx: int): string {
                const n = sheet.startNum + idx;
                return tpl.replace(/\{n(?::0*(\d+))?\}/g, (_m, pad) => {
                    const s = String(n);
                    const w = pad ? parseInt(pad, 10) : 0;
                    return w > 0 ? s.padStart(w, "0") : s;
                });
            }

            function _applyCase(s: string): string {
                if (sheet.caseMode === "lower") return s.toLowerCase();
                if (sheet.caseMode === "upper") return s.toUpperCase();
                if (sheet.caseMode === "title") {
                    return s.replace(/\b\w/g, ch => ch.toUpperCase());
                }
                return s;
            }

            readonly property var previewRows: {
                const out = [];
                const seen = {};
                const list = sheet.items;
                let regex = null;
                if (sheet.useRegex && sheet.findText.length > 0) {
                    try { regex = new RegExp(sheet.findText, "g"); } catch (e) { regex = null; }
                }
                for (let i = 0; i < list.length; i++) {
                    const it = list[i];
                    const orig = String(it?.name ?? "");
                    const path = String(it?.path ?? "");
                    const isDir = !!(it?.isDir || it?.kind === "folder");
                    const sp = sheet._splitName(orig, isDir);
                    let stem = sp.stem;

                    if (sheet.findText.length > 0) {
                        const repl = sheet._applyNumTemplate(sheet.replaceText, i);
                        if (sheet.useRegex) {
                            if (regex) stem = stem.replace(regex, repl);
                        } else {
                            stem = stem.split(sheet.findText).join(repl);
                        }
                    }
                    const pref = sheet._applyNumTemplate(sheet.prefixText, i);
                    const suff = sheet._applyNumTemplate(sheet.suffixText, i);
                    stem = sheet._applyCase(pref + stem + suff);
                    const nextName = (stem + sp.ext).replace(/\//g, "_");
                    const sl = path.lastIndexOf("/");
                    const parentDir = sl <= 0 ? "/" : path.slice(0, sl);
                    const nextPath = parentDir === "/" ? ("/" + nextName) : (parentDir + "/" + nextName);
                    const key = nextPath.toLowerCase();
                    seen[key] = (seen[key] || 0) + 1;
                    out.push({
                        from: path,
                        to: nextPath,
                        origName: orig,
                        nextName: nextName,
                        changed: nextName !== orig && nextName.length > 0,
                        collision: false
                    });
                }
                for (let i = 0; i < out.length; i++) {
                    if (seen[out[i].to.toLowerCase()] > 1 || out[i].nextName.length === 0)
                        out[i].collision = true;
                }
                return out;
            }

            readonly property bool hasCollision: previewRows.some(r => r.collision)
            readonly property int changedCount: previewRows.filter(r => r.changed).length

            function applyRename(): void {
                if (sheet.busy || sheet.hasCollision || sheet.changedCount === 0)
                    return;
                const pairs = [];
                for (let i = 0; i < sheet.previewRows.length; i++) {
                    const r = sheet.previewRows[i];
                    if (r.changed)
                        pairs.push({ from: r.from, to: r.to });
                }
                sheet.busy = true;
                FileManagerService.batchRename(pairs, res => {
                    sheet.busy = false;
                    if (res && res.ok) {
                        root.store.recordBatchRename(res.renamed ?? pairs);
                        root.store.closeBatchRename();
                        root.store.showToast(
                            `${Translation.tr("Renamed")} ${res.count ?? pairs.length} ${Translation.tr("items")}`,
                            "drive_file_rename_outline",
                            Translation.tr("Undo"), () => root.store.undo()
                        );
                    } else {
                        root.store.showToast(String(res?.error ?? Translation.tr("Batch rename failed")), "error", "", null);
                    }
                });
            }

            // Header
            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                MaterialShapeWrappedMaterialSymbol {
                    shape: MaterialShape.Shape.Clover4Leaf
                    iconSize: 20
                    padding: 8
                    color: FileManagerStyle.colPrimaryContainer
                    colSymbol: FileManagerStyle.colOnPrimaryContainer
                    text: "drive_file_rename_outline"
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1
                    StyledText {
                        text: Translation.tr("Batch Rename")
                        font.family: FileManagerStyle.fontTitle
                        font.pixelSize: 18
                        font.weight: Font.Bold
                        color: FileManagerStyle.colOnSurface
                    }
                    StyledText {
                        text: `${sheet.items.length} ${Translation.tr("selected")} · ${Translation.tr("use {n:03} for numbering")}`
                        font.pixelSize: 11
                        color: FileManagerStyle.colOnSurfaceVariant
                    }
                }

                RippleButton {
                    implicitWidth: 32
                    implicitHeight: 32
                    buttonRadius: 16
                    padding: 0
                    colBackground: "transparent"
                    colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.08)
                    onClicked: root.store.closeBatchRename()
                    contentItem: MaterialSymbol { anchors.centerIn: parent; text: "close"; iconSize: 18; color: FileManagerStyle.colOnSurfaceVariant }
                }
            }

            // Find & Replace
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: frCol.implicitHeight + 20
                radius: 18
                color: FileManagerStyle.colSurfaceHighest

                ColumnLayout {
                    id: frCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 10
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        StyledText { Layout.fillWidth: true; text: Translation.tr("FIND & REPLACE"); font.pixelSize: 10; font.weight: Font.Bold; font.variableAxes: FileManagerStyle.axesCaption; color: FileManagerStyle.colSubtext }
                        M3EChip {
                            label: "Regex"
                            selected: sheet.useRegex
                            onClicked: sheet.useRegex = !sheet.useRegex
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 34
                            radius: 12
                            color: FileManagerStyle.colLayer2
                            TextInput {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                verticalAlignment: TextInput.AlignVCenter
                                text: sheet.findText
                                onTextEdited: sheet.findText = text
                                font.pixelSize: 12
                                color: FileManagerStyle.colOnSurface
                                selectByMouse: true
                                clip: true
                                StyledText { visible: !parent.text; anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("Find…"); font.pixelSize: 12; color: FileManagerStyle.colSubtext }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 34
                            radius: 12
                            color: FileManagerStyle.colLayer2
                            TextInput {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                verticalAlignment: TextInput.AlignVCenter
                                text: sheet.replaceText
                                onTextEdited: sheet.replaceText = text
                                font.pixelSize: 12
                                color: FileManagerStyle.colOnSurface
                                selectByMouse: true
                                clip: true
                                StyledText { visible: !parent.text; anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("Replace…"); font.pixelSize: 12; color: FileManagerStyle.colSubtext }
                            }
                        }
                    }
                }
            }

            // Prefix / Suffix / Case
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: psCol.implicitHeight + 20
                radius: 18
                color: FileManagerStyle.colSurfaceHighest

                ColumnLayout {
                    id: psCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 10
                    spacing: 8

                    StyledText { text: Translation.tr("PREFIX, SUFFIX & CASE"); font.pixelSize: 10; font.weight: Font.Bold; font.variableAxes: FileManagerStyle.axesCaption; color: FileManagerStyle.colSubtext }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 34
                            radius: 12
                            color: FileManagerStyle.colLayer2
                            TextInput {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                verticalAlignment: TextInput.AlignVCenter
                                text: sheet.prefixText
                                onTextEdited: sheet.prefixText = text
                                font.pixelSize: 12
                                color: FileManagerStyle.colOnSurface
                                selectByMouse: true
                                clip: true
                                StyledText { visible: !parent.text; anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("Prefix (e.g. {n:03}_)"); font.pixelSize: 12; color: FileManagerStyle.colSubtext }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 34
                            radius: 12
                            color: FileManagerStyle.colLayer2
                            TextInput {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                verticalAlignment: TextInput.AlignVCenter
                                text: sheet.suffixText
                                onTextEdited: sheet.suffixText = text
                                font.pixelSize: 12
                                color: FileManagerStyle.colOnSurface
                                selectByMouse: true
                                clip: true
                                StyledText { visible: !parent.text; anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("Suffix"); font.pixelSize: 12; color: FileManagerStyle.colSubtext }
                            }
                        }
                    }

                    Flow {
                        Layout.fillWidth: true
                        spacing: 6
                        Repeater {
                            model: [
                                { k: "keep", l: Translation.tr("Keep") },
                                { k: "lower", l: "lower" },
                                { k: "upper", l: "UPPER" },
                                { k: "title", l: "Title" }
                            ]
                            delegate: M3EChip {
                                required property var modelData
                                label: modelData.l
                                selected: sheet.caseMode === modelData.k
                                onClicked: sheet.caseMode = modelData.k
                            }
                        }
                    }
                }
            }

            // Live Preview Table (virtualized ListView)
            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: 18
                color: FileManagerStyle.colSurfaceHighest
                clip: true

                ListView {
                    anchors.fill: parent
                    anchors.margins: 8
                    model: sheet.previewRows
                    spacing: 4
                    clip: true

                    delegate: Rectangle {
                        id: prRow
                        required property var modelData
                        width: ListView.view.width
                        height: 36
                        radius: 10
                        color: modelData.collision ? FileManagerStyle.colErrorContainer
                            : (modelData.changed ? FileManagerStyle.colLayer2 : "transparent")

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            spacing: 6

                            StyledText {
                                Layout.fillWidth: true
                                text: prRow.modelData.origName
                                elide: Text.ElideMiddle
                                font.pixelSize: 11
                                color: prRow.modelData.collision ? FileManagerStyle.colOnErrorContainer : FileManagerStyle.colSubtext
                            }
                            MaterialSymbol {
                                text: "arrow_forward"
                                iconSize: 14
                                color: prRow.modelData.collision ? FileManagerStyle.colOnErrorContainer : FileManagerStyle.colPrimary
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: prRow.modelData.nextName
                                elide: Text.ElideMiddle
                                font.pixelSize: 11
                                font.weight: prRow.modelData.changed ? Font.Bold : Font.Normal
                                color: prRow.modelData.collision ? FileManagerStyle.colOnErrorContainer : FileManagerStyle.colOnSurface
                            }
                        }
                    }
                }
            }

            StyledText {
                visible: sheet.hasCollision
                Layout.fillWidth: true
                text: Translation.tr("Duplicate target names detected — adjust pattern to resolve collisions.")
                wrapMode: Text.WordWrap
                font.pixelSize: 11
                font.weight: Font.Bold
                color: FileManagerStyle.colError
            }

            // Footer CTA
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                RippleButton {
                    Layout.fillWidth: true
                    implicitHeight: 40
                    buttonRadius: 20
                    colBackground: FileManagerStyle.colSurfaceHighest
                    colBackgroundHover: FileManagerStyle.colLayer2Hover
                    onClicked: root.store.closeBatchRename()
                    contentItem: StyledText { anchors.centerIn: parent; text: Translation.tr("Cancel"); font.pixelSize: 13; font.weight: Font.DemiBold; color: FileManagerStyle.colOnSurface }
                }

                RippleButton {
                    Layout.fillWidth: true
                    implicitHeight: 40
                    buttonRadius: 20
                    enabled: !sheet.busy && !sheet.hasCollision && sheet.changedCount > 0
                    colBackground: enabled ? FileManagerStyle.colPrimary : FileManagerStyle.colSurfaceHighest
                    colBackgroundHover: enabled ? FileManagerStyle.colPrimaryHover : FileManagerStyle.colSurfaceHighest
                    onClicked: sheet.applyRename()
                    contentItem: StyledText {
                        anchors.centerIn: parent
                        text: sheet.busy ? Translation.tr("Renaming…") : `${Translation.tr("Rename")} (${sheet.changedCount})`
                        font.pixelSize: 13
                        font.weight: Font.Bold
                        color: parent.enabled ? FileManagerStyle.colOnPrimary : FileManagerStyle.colSubtext
                    }
                }
            }
        }
        }
    }
}
