import QtQuick
import qs.modules.common

/**
 * A Pixel seen from behind, in the shell's colours. The body and the camera bar
 * are the shapes of assets/images/devices/pixel (whose body is cut short for the
 * Bluetooth cards), drawn whole; the lenses are that artwork.
 */
Item {
    id: root

    property color bodyColor: Appearance.colors.colSecondary
    property color cameraColor: Appearance.colors.colSecondaryContainer
    property real renderScale: 1

    // The artwork's own units: a 105 wide body, shortened to read at icon size.
    readonly property real unit: root.height / 164
    implicitHeight: 34
    implicitWidth: Math.round(root.height * 105 / 164)

    Rectangle {
        anchors.fill: parent
        radius: root.unit * 17
        color: root.bodyColor
        Behavior on color {
            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
        }
    }
    Rectangle {
        id: cameraBar
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.unit * 17
        width: root.unit * 88
        height: root.unit * 29
        radius: height / 2
        color: root.cameraColor
        Behavior on color {
            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
        }
        Image {
            anchors.fill: parent
            source: "file://" + Directories.assetsPath + "/images/devices/pixel/camera_details.svg"
            sourceSize: Qt.size(Math.ceil(width * 2 * root.renderScale), Math.ceil(height * 2 * root.renderScale))
            fillMode: Image.PreserveAspectFit
            smooth: true
            mipmap: true
        }
    }
}
