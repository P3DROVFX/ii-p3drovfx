pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."

/**
 * Asks for the password of an encrypted archive.
 * Opens automatically when TransferService.pendingPassword is set; 0 RAM when closed.
 */
M3ESideSheetSlot {
    id: root

    open: TransferService.pendingPassword !== null
    sheetWidth: FileManagerStyle.detailsWidthNormal
    layoutGap: FileManagerStyle.paneGap
    Layout.fillHeight: true

    // Kept while the sheet slides out, after the request itself is gone.
    property var request: null
    function cancel(): void {
        const id = TransferService.pendingPassword?.jobId;
        TransferService.pendingPassword = null;
        if (id)
            TransferService.cancel(id);
    }

    Connections {
        target: TransferService
        function onPendingPasswordChanged() {
            if (TransferService.pendingPassword)
                root.request = TransferService.pendingPassword;
        }
    }
    Component.onCompleted: root.request = TransferService.pendingPassword

    Loader {
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: parent.right
        width: root.sheetWidth
        active: root.shouldMount
        sourceComponent: sheetContent
    }

    Component {
        id: sheetContent

        FocusScope {
            id: sheet
            focus: true

            property bool showPassword: false
            readonly property bool wrong: !!root.request?.wrong

            function submit(): void {
                if (passField.text.length === 0)
                    return;
                TransferService.submitPassword(passField.text);
                passField.text = "";
            }

            Keys.onEscapePressed: root.cancel()

            // A wrong password asks again in the same sheet, or in one still sliding out.
            Connections {
                target: root
                function onRequestChanged() { passField.forceActiveFocus(); }
            }
            Component.onCompleted: passField.forceActiveFocus()

            Rectangle {
                anchors.fill: parent
                radius: FileManagerStyle.radiusPane
                color: FileManagerStyle.colSurfaceLow
                clip: true

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 16
                    spacing: 14

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        MaterialShapeWrappedMaterialSymbol {
                            shape: MaterialShape.Shape.Cookie7Sided
                            iconSize: 19
                            padding: 9
                            color: FileManagerStyle.colAmberContainer
                            colSymbol: FileManagerStyle.colOnAmberContainer
                            text: "lock"
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1

                            StyledText {
                                text: Translation.tr("ENCRYPTED ARCHIVE")
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                font.variableAxes: FileManagerStyle.axesCaption
                                color: FileManagerStyle.colAmber
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: Translation.tr("Password required")
                                elide: Text.ElideRight
                                font.family: FileManagerStyle.fontTitle
                                font.pixelSize: 17
                                font.weight: Font.Bold
                                font.variableAxes: FileManagerStyle.axesRound
                                color: FileManagerStyle.colOnSurface
                            }
                        }

                        RippleButton {
                            implicitWidth: 34
                            implicitHeight: 34
                            buttonRadius: FileManagerStyle.pill(34)
                            padding: 0
                            colBackground: FileManagerStyle.colLayer2
                            colBackgroundHover: FileManagerStyle.colLayer2Hover
                            colBackgroundActive: FileManagerStyle.colLayer2Active
                            onClicked: root.cancel()

                            contentItem: Item {
                                MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: "close"
                                    iconSize: 18
                                    color: FileManagerStyle.colOnSurfaceVariant
                                }
                            }
                            StyledToolTip { text: Translation.tr("Cancel extraction") }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: fileRow.implicitHeight + 24
                        radius: FileManagerStyle.radiusLarge
                        color: FileManagerStyle.colLayer2

                        RowLayout {
                            id: fileRow
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.margins: 12
                            spacing: 10

                            MaterialSymbol {
                                text: "folder_zip"
                                iconSize: 22
                                color: FileManagerStyle.colOnSurfaceVariant
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: String(root.request?.name ?? "")
                                elide: Text.ElideMiddle
                                font.pixelSize: 13
                                font.weight: Font.Bold
                                color: FileManagerStyle.colOnSurface
                            }
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: sheet.wrong ? Translation.tr("Wrong password. Try again.")
                            : Translation.tr("Enter the password to extract this archive.")
                        font.pixelSize: 12
                        color: sheet.wrong ? FileManagerStyle.colError : FileManagerStyle.colSubtext
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 44
                            radius: FileManagerStyle.pill(44)
                            color: FileManagerStyle.colSurfaceHigh

                            HoverHandler { cursorShape: Qt.IBeamCursor }

                            TextInput {
                                id: passField
                                anchors.fill: parent
                                anchors.leftMargin: 16
                                anchors.rightMargin: 16
                                verticalAlignment: TextInput.AlignVCenter
                                echoMode: sheet.showPassword ? TextInput.Normal : TextInput.Password
                                font.pixelSize: 13
                                color: FileManagerStyle.colOnSurface
                                selectionColor: FileManagerStyle.colPrimaryContainer
                                selectedTextColor: FileManagerStyle.colOnPrimaryContainer
                                selectByMouse: true
                                clip: true
                                Accessible.name: Translation.tr("Password")
                                onAccepted: sheet.submit()

                                StyledText {
                                    anchors.fill: parent
                                    verticalAlignment: Text.AlignVCenter
                                    visible: passField.text.length === 0
                                    text: Translation.tr("Password")
                                    font.pixelSize: 13
                                    color: FileManagerStyle.colSubtext
                                }
                            }
                        }

                        RippleButton {
                            implicitWidth: 44
                            implicitHeight: 44
                            buttonRadius: FileManagerStyle.pill(44)
                            padding: 0
                            colBackground: FileManagerStyle.colLayer2
                            colBackgroundHover: FileManagerStyle.colLayer2Hover
                            colBackgroundActive: FileManagerStyle.colLayer2Active
                            Accessible.name: showTip.text
                            onClicked: sheet.showPassword = !sheet.showPassword

                            contentItem: Item {
                                MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: sheet.showPassword ? "visibility_off" : "visibility"
                                    iconSize: 20
                                    color: FileManagerStyle.colOnSurfaceVariant
                                }
                            }
                            StyledToolTip {
                                id: showTip
                                text: sheet.showPassword ? Translation.tr("Hide password") : Translation.tr("Show password")
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        RippleButton {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            implicitHeight: 44
                            buttonRadius: FileManagerStyle.pill(44)
                            colBackground: FileManagerStyle.colSecondaryContainer
                            colBackgroundHover: FileManagerStyle.colSecondaryContainerHover
                            onClicked: root.cancel()
                            contentItem: StyledText {
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                text: Translation.tr("Cancel")
                                font.pixelSize: 13
                                font.weight: Font.Bold
                                color: FileManagerStyle.colOnSecondaryContainer
                            }
                        }
                        RippleButton {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            implicitHeight: 44
                            buttonRadius: FileManagerStyle.pill(44)
                            enabled: passField.text.length > 0
                            colBackground: enabled ? FileManagerStyle.colPrimary : FileManagerStyle.colSurfaceHigh
                            colBackgroundHover: FileManagerStyle.colPrimaryHover
                            onClicked: sheet.submit()
                            contentItem: StyledText {
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                text: Translation.tr("Extract")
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
}
