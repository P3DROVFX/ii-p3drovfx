import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.camera

/**
 * M3E toggle row (h 64, radius 12) matching SettingsSheet.dc.html & IMPLEMENTATION_PLAN.md §8.2.
 */
Rectangle {
    id: root

    property string symbol: ""
    property int shapeKind: MaterialShape.Shape.Sunny
    property string caption: ""
    property string valueText: ""
    property bool checked: false
    property bool enabled: true

    signal toggled()

    Layout.fillWidth: true
    implicitHeight: CameraStyle.rowHeight
    radius: CameraStyle.radiusSmall
    color: root.checked
        ? (pointer.containsMouse && root.enabled ? CameraStyle.colSecondaryContainerHover : CameraStyle.colSecondaryContainer)
        : (pointer.containsMouse && root.enabled ? CameraStyle.colSurfaceHighestHover : CameraStyle.colSurfaceHighest)
    opacity: root.enabled ? 1 : 0.38

    Behavior on color {
        animation: CameraStyle.motionFast.colorAnimation.createObject(this)
    }

    MouseArea {
        id: pointer
        anchors.fill: parent
        enabled: root.enabled
        hoverEnabled: true
        cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: root.toggled()
    }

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
                id: badgeShape
                anchors.centerIn: parent
                implicitSize: CameraStyle.rowShape
                shape: root.checked ? CameraStyle.morphOf(root.shapeKind) : root.shapeKind
                color: root.checked ? CameraStyle.colTertiaryContainer : CameraStyle.colSurfaceHigh

                Behavior on color {
                    animation: CameraStyle.motionFast.colorAnimation.createObject(this)
                }
            }

            MaterialSymbol {
                anchors.centerIn: badgeShape
                text: root.symbol
                iconSize: CameraStyle.buttonIcon
                fill: root.checked ? 1 : 0
                color: root.checked ? CameraStyle.colOnTertiaryContainer : CameraStyle.colSubtext

                Behavior on color {
                    animation: CameraStyle.motionFast.colorAnimation.createObject(this)
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            spacing: 0

            StyledText {
                Layout.fillWidth: true
                text: root.caption
                font.family: CameraStyle.fontMain
                font.pixelSize: CameraStyle.textFormCaption
                font.weight: Font.Bold
                font.letterSpacing: 0.2
                color: root.checked ? CameraStyle.colOnSecondaryContainer : CameraStyle.colOnSurface
                elide: Text.ElideRight
            }

            StyledText {
                Layout.fillWidth: true
                text: root.valueText
                font.family: CameraStyle.fontMain
                font.pixelSize: CameraStyle.textBody
                font.weight: Font.Bold
                color: root.checked ? CameraStyle.colOnSecondaryContainer : CameraStyle.colOnSurface
                elide: Text.ElideRight
            }
        }

        // Custom M3E switch track (52×32) + thumb (24 on / 16 off)
        Rectangle {
            Layout.alignment: Qt.AlignVCenter
            implicitWidth: CameraStyle.switchWidth
            implicitHeight: CameraStyle.switchHeight
            radius: CameraStyle.pill(CameraStyle.switchHeight)
            color: root.checked ? CameraStyle.colOnSecondaryContainer : CameraStyle.colOutline

            Behavior on color {
                animation: CameraStyle.motionFast.colorAnimation.createObject(this)
            }

            Rectangle {
                id: thumb
                readonly property int sz: root.checked ? CameraStyle.switchThumbOn : CameraStyle.switchThumbOff
                width: sz
                height: sz
                radius: sz / 2
                anchors.verticalCenter: parent.verticalCenter
                x: root.checked ? (parent.width - sz - 4) : 8
                color: root.checked ? CameraStyle.colSecondaryContainer : CameraStyle.colSubtext

                Behavior on x {
                    enabled: !CameraStyle.reducedMotion
                    animation: CameraStyle.motionSpatial.numberAnimation.createObject(this)
                }
                Behavior on width {
                    enabled: !CameraStyle.reducedMotion
                    animation: CameraStyle.motionSpatial.numberAnimation.createObject(this)
                }
                Behavior on height {
                    enabled: !CameraStyle.reducedMotion
                    animation: CameraStyle.motionSpatial.numberAnimation.createObject(this)
                }
                Behavior on color {
                    animation: CameraStyle.motionFast.colorAnimation.createObject(this)
                }
            }
        }
    }
}
