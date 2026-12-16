import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell.Widgets
import qs.modules.common
import qs.modules.common.widgets
import qs.camera

/**
 * Filter thumbnail tile used both in the floating CameraFilterStrip (width 76, 60×60 thumb)
 * and in the 4-column grid inside CameraSettingsSheet (fillWidth, h 52 thumb).
 */
RippleButton {
    id: root

    property var preset: null
    property bool selected: false
    property bool inSheet: false
    property Item previewSource: null

    focusPolicy: Qt.NoFocus
    leftPadding: 0; rightPadding: 0; topPadding: 0; bottomPadding: 0
    implicitWidth: root.inSheet ? 72 : CameraStyle.filterTileWidth
    implicitHeight: root.inSheet ? (CameraStyle.filterTileSheetHeight + 36) : (CameraStyle.filterTile + 36)
    buttonRadius: root.inSheet ? CameraStyle.radiusFilterTileSheet : CameraStyle.radiusFilterTileStrip
    buttonRadiusPressed: CameraStyle.radiusSmall
    colBackground: root.selected
        ? CameraStyle.colSecondaryContainer
        : (root.inSheet ? CameraStyle.colSurfaceHighest : "transparent")
    colBackgroundHover: root.selected
        ? CameraStyle.colSecondaryContainerHover
        : CameraStyle.colSurfaceHighestHover
    colRipple: root.selected
        ? CameraStyle.colSecondaryContainerActive
        : CameraStyle.colSurfaceHighestActive
    scale: down ? 0.95 : 1.0

    Behavior on scale {
        enabled: !CameraStyle.reducedMotion
        animation: CameraStyle.motionSpatial.numberAnimation.createObject(this)
    }

    contentItem: Item {
        ColumnLayout {
            anchors.fill: parent
            anchors.topMargin: 6
            anchors.bottomMargin: 8
            anchors.leftMargin: root.inSheet ? 6 : 8
            anchors.rightMargin: root.inSheet ? 6 : 8
            spacing: 6

            ClippingRectangle {
                Layout.alignment: Qt.AlignHCenter
                Layout.fillWidth: root.inSheet
                implicitWidth: root.inSheet ? 60 : CameraStyle.filterTile
                implicitHeight: root.inSheet ? CameraStyle.filterTileSheetHeight : CameraStyle.filterTile
                radius: root.inSheet ? CameraStyle.radiusFilterThumbSheet : CameraStyle.radiusFilterThumbStrip
                color: CameraStyle.colViewfinder

                // Stylized fallback silhouette (matches prototype) when no live frame is bound
                Item {
                    id: swatchBase
                    anchors.fill: parent
                    visible: root.previewSource === null

                    Rectangle { anchors.fill: parent; color: CameraStyle.colSurfaceHighest }
                    Rectangle {
                        anchors.right: parent.right; anchors.top: parent.top
                        anchors.rightMargin: 6; anchors.topMargin: 6
                        width: 14; height: 22; radius: 3
                        color: CameraStyle.colTertiaryContainer
                    }
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        width: 30; height: 16; radius: 15
                        color: CameraStyle.colPrimaryContainer
                    }
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom; anchors.bottomMargin: 13
                        width: 16; height: 18; radius: 8
                        color: CameraStyle.colTertiary
                    }
                }

                ShaderEffectSource {
                    id: liveProxy
                    anchors.fill: parent
                    visible: root.previewSource !== null && (root.preset?.id ?? "none") === "none"
                    sourceItem: root.previewSource
                    sourceRect: (root.previewSource && root.previewSource.contentRect && root.previewSource.contentRect.width > 8)
                        ? root.previewSource.contentRect
                        : Qt.rect(0, 0, 0, 0)
                    live: root.visible && root.previewSource !== null
                    hideSource: false
                }

                MultiEffect {
                    anchors.fill: parent
                    visible: (root.preset?.id ?? "none") !== "none"
                    source: root.previewSource !== null ? liveProxy : swatchBase
                    brightness: root.preset?.brightness ?? 0.0
                    contrast: root.preset?.contrast ?? 0.0
                    saturation: root.preset?.saturation ?? 0.0
                    colorization: root.preset?.colorization ?? 0.0
                    colorizationColor: root.preset?.tint ?? CameraStyle.colFlash
                }
            }

            StyledText {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
                text: root.preset ? String(root.preset.name ?? "") : ""
                font.family: CameraStyle.fontMain
                font.pixelSize: CameraStyle.textFormCaption
                font.weight: Font.Bold
                color: root.selected ? CameraStyle.colOnSecondaryContainer : CameraStyle.colOnSurface
            }
        }
    }
}
