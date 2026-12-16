import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.camera
import qs.camera.components

/**
 * Top app bar (height 64, spacing 12, paddingX 4) matching Main.dc.html & §6.1.
 */
Item {
    id: root

    property var store: null
    signal closeRequested()

    implicitHeight: CameraStyle.topBarHeight

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: CameraStyle.topBarPaddingX
        anchors.rightMargin: CameraStyle.topBarPaddingX
        spacing: 12

        // App icon: 44 Cookie12Sided in PrimaryContainer + photo_camera 22 FILL 1
        Item {
            Layout.alignment: Qt.AlignVCenter
            implicitWidth: CameraStyle.control
            implicitHeight: CameraStyle.control

            MaterialShape {
                id: appShape
                anchors.centerIn: parent
                implicitSize: CameraStyle.control
                shape: MaterialShape.Shape.Cookie12Sided
                color: CameraStyle.colPrimaryContainer
            }

            MaterialSymbol {
                anchors.centerIn: appShape
                text: "photo_camera"
                iconSize: CameraStyle.iconButtonIcon
                fill: 1
                color: CameraStyle.colOnPrimaryContainer
            }
        }

        ColumnLayout {
            Layout.alignment: Qt.AlignVCenter
            Layout.fillWidth: true
            spacing: 0

            StyledText {
                Layout.fillWidth: true
                text: Translation.tr("Camera")
                font.family: CameraStyle.fontTitle
                font.pixelSize: CameraStyle.textAppTitle
                font.weight: Font.DemiBold
                font.letterSpacing: -0.3
                font.variableAxes: CameraStyle.axesTitle
                color: CameraStyle.colOnBackground
                elide: Text.ElideRight
            }

            StyledText {
                Layout.fillWidth: true
                text: root.store ? root.store.appSubtitle : Translation.tr("No camera connected")
                font.family: CameraStyle.fontMain
                font.pixelSize: CameraStyle.textSubtitle
                font.weight: Font.Medium
                color: CameraStyle.colSubtext
                elide: Text.ElideRight
            }
        }

        CamStatusPill {
            Layout.alignment: Qt.AlignVCenter
            connected: root.store ? root.store.phoneConnected : false
            phoneName: root.store ? root.store.phoneName : ""
            onClicked: if (root.store) root.store.openSheet()
        }

        CamIconButton {
            Layout.alignment: Qt.AlignVCenter
            symbol: "folder_open"
            variant: "tonal"
            tooltip: Translation.tr("Open captures folder")
            onClicked: if (root.store) root.store.openCapturesFolder()
        }

        CamIconButton {
            Layout.alignment: Qt.AlignVCenter
            symbol: "tune"
            variant: "tonal"
            toggled: root.store ? root.store.sheetOpen : false
            tooltip: Translation.tr("Camera Settings")
            onClicked: if (root.store) root.store.toggleSheet()
        }

        CamIconButton {
            Layout.alignment: Qt.AlignVCenter
            symbol: "close"
            variant: "tonal"
            tooltip: Translation.tr("Close")
            onClicked: root.closeRequested()
        }
    }
}
