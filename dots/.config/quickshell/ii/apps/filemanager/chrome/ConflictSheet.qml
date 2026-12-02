pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."
import "../FileManagerFormat.js" as Fmt

/**
 * M3E File Conflict Resolution side sheet (Phase 15).
 * Opens automatically when TransferService.pendingConflict is set; 0 RAM when closed.
 */
M3ESideSheetSlot {
    id: root

    readonly property var conflict: TransferService.pendingConflict
    open: root.conflict !== null
    sheetWidth: 360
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
            id: col
            anchors.fill: parent
            anchors.margins: 18
            spacing: 14

            property bool applyAll: false
            readonly property var cf: TransferService.pendingConflict

            // Header
            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                MaterialShapeWrappedMaterialSymbol {
                    shape: MaterialShape.Shape.Cookie7Sided
                    iconSize: 20
                    padding: 8
                    color: FileManagerStyle.colAmberContainer
                    colSymbol: FileManagerStyle.colOnAmberContainer
                    text: "compare_arrows"
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    StyledText {
                        text: Translation.tr("File already exists")
                        font.family: FileManagerStyle.fontTitle
                        font.pixelSize: 18
                        font.weight: Font.Bold
                        color: FileManagerStyle.colOnSurface
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: String(col.cf?.name ?? "")
                        elide: Text.ElideMiddle
                        font.pixelSize: 12
                        color: FileManagerStyle.colOnSurfaceVariant
                    }
                }
            }

            // Source vs Destination comparison cards (no borders, M3E surface ladder)
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 8

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: srcRow.implicitHeight + 22
                    radius: 18
                    color: FileManagerStyle.colSurfaceHighest

                    ColumnLayout {
                        id: srcRow
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 12
                        spacing: 4

                        StyledText {
                            text: Translation.tr("INCOMING (SOURCE)")
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            font.variableAxes: FileManagerStyle.axesCaption
                            color: FileManagerStyle.colPrimary
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: String(col.cf?.src ?? "")
                            elide: Text.ElideMiddle
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                            color: FileManagerStyle.colOnSurface
                        }
                        StyledText {
                            text: `${Fmt.fmtSize(col.cf?.srcSize ?? 0)} · ${Fmt.fmtAgo(col.cf?.srcMtime ?? 0)}`
                            font.pixelSize: 11
                            color: FileManagerStyle.colOnSurfaceVariant
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: dstRow.implicitHeight + 22
                    radius: 18
                    color: FileManagerStyle.colSurfaceHighest

                    ColumnLayout {
                        id: dstRow
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 12
                        spacing: 4

                        StyledText {
                            text: Translation.tr("EXISTING (DESTINATION)")
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            font.variableAxes: FileManagerStyle.axesCaption
                            color: FileManagerStyle.colOnSurfaceVariant
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: String(col.cf?.dst ?? "")
                            elide: Text.ElideMiddle
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                            color: FileManagerStyle.colOnSurface
                        }
                        StyledText {
                            text: `${Fmt.fmtSize(col.cf?.dstSize ?? 0)} · ${Fmt.fmtAgo(col.cf?.dstMtime ?? 0)}`
                            font.pixelSize: 11
                            color: FileManagerStyle.colOnSurfaceVariant
                        }
                    }
                }
            }

            // Apply to all toggle
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 46
                radius: 16
                color: FileManagerStyle.colSurfaceHighest

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 12
                    spacing: 8

                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Apply to all remaining conflicts")
                        font.pixelSize: 12
                        font.weight: Font.Medium
                        color: FileManagerStyle.colOnSurface
                    }

                    StyledSwitch {
                        checked: col.applyAll
                        onToggled: col.applyAll = checked
                    }
                }
            }

            Item { Layout.fillHeight: true }

            // Action buttons
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 8

                RippleButton {
                    Layout.fillWidth: true
                    implicitHeight: 42
                    buttonRadius: 21
                    colBackground: FileManagerStyle.colPrimary
                    colBackgroundHover: FileManagerStyle.colPrimaryHover
                    onClicked: TransferService.resolveConflict("keep", col.applyAll)
                    contentItem: Row {
                        anchors.centerIn: parent
                        spacing: 8
                        MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "file_copy"; iconSize: 18; color: FileManagerStyle.colOnPrimary }
                        StyledText { anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("Keep both (auto-rename)"); font.pixelSize: 13; font.weight: Font.Bold; color: FileManagerStyle.colOnPrimary }
                    }
                }

                RippleButton {
                    Layout.fillWidth: true
                    implicitHeight: 42
                    buttonRadius: 21
                    colBackground: FileManagerStyle.colErrorContainer
                    colBackgroundHover: FileManagerStyle.colErrorContainer
                    onClicked: TransferService.resolveConflict("replace", col.applyAll)
                    contentItem: Row {
                        anchors.centerIn: parent
                        spacing: 8
                        MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "find_replace"; iconSize: 18; color: FileManagerStyle.colOnErrorContainer }
                        StyledText { anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("Replace existing"); font.pixelSize: 13; font.weight: Font.Bold; color: FileManagerStyle.colOnErrorContainer }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    RippleButton {
                        Layout.fillWidth: true
                        implicitHeight: 38
                        buttonRadius: 19
                        colBackground: FileManagerStyle.colSecondaryContainer
                        colBackgroundHover: FileManagerStyle.colSecondaryContainerHover
                        onClicked: TransferService.resolveConflict("skip", col.applyAll)
                        contentItem: StyledText {
                            anchors.centerIn: parent
                            text: Translation.tr("Skip")
                            font.pixelSize: 13
                            font.weight: Font.Bold
                            color: FileManagerStyle.colOnSecondaryContainer
                        }
                    }

                    RippleButton {
                        Layout.fillWidth: true
                        implicitHeight: 38
                        buttonRadius: 19
                        colBackground: FileManagerStyle.colSurfaceHighest
                        colBackgroundHover: FileManagerStyle.colLayer2Hover
                        onClicked: TransferService.resolveConflict("cancel", false)
                        contentItem: StyledText {
                            anchors.centerIn: parent
                            text: Translation.tr("Cancel transfer")
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            color: FileManagerStyle.colOnSurface
                        }
                    }
                }
            }
        }
        }
    }
}
