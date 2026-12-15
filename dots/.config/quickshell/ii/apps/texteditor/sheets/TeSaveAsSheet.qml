pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.modules.common.widgets
import qs.services
import qs.texteditor
import "../logic/TeText.js" as TeText

/**
 * Save as / Export side sheet (§8.7 StateSaveAs).
 */
Item {
    id: root

    required property TeStore store
    property var payload: ({})

    readonly property int docId: Number(payload?.docId ?? store.activeDocId)
    readonly property TeDocument doc: store.findDocById(docId)

    property string format: String(payload?.format ?? "markdown") // "markdown" | "html" | "pdf" | "text"
    property string folder: (doc && doc.path) ? TeText.dirName(doc.path) : store.settings.defaultFolder
    property string fileName: {
        if (doc && doc.path)
            return _swapExt(TeText.baseName(doc.path), format);
        return _defaultNameForFormat(format);
    }
    property bool fileExistsConflict: false

    readonly property string fullTargetPath: {
        const f = String(folder || "").replace(/\/+$/, "");
        const n = String(fileName || "").trim();
        if (!f || !n)
            return "";
        return f + "/" + n;
    }

    function _extForFormat(fmt: string): string {
        if (fmt === "html") return ".html";
        if (fmt === "pdf") return ".pdf";
        if (fmt === "text") return ".txt";
        return ".md";
    }

    function _defaultNameForFormat(fmt: string): string {
        const base = (doc && doc.displayName ? doc.displayName : "Untitled").replace(/\.[^.]+$/, "");
        return base + _extForFormat(fmt);
    }

    function _swapExt(name: string, fmt: string): string {
        const clean = String(name || "Untitled");
        const stem = clean.replace(/\.[^.]+$/, "");
        return stem + _extForFormat(fmt);
    }

    function _checkConflict(): void {
        const target = root.fullTargetPath;
        if (!target || (root.doc && target === root.doc.path)) {
            root.fileExistsConflict = false;
            return;
        }
        existsProc.command = ["test", "-e", target];
        existsProc.running = true;
    }

    onFormatChanged: {
        root.fileName = _swapExt(root.fileName, format);
        conflictDebounce.restart();
    }
    onFileNameChanged: conflictDebounce.restart()
    onFolderChanged: conflictDebounce.restart()

    Timer {
        id: conflictDebounce
        interval: 150
        repeat: false
        onTriggered: root._checkConflict()
    }

    Process {
        id: existsProc
        onExited: code => {
            root.fileExistsConflict = (code === 0);
        }
    }

    function _commitSave(): void {
        const target = root.fullTargetPath;
        if (!target || !root.doc)
            return;
        if (root.format === "html") {
            root.store.exportHtml(root.doc.docId, target);
            return;
        }
        if (root.format === "pdf") {
            root.store.exportPdf(root.doc.docId, target);
            return;
        }
        root.store.requestSaveAs(root.doc.docId, target);
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 20
        spacing: 16

        // Header
        RowLayout {
            Layout.fillWidth: true

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                StyledText {
                    text: root.format === "html" || root.format === "pdf"
                        ? Translation.tr("Export document")
                        : Translation.tr("Save as")
                    font.family: TeStyle.fontTitle
                    font.pixelSize: TeStyle.sizeSheetTitle
                    font.weight: Font.DemiBold
                    color: TeStyle.colOnSurface
                }

                StyledText {
                    Layout.fillWidth: true
                    text: root.doc
                        ? (root.doc.displayName + " · " + root.doc.formatLabel + " · " + root.doc.wordCount + " " + Translation.tr(root.doc.wordCount === 1 ? "word" : "words"))
                        : ""
                    elide: Text.ElideRight
                    font.family: TeStyle.fontMain
                    font.pixelSize: TeStyle.sizeCaption
                    color: TeStyle.colSubtext
                }
            }

            TeIconButton {
                symbol: "close"
                iconSize: 20
                variant: "ghost"
                tooltip: Translation.tr("Close (Esc)")
                onClicked: root.store.closeSheet()
            }
        }

        // File name field
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6

            StyledText {
                text: Translation.tr("File name")
                font.family: TeStyle.fontMain
                font.pixelSize: TeStyle.sizeCaptionBold
                font.weight: Font.DemiBold
                color: TeStyle.colSubtext
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 46
                radius: TeStyle.radiusSmall
                color: TeStyle.colField

                TextInput {
                    id: nameInput
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    text: root.fileName
                    onTextChanged: root.fileName = text
                    verticalAlignment: TextInput.AlignVCenter
                    color: TeStyle.colOnSurface
                    selectionColor: TeStyle.colPrimaryContainer
                    selectedTextColor: TeStyle.colOnPrimaryContainer
                    font.family: TeStyle.fontMain
                    font.pixelSize: TeStyle.sizeBody
                    clip: true

                    Keys.onReturnPressed: root._commitSave()
                    Keys.onEscapePressed: root.store.closeSheet()
                }
            }

            StyledText {
                visible: root.fileExistsConflict
                Layout.fillWidth: true
                text: Translation.tr("A file with this name already exists and will be replaced.")
                wrapMode: Text.WordWrap
                font.family: TeStyle.fontMain
                font.pixelSize: TeStyle.sizeCaption
                color: TeStyle.colError
            }
        }

        // Folder row
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6

            StyledText {
                text: Translation.tr("Folder")
                font.family: TeStyle.fontMain
                font.pixelSize: TeStyle.sizeCaptionBold
                font.weight: Font.DemiBold
                color: TeStyle.colSubtext
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 52
                radius: TeStyle.radiusNormal
                color: TeStyle.colControl

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 8
                    spacing: 8

                    StyledText {
                        Layout.fillWidth: true
                        text: TeText.displayFolder(root.folder + "/x", String(Quickshell.env("HOME") ?? "")) || root.folder
                        elide: Text.ElideMiddle
                        font.family: TeStyle.fontMain
                        font.pixelSize: TeStyle.sizeButton
                        color: TeStyle.colOnControl
                    }

                    TeButton {
                        label: Translation.tr("Change")
                        variant: "tonal"
                        implicitHeight: 36
                        sidePadding: 14
                        onClicked: {
                            root.store.requestOpenFolderPicker(picked => {
                                if (picked && picked.length > 0)
                                    root.folder = picked;
                            });
                        }
                    }
                }
            }
        }

        // Format chips
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 8

            StyledText {
                text: Translation.tr("Format")
                font.family: TeStyle.fontMain
                font.pixelSize: TeStyle.sizeCaptionBold
                font.weight: Font.DemiBold
                color: TeStyle.colSubtext
            }

            Flow {
                Layout.fillWidth: true
                spacing: 8

                TeChip {
                    label: Translation.tr("Markdown")
                    selected: root.format === "markdown"
                    onClicked: root.format = "markdown"
                }

                TeChip {
                    label: "HTML"
                    selected: root.format === "html"
                    onClicked: root.format = "html"
                }

                TeChip {
                    id: pdfChip
                    label: "PDF"
                    selected: root.format === "pdf"
                    enabled: root.store.pandocAvailable
                    onClicked: root.format = "pdf"

                    StyledToolTip {
                        requireOverlay: false
                        extraVisibleCondition: !root.store.pandocAvailable
                        text: Translation.tr("Install pandoc to export PDF")
                    }
                }

                TeChip {
                    label: Translation.tr("Plain text")
                    selected: root.format === "text"
                    onClicked: root.format = "text"
                }
            }
        }

        Item { Layout.fillHeight: true }

        // Footer
        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            TeButton {
                Layout.fillWidth: true
                implicitHeight: TeStyle.sheetButtonHeight
                variant: "dashed"
                label: Translation.tr("Cancel")
                onClicked: root.store.closeSheet()
            }

            TeButton {
                Layout.fillWidth: true
                implicitHeight: TeStyle.sheetButtonHeight
                variant: "filled"
                enabled: root.fullTargetPath.length > 0
                label: root.fileExistsConflict ? Translation.tr("Replace") : Translation.tr("Save")
                onClicked: root._commitSave()
            }
        }
    }

    Component.onCompleted: {
        nameInput.forceActiveFocus();
        const dot = nameInput.text.lastIndexOf(".");
        if (dot > 0)
            nameInput.select(0, dot);
        else
            nameInput.selectAll();
        _checkConflict();
    }
}
