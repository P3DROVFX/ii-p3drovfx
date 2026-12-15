pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.texteditor

/**
 * Unsaved changes confirmation side sheet (§8.7 StateUnsaved, §8.8).
 * Handles both single-tab close and multi-tab window quit.
 */
Item {
    id: root

    required property TeStore store
    property var payload: ({})

    readonly property bool isQuitMode: String(payload?.mode ?? "single") === "quit"
    readonly property var targetDocIds: Array.isArray(payload?.docIds) ? payload.docIds : []

    readonly property var targetDocs: {
        const out = [];
        for (let i = 0; i < targetDocIds.length; i++) {
            const d = root.store.findDocById(Number(targetDocIds[i]));
            if (d)
                out.push(d);
        }
        return out;
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 20
        spacing: 16

        RowLayout {
            Layout.fillWidth: true

            StyledText {
                Layout.fillWidth: true
                text: root.isQuitMode && root.targetDocs.length > 1
                    ? Translation.tr("Unsaved changes")
                    : Translation.tr("Save changes before closing?")
                wrapMode: Text.WordWrap
                font.family: TeStyle.fontTitle
                font.pixelSize: TeStyle.sizeSheetTitle
                font.weight: Font.DemiBold
                color: TeStyle.colOnSurface
            }

            TeIconButton {
                symbol: "close"
                iconSize: 20
                variant: "ghost"
                tooltip: Translation.tr("Cancel (Esc)")
                onClicked: root.store.closeSheet()
            }
        }

        // List of dirty documents
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6

            Repeater {
                model: root.targetDocs

                delegate: Rectangle {
                    id: docRow
                    required property var modelData
                    required property int index

                    readonly property bool isFirst: index === 0
                    readonly property bool isLast: index === root.targetDocs.length - 1

                    Layout.fillWidth: true
                    implicitHeight: 58
                    color: TeStyle.colControl
                    topLeftRadius: isFirst ? TeStyle.radiusLarge : TeStyle.radiusVerySmall
                    topRightRadius: isFirst ? TeStyle.radiusLarge : TeStyle.radiusVerySmall
                    bottomLeftRadius: isLast ? TeStyle.radiusLarge : TeStyle.radiusVerySmall
                    bottomRightRadius: isLast ? TeStyle.radiusLarge : TeStyle.radiusVerySmall

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 10

                        TeShapeBadge {
                            badgeSize: 36
                            icon: "description"
                            iconSize: 18
                            colBackground: TeStyle.colTertiaryContainer
                            colIcon: TeStyle.colOnTertiaryContainer
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1

                            StyledText {
                                Layout.fillWidth: true
                                text: docRow.modelData.displayName
                                elide: Text.ElideMiddle
                                font.family: TeStyle.fontMain
                                font.pixelSize: TeStyle.sizeButton
                                font.weight: Font.DemiBold
                                color: TeStyle.colOnControl
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: docRow.modelData.state === "Saving"
                                    ? Translation.tr("Saving…")
                                    : (docRow.modelData.wordCount + " " + Translation.tr(docRow.modelData.wordCount === 1 ? "word" : "words"))
                                font.family: TeStyle.fontMain
                                font.pixelSize: TeStyle.sizeCaption
                                color: TeStyle.colSubtext
                            }
                        }

                        Rectangle {
                            implicitHeight: 26
                            implicitWidth: badgeTxt.implicitWidth + 16
                            radius: TeStyle.pill(height)
                            color: TeStyle.colTertiaryContainer

                            StyledText {
                                id: badgeTxt
                                anchors.centerIn: parent
                                text: Translation.tr("Unsaved")
                                font.family: TeStyle.fontMain
                                font.pixelSize: TeStyle.sizeCaptionBold
                                font.weight: Font.DemiBold
                                color: TeStyle.colOnTertiaryContainer
                            }
                        }
                    }
                }
            }
        }

        // Recovery notice
        StyledText {
            Layout.fillWidth: true
            text: Translation.tr("A recovery copy is kept automatically if you close without saving.")
            wrapMode: Text.WordWrap
            font.family: TeStyle.fontMain
            font.pixelSize: TeStyle.sizeCaption
            color: TeStyle.colSubtext
        }

        Item { Layout.fillHeight: true }

        // Actions
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 8

            TeButton {
                Layout.fillWidth: true
                implicitHeight: TeStyle.sheetButtonHeight
                variant: "filled"
                label: root.isQuitMode
                    ? (root.targetDocs.length > 1 ? Translation.tr("Save all and quit") : Translation.tr("Save and quit"))
                    : Translation.tr("Save and close")
                onClicked: {
                    if (root.isQuitMode) {
                        root.store.saveAllAndQuit();
                    } else if (root.targetDocs.length > 0) {
                        const d = root.targetDocs[0];
                        root.store.closeSheet();
                        if (!d.path || d.readOnly) {
                            root.store.openSheet("saveAs", { docId: d.docId });
                        } else {
                            root.store.requestSave(d.docId);
                            root.store.closeTab(d.docId, true);
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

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
                    variant: "dashedError"
                    label: root.isQuitMode ? Translation.tr("Quit without saving") : Translation.tr("Close without saving")
                    onClicked: {
                        if (root.isQuitMode) {
                            root.store.quitWithoutSaving();
                        } else if (root.targetDocs.length > 0) {
                            const id = root.targetDocs[0].docId;
                            root.store.closeSheet();
                            root.store.closeTab(id, true);
                        }
                    }
                }
            }
        }
    }
}
