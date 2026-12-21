import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.camera
import qs.camera.components

/**
 * Right-center vertical zoom pill: zoom_in · 1× value (click to reset) · zoom_out (§6.5).
 */
Rectangle {
    id: root

    property var store: null

    implicitWidth: CameraStyle.control + 8
    implicitHeight: col.implicitHeight + 8
    radius: CameraStyle.pill(implicitWidth)
    color: CameraStyle.colSurfaceHigh

    ColumnLayout {
        id: col
        anchors.centerIn: parent
        spacing: 4

        CamIconButton {
            symbol: "zoom_in"
            variant: "transparent"
            enabled: root.store && !root.store.zoomAtMax
            tooltip: Translation.tr("Zoom in")
            onClicked: if (root.store) root.store.zoomIn()
        }

        RippleButton {
            id: zoomValBtn
            readonly property bool zoomed: root.store && root.store.zoom > 1.001
            focusPolicy: Qt.NoFocus
            leftPadding: 0; rightPadding: 0; topPadding: 0; bottomPadding: 0
            implicitWidth: CameraStyle.control
            implicitHeight: CameraStyle.zoomValHeight
            buttonRadius: CameraStyle.pill(CameraStyle.zoomValHeight)
            buttonRadiusPressed: CameraStyle.radiusSmall
            colBackground: zoomed ? CameraStyle.colSecondaryContainer : "transparent"
            colBackgroundHover: zoomed ? CameraStyle.colSecondaryContainerHover : CameraStyle.colSurfaceHighestHover
            colRipple: zoomed ? CameraStyle.colSecondaryContainerActive : CameraStyle.colSurfaceHighestActive
            scale: down ? 0.95 : 1.0

            Behavior on scale {
                enabled: !CameraStyle.reducedMotion
                animation: CameraStyle.motionSpatial.numberAnimation.createObject(this)
            }

            contentItem: Item {
                StyledText {
                    anchors.centerIn: parent
                    text: root.store ? root.store.zoomLabel : "1×"
                    font.family: CameraStyle.fontNumbers
                    font.pixelSize: CameraStyle.textBody
                    font.weight: Font.Bold
                    color: zoomValBtn.zoomed ? CameraStyle.colOnSecondaryContainer : CameraStyle.colOnSurface
                }
            }

            onClicked: if (root.store) root.store.resetZoom()

            StyledToolTip {
                text: Translation.tr("Reset zoom")
                extraVisibleCondition: zoomValBtn.hovered
            }
        }

        CamIconButton {
            symbol: "zoom_out"
            variant: "transparent"
            enabled: root.store && !root.store.zoomAtMin
            tooltip: Translation.tr("Zoom out")
            onClicked: if (root.store) root.store.zoomOut()
        }
    }
}
