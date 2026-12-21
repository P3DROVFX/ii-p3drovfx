import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.camera

/**
 * Camera source row (h 68, radius 12) matching SettingsSheet.dc.html & IMPLEMENTATION_PLAN.md §6.10.
 */
RippleButton {
    id: root

    property string name: ""
    property string detail: ""
    property string symbol: "videocam"
    property int shapeKind: MaterialShape.Shape.Cookie6Sided
    property bool selected: false
    property bool away: false

    Layout.fillWidth: true
    focusPolicy: Qt.NoFocus
    enabled: !root.away
    leftPadding: 0; rightPadding: 0; topPadding: 0; bottomPadding: 0
    implicitHeight: CameraStyle.deviceRowHeight
    buttonRadius: CameraStyle.radiusSmall
    buttonRadiusPressed: CameraStyle.radiusSmall
    colBackground: root.selected ? CameraStyle.colPrimaryContainer : CameraStyle.colSurfaceHighest
    colBackgroundHover: root.selected ? CameraStyle.colPrimaryContainerHover : CameraStyle.colSurfaceHighestHover
    colRipple: root.selected ? CameraStyle.colPrimaryContainerActive : CameraStyle.colSurfaceHighestActive
    opacity: root.away ? 0.7 : 1.0
    scale: down && !root.away ? 0.98 : 1.0

    Behavior on scale {
        enabled: !CameraStyle.reducedMotion
        animation: CameraStyle.motionSpatial.numberAnimation.createObject(this)
    }

    contentItem: Item {
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 14
            spacing: 12

            Item {
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: CameraStyle.rowShape
                implicitHeight: CameraStyle.rowShape

                MaterialShape {
                    id: devShape
                    anchors.centerIn: parent
                    implicitSize: CameraStyle.rowShape
                    shape: root.shapeKind
                    color: root.selected ? CameraStyle.colOnPrimaryContainer : CameraStyle.colSecondaryContainer
                }

                MaterialSymbol {
                    anchors.centerIn: devShape
                    text: root.symbol
                    iconSize: CameraStyle.buttonIcon
                    fill: 1
                    color: root.selected ? CameraStyle.colPrimaryContainer : CameraStyle.colOnSecondaryContainer
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                spacing: 0

                StyledText {
                    Layout.fillWidth: true
                    text: root.name
                    font.family: CameraStyle.fontMain
                    font.pixelSize: CameraStyle.textBody
                    font.weight: Font.DemiBold
                    color: root.selected ? CameraStyle.colOnPrimaryContainer : CameraStyle.colOnSurface
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true
                    text: root.detail
                    font.family: CameraStyle.fontMain
                    font.pixelSize: CameraStyle.textCaption
                    font.weight: Font.Medium
                    color: root.selected ? CameraStyle.colOnPrimaryContainer : CameraStyle.colSubtext
                    elide: Text.ElideRight
                }
            }

            MaterialSymbol {
                visible: root.selected
                Layout.alignment: Qt.AlignVCenter
                text: "check_circle"
                iconSize: CameraStyle.iconButtonIcon
                fill: 1
                color: CameraStyle.colOnPrimaryContainer
            }
        }
    }
}
