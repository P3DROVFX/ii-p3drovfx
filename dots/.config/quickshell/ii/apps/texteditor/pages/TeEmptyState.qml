pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common.widgets
import qs.services
import qs.texteditor
import "../logic/TeText.js" as TeText

/**
 * Empty tab state (§8.9 StateEmpty).
 * Loaded on demand via Loader when the active tab is empty.
 * Typing any printable key starts a new document with that character.
 */
Rectangle {
    id: root

    required property TeStore store

    readonly property var recentList: (store.session.recentFiles ?? []).slice(0, 3)
    readonly property bool hasLastSession: !store.settings.restoreTabs && store.session.savedTabs.some(t => t && t.path && !store.findDocByPath(t.path))

    radius: TeStyle.radiusPane
    color: TeStyle.colPane
    focus: true

    Keys.onPressed: event => {
        if ((event.modifiers & Qt.ControlModifier) || (event.modifiers & Qt.AltModifier))
            return;
        if (event.text && event.text.length === 1 && event.text.charCodeAt(0) >= 32) {
            event.accepted = true;
            root.store.newDocument(event.text);
        }
    }

    ColumnLayout {
        anchors.centerIn: parent
        width: Math.min(460, parent.width - 48)
        spacing: 20

        TeShapeBadge {
            Layout.alignment: Qt.AlignHCenter
            badgeSize: 120
            icon: "edit_note"
            iconSize: 48
            shape: MaterialShape.Shape.Cookie12Sided
            colBackground: TeStyle.colPrimaryContainer
            colIcon: TeStyle.colOnPrimaryContainer
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6

            StyledText {
                Layout.alignment: Qt.AlignHCenter
                text: Translation.tr("Start writing")
                font.family: TeStyle.fontTitle
                font.pixelSize: TeStyle.sizeAppTitle
                font.weight: Font.DemiBold
                font.variableAxes: TeStyle.axesDemiBold
                color: TeStyle.colOnPane
            }

            StyledText {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: Translation.tr("Type anywhere to begin a new Markdown document, drop a file onto the window, or pick one below.")
                font.family: TeStyle.fontMain
                font.pixelSize: TeStyle.sizeBody
                color: TeStyle.colSubtext
            }
        }

        // Primary actions
        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: 10

            TeButton {
                symbol: "edit_note"
                label: Translation.tr("New file")
                variant: "filled"
                onClicked: root.store.newDocument("")
            }

            TeButton {
                symbol: "folder_open"
                label: Translation.tr("Open file")
                variant: "tonal"
                onClicked: root.store.requestOpenFilePicker()
            }

            TeButton {
                visible: root.hasLastSession
                symbol: "history"
                label: Translation.tr("Reopen last session")
                variant: "tonal"
                onClicked: {
                    const tabs = root.store.session.savedTabs ?? [];
                    for (let i = 0; i < tabs.length; i++) {
                        if (tabs[i] && tabs[i].path)
                            root.store.openPath(tabs[i].path, tabs[i]);
                    }
                }
            }
        }

        // Recent files (3 grouped rows)
        ColumnLayout {
            visible: root.recentList.length > 0
            Layout.fillWidth: true
            Layout.topMargin: 8
            spacing: 4

            StyledText {
                Layout.leftMargin: 6
                Layout.bottomMargin: 4
                text: Translation.tr("Recent")
                font.family: TeStyle.fontMain
                font.pixelSize: TeStyle.sizeCaptionBold
                font.weight: Font.DemiBold
                color: TeStyle.colSubtext
            }

            Repeater {
                model: root.recentList

                delegate: RippleButton {
                    id: recRow
                    required property var modelData
                    required property int index

                    readonly property bool isFirst: index === 0
                    readonly property bool isLast: index === root.recentList.length - 1
                    readonly property string filePath: String(modelData ?? "")

                    Layout.fillWidth: true
                    implicitHeight: 54
                    padding: 0
                    colBackground: TeStyle.colControl
                    colBackgroundHover: TeStyle.colControlHover

                    topLeftRadius: isFirst ? TeStyle.radiusLarge : TeStyle.radiusVerySmall
                    topRightRadius: isFirst ? TeStyle.radiusLarge : TeStyle.radiusVerySmall
                    bottomLeftRadius: isLast ? TeStyle.radiusLarge : TeStyle.radiusVerySmall
                    bottomRightRadius: isLast ? TeStyle.radiusLarge : TeStyle.radiusVerySmall

                    onClicked: root.store.openPath(recRow.filePath)

                    contentItem: Item {
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 14
                            spacing: 12

                            MaterialSymbol {
                                width: 20
                                height: 20
                                iconSize: 20
                                text: "description"
                                color: TeStyle.colPrimary
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1

                                StyledText {
                                    Layout.fillWidth: true
                                    text: TeText.baseName(recRow.filePath)
                                    elide: Text.ElideMiddle
                                    font.family: TeStyle.fontMain
                                    font.pixelSize: TeStyle.sizeButton
                                    font.weight: Font.DemiBold
                                    color: TeStyle.colOnControl
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    text: TeText.displayFolder(recRow.filePath, String(Quickshell.env("HOME") ?? ""))
                                    elide: Text.ElideMiddle
                                    font.family: TeStyle.fontMain
                                    font.pixelSize: TeStyle.sizeCaption
                                    color: TeStyle.colSubtext
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
