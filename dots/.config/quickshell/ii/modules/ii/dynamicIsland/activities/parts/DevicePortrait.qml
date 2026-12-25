import QtQuick
import QtQuick.Window
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

/** A device's picture on a shape that answers the pointer; a glyph where there is no picture. A Bluetooth device brings its own of both. */
Item {
    id: portrait

    property var device: null
    property bool connected: true
    property int shape: MaterialShape.Shape.Cookie9Sided
    property real size: 108
    readonly property bool hovered: pointer.hovered
    property string source: BluetoothDeviceImages.sourceFor(portrait.device)
    property color fill: ColorUtils.mix(Appearance.colors.colPrimaryContainer, Appearance.colors.colPrimary, 0.72)
    property color ink: Appearance.colors.colOnPrimaryContainer
    /** The picture's share of the shape. */
    property real pictureScale: 0.8
    property string symbol: portrait.device ? Icons.getBluetoothDeviceMaterialSymbol(portrait.device.icon || "") : "bluetooth"

    implicitWidth: portrait.size
    implicitHeight: portrait.size

    /** Something about the device changed: it nods. */
    function nudge() {
        if (!Appearance.reducedMotion)
            nod.restart();
    }

    HoverHandler {
        id: pointer
    }
    MaterialShape {
        id: backdrop
        anchors.fill: parent
        implicitSize: portrait.size
        shape: portrait.hovered && portrait.connected ? MaterialShape.Shape.Cookie12Sided : portrait.shape
        color: portrait.connected ? portrait.fill : Appearance.colors.colSurfaceContainerHighest
        Behavior on color {
            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(backdrop)
        }
    }
    Item {
        id: figure
        anchors.fill: parent
        property real nodScale: 1
        property real hoverScale: portrait.hovered ? 1.07 : 1
        scale: figure.nodScale * figure.hoverScale
        opacity: portrait.connected ? 1 : 0.5
        Behavior on hoverScale {
            enabled: !Appearance.reducedMotion
            NumberAnimation { duration: Appearance.animation.elementMoveEnter.duration; easing.type: Easing.OutBack; easing.overshoot: 2.4 }
        }
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(figure)
        }
        SequentialAnimation {
            id: nod
            NumberAnimation { target: figure; property: "nodScale"; to: 0.88; duration: 90; easing.type: Easing.OutQuad }
            NumberAnimation { target: figure; property: "nodScale"; to: 1; duration: Appearance.animation.elementMoveEnter.duration; easing.type: Easing.OutBack; easing.overshoot: 3 }
        }

        Image {
            id: photo
            anchors.centerIn: parent
            width: Math.round(portrait.size * portrait.pictureScale)
            height: width
            source: portrait.source
            sourceSize: Qt.size(Math.ceil(width * Screen.devicePixelRatio), Math.ceil(height * Screen.devicePixelRatio))
            fillMode: Image.PreserveAspectFit
            smooth: true
            mipmap: true
            visible: portrait.source !== "" && status === Image.Ready
        }
        MaterialSymbol {
            anchors.centerIn: parent
            visible: !photo.visible
            text: portrait.symbol
            fill: 1
            iconSize: Math.round(portrait.size * 0.5)
            color: portrait.connected ? portrait.ink : Appearance.colors.colOnSurfaceVariant
        }
    }
}
