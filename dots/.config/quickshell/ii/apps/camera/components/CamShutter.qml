import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.camera

/**
 * Primary 88×88 shutter button with MaterialShape morphing (no rotation):
 * - Photo idle:     Circle        (p / onp)   photo_camera
 * - Photo counting: Cookie9Sided  (p / onp)   close
 * - Video idle:     Circle        (p / onp)   videocam
 * - Video rec:      Cookie12Sided (erc / er)  stop
 *
 * Badge sits outside center calculation at top-right (x +6 out, y -2).
 */
Item {
    id: root

    property string mode: "photo"
    property bool recording: false
    property bool counting: false
    property string badgeText: ""
    property bool enabled: true

    signal clicked()

    implicitWidth: CameraStyle.shutter
    implicitHeight: CameraStyle.shutter

    readonly property int currentShape: root.recording
        ? MaterialShape.Shape.Cookie12Sided
        : (root.counting ? MaterialShape.Shape.Cookie9Sided : MaterialShape.Shape.Circle)
    readonly property color fillColor: root.recording ? CameraStyle.colErrorContainer : CameraStyle.colPrimary
    readonly property color iconColor: root.recording ? CameraStyle.colError : CameraStyle.colOnPrimary
    readonly property string iconName: root.mode === "video"
        ? (root.recording ? "stop" : "videocam")
        : (root.counting ? "close" : "photo_camera")
    readonly property string tooltipText: root.mode === "video"
        ? (root.recording ? Translation.tr("Stop recording") : Translation.tr("Start recording"))
        : (root.counting ? Translation.tr("Cancel timer") : Translation.tr("Take photo"))

    RippleButton {
        id: btn
        anchors.fill: parent
        enabled: root.enabled
        focusPolicy: Qt.NoFocus
        leftPadding: 0; rightPadding: 0; topPadding: 0; bottomPadding: 0
        buttonRadius: CameraStyle.pill(CameraStyle.shutter)
        colBackground: "transparent"
        colBackgroundHover: "transparent"
        colRipple: "transparent"
        opacity: root.enabled ? 1 : 0.38
        scale: down && root.enabled ? 0.95 : 1.0

        Behavior on scale {
            enabled: !CameraStyle.reducedMotion
            animation: CameraStyle.motionSpatial.numberAnimation.createObject(this)
        }

        contentItem: Item {
            MaterialShape {
                id: shape
                anchors.centerIn: parent
                implicitSize: CameraStyle.shutter
                shape: root.currentShape
                color: root.fillColor

                Behavior on color {
                    animation: CameraStyle.motionFast.colorAnimation.createObject(this)
                }
            }

            MaterialSymbol {
                anchors.centerIn: shape
                text: root.iconName
                iconSize: CameraStyle.shutterIcon
                fill: 1
                color: root.iconColor

                Behavior on color {
                    animation: CameraStyle.motionFast.colorAnimation.createObject(this)
                }
            }
        }

        onClicked: root.clicked()

        StyledToolTip {
            text: root.tooltipText
            extraVisibleCondition: btn.hovered
        }
    }

    // Timer / burst badge: absolute child, never shifts icon center.
    Rectangle {
        visible: root.badgeText.length > 0 && root.mode === "photo"
        x: root.width - width + 6
        y: -2
        height: CameraStyle.badgeHeight
        width: Math.max(CameraStyle.badgeHeight, badgeLabel.implicitWidth + 16)
        radius: CameraStyle.pill(CameraStyle.badgeHeight)
        color: CameraStyle.colTertiaryContainer
        z: 2

        StyledText {
            id: badgeLabel
            anchors.centerIn: parent
            text: root.badgeText
            font.family: CameraStyle.fontMain
            font.pixelSize: CameraStyle.textCaption
            font.weight: Font.Bold
            color: CameraStyle.colOnTertiaryContainer
        }
    }
}
