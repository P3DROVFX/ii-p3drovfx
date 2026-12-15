pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common.widgets
import qs.services
import qs.texteditor
import "../logic/TeText.js" as TeText
import "../logic/TeMarkdown.js" as TeMarkdown

/**
 * Interactive path pill in TeToolbar (§8.2).
 * Single button that opens Go to palette (Ctrl+P).
 */
RippleButton {
    id: root

    required property TeStore store
    property bool showFolder: true
    property bool showHeading: true

    readonly property TeDocument doc: store.activeDoc
    readonly property string folderText: doc && doc.path
        ? TeText.displayFolder(doc.path, String(Quickshell.env("HOME") ?? ""))
        : ""
    readonly property string fileName: doc ? doc.displayName : Translation.tr("No file")
    readonly property var currentHeading: doc ? TeMarkdown.activeHeadingForLine(doc.outline, doc.line - 1) : null
    readonly property bool isDirty: Boolean(doc && doc.dirty)

    implicitHeight: TeStyle.controlHeight
    padding: 0
    topPadding: 0; bottomPadding: 0; leftPadding: 0; rightPadding: 0
    buttonRadius: TeStyle.pill(height)
    colBackground: TeStyle.colControl
    colBackgroundHover: TeStyle.colControlHover

    onClicked: root.store.goToOpen ? root.store.closeGoTo() : root.store.openGoTo("")

    contentItem: Item {
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 4
            anchors.rightMargin: 12
            spacing: 8

            TeShapeBadge {
                badgeSize: 36
                icon: "article"
                iconSize: 18
                colBackground: TeStyle.colPrimaryContainer
                colIcon: TeStyle.colOnPrimaryContainer
            }

            StyledText {
                visible: root.showFolder && root.folderText.length > 0
                text: root.folderText + " /"
                elide: Text.ElideMiddle
                Layout.minimumWidth: 0
                Layout.maximumWidth: 160
                font.family: TeStyle.fontMain
                font.pixelSize: TeStyle.sizeButton
                color: TeStyle.colSubtext
            }

            StyledText {
                text: root.fileName
                elide: Text.ElideRight
                Layout.minimumWidth: 40
                Layout.maximumWidth: 220
                font.family: TeStyle.fontMain
                font.pixelSize: TeStyle.sizeButton
                font.weight: Font.DemiBold
                font.variableAxes: TeStyle.axesDemiBold
                color: TeStyle.colOnControl
            }

            MaterialSymbol {
                visible: root.showHeading && root.currentHeading !== null
                width: 16
                height: 16
                iconSize: 16
                text: "chevron_right"
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                color: TeStyle.colSubtext
            }

            StyledText {
                visible: root.showHeading && root.currentHeading !== null
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: root.currentHeading ? root.currentHeading.title : ""
                elide: Text.ElideRight
                font.family: TeStyle.fontMain
                font.pixelSize: TeStyle.sizeButton
                color: TeStyle.colSubtext
            }

            Item {
                visible: !(root.showHeading && root.currentHeading !== null)
                Layout.fillWidth: true
            }

            // "Unsaved" badge (28 px high, colTertiaryContainer, never clipped)
            Rectangle {
                visible: root.isDirty
                Layout.minimumWidth: implicitWidth
                implicitHeight: 28
                implicitWidth: unsavedLabel.implicitWidth + 18
                radius: TeStyle.pill(height)
                color: TeStyle.colTertiaryContainer

                StyledText {
                    id: unsavedLabel
                    x: Math.round((parent.width - width) / 2)
                    y: Math.round((parent.height - height) / 2)
                    text: Translation.tr("Unsaved")
                    font.family: TeStyle.fontMain
                    font.pixelSize: TeStyle.sizeCaptionBold
                    font.weight: Font.DemiBold
                    color: TeStyle.colOnTertiaryContainer
                }
            }

            MaterialSymbol {
                width: 20
                height: 20
                iconSize: 20
                text: root.store.goToOpen ? "expand_less" : "expand_more"
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                color: TeStyle.colSubtext
            }
        }
    }
}
