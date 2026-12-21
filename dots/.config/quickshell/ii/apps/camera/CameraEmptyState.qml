import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.camera
import qs.camera.components

/**
 * Empty state when no camera is connected (§6.11).
 * Background colLayer1, Cookie9Sided 136px in sc + videocam_off 64 onsc,
 * title 24/650, body 15/500 max 420px, filled Camera Settings + tonal Scan Again.
 */
Rectangle {
    id: root

    property var store: null

    color: CameraStyle.colLayer1

    ColumnLayout {
        anchors.centerIn: parent
        width: Math.min(parent.width - 48, 460)
        spacing: 16

        Item {
            Layout.alignment: Qt.AlignHCenter
            implicitWidth: CameraStyle.emptyShape
            implicitHeight: CameraStyle.emptyShape

            MaterialShape {
                id: emptyBadge
                anchors.centerIn: parent
                implicitSize: CameraStyle.emptyShape
                shape: MaterialShape.Shape.Cookie9Sided
                color: CameraStyle.colSecondaryContainer
            }

            MaterialSymbol {
                anchors.centerIn: emptyBadge
                text: "videocam_off"
                iconSize: CameraStyle.emptyIcon
                color: CameraStyle.colOnSecondaryContainer
            }
        }

        StyledText {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            text: Translation.tr("No camera found")
            font.family: CameraStyle.fontTitle
            font.pixelSize: CameraStyle.textEmptyTitle
            font.weight: Font.DemiBold
            color: CameraStyle.colOnSurface
        }

        StyledText {
            Layout.alignment: Qt.AlignHCenter
            Layout.maximumWidth: 420
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: Translation.tr("Plug in a webcam, or connect your phone with ii tools to use it as a camera.")
            font.family: CameraStyle.fontMain
            font.pixelSize: CameraStyle.textBody
            font.weight: Font.Medium
            color: CameraStyle.colSubtext
        }

        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: 8

            CamButton {
                symbol: "tune"
                label: Translation.tr("Camera Settings")
                variant: "filled"
                onClicked: if (root.store) root.store.openSheet()
            }

            CamButton {
                symbol: "refresh"
                label: Translation.tr("Scan Again")
                variant: "tonal"
                onClicked: if (root.store) {
                    root.store.refreshVirtualDevices();
                    root.store.retryPreview();
                }
            }
        }
    }
}
