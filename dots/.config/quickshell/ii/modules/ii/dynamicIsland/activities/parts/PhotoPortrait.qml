import QtQuick
import QtQuick.Window
import Quickshell.Widgets
import qs.modules.common
import qs.modules.common.widgets

/** A face, or an app's icon, in a circle on a shape; without a picture, the name's initial or a glyph. */
Item {
    id: portrait

    property string picture: ""
    property string name: ""
    /** For what has neither a picture nor a letter to stand for it. */
    property string symbol: "person"
    property int shape: MaterialShape.Shape.Cookie9Sided
    /** Calling: it turns between two shapes until somebody answers. */
    property bool calling: false
    property real size: 88
    property real pictureScale: 0.76
    property color fill: Appearance.colors.colPrimaryContainer
    property color ink: Appearance.colors.colOnPrimaryContainer
    /** The first letter, in any script with one (this engine's regular expressions know no \p). */
    readonly property string initial: {
        const first = Array.from(portrait.name.trim())[0] ?? "";
        return /^[\d+()#*\s-]?$/.test(first) ? "" : first.toUpperCase();
    }
    readonly property bool hasPicture: photo.status === Image.Ready
    property bool beat: false

    implicitWidth: portrait.size
    implicitHeight: portrait.size
    width: portrait.size
    height: portrait.size

    Timer {
        interval: 700
        repeat: true
        running: portrait.calling && portrait.visible && !Appearance.reducedMotion
        onTriggered: portrait.beat = !portrait.beat
        onRunningChanged: if (!running) portrait.beat = false
    }
    HoverHandler {
        id: pointer
    }
    MaterialShape {
        id: backdrop
        anchors.fill: parent
        implicitSize: portrait.size
        shape: portrait.beat || (pointer.hovered && !portrait.calling) ? MaterialShape.Shape.Cookie12Sided : portrait.shape
        color: portrait.fill
        Behavior on color {
            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(backdrop)
        }
    }
    ClippingRectangle {
        anchors.centerIn: parent
        width: Math.round(portrait.size * portrait.pictureScale)
        height: width
        radius: width / 2
        color: "transparent"
        visible: portrait.hasPicture
        Image {
            id: photo
            anchors.fill: parent
            source: portrait.picture === "" ? "" : /^(file|https?):/.test(portrait.picture) ? portrait.picture : "file://" + portrait.picture
            sourceSize: Qt.size(Math.ceil(width * Screen.devicePixelRatio), Math.ceil(height * Screen.devicePixelRatio))
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
        }
    }
    StyledText {
        anchors.centerIn: parent
        visible: !portrait.hasPicture && portrait.initial !== ""
        text: portrait.initial
        font.family: Appearance.font.family.title
        font.pixelSize: Math.round(portrait.size * 0.46)
        font.variableAxes: ({ "wght": 760, "wdth": 104, "ROND": 100 })
        color: portrait.ink
    }
    MaterialSymbol {
        anchors.centerIn: parent
        visible: !portrait.hasPicture && portrait.initial === ""
        text: portrait.symbol
        fill: 1
        iconSize: Math.round(portrait.size * 0.52)
        color: portrait.ink
    }
}
