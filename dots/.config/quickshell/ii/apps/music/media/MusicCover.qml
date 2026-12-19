pragma ComponentBehavior: Bound
import QtQuick
import Qt5Compat.GraphicalEffects
import Quickshell.Widgets
import qs.modules.common.widgets
import qs.music

Item {
    id: root

    property string url: ""
    property real size: MusicStyle.trackCover
    property real radius: MusicStyle.radiusSmall
    property string shape: "" // Nome do MaterialShape.shapeMap; vazio = retângulo com radius
    property string fallbackSymbol: "music_note"
    property color fallbackBackground: MusicStyle.colSurfaceHighest
    property color fallbackColor: MusicStyle.colSubtext
    // Spins only the shape outline (the picture stays upright); paused keeps the angle.
    property bool spinning: false
    property bool spinPaused: false
    property int spinDuration: MusicStyle.npRotation

    readonly property bool useShape: root.shape.length > 0
    readonly property bool hasImage: root.url.length > 0 && sourceImage.status === Image.Ready
    readonly property real dpr: Screen.devicePixelRatio || 1
    readonly property int pxW: Math.round((root.width || root.size) * root.dpr)
    readonly property int pxH: Math.round((root.height || root.size) * root.dpr)

    implicitWidth: root.size
    implicitHeight: root.size

    // A single decode per cover, including the shaped playback variant.
    ClippingRectangle {
        anchors.fill: parent
        radius: root.useShape ? 0 : root.radius
        color: root.useShape ? "transparent" : root.fallbackBackground
        Image {
            id: sourceImage
            anchors.fill: parent
            source: MusicStyle.thumb(root.url, Math.max(root.pxW, root.pxH))
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: true
            visible: !root.useShape
            sourceSize: Qt.size(root.pxW, root.pxH)
        }
    }

    Loader {
        anchors.fill: parent
        active: root.useShape
        sourceComponent: Item {
            // The mask source is a plain wrapper, so the shape's own rotation is in the texture.
            Item {
                id: maskBox
                anchors.fill: parent
                visible: !root.hasImage
                MaterialShape {
                    id: mask
                    anchors.fill: parent
                    implicitSize: root.size
                    shape: mask.getShape(root.shape)
                    // As a mask it must be opaque, or the cover inherits the fallback alpha.
                    color: root.hasImage ? "black" : root.fallbackBackground
                    NumberAnimation on rotation {
                        from: 0
                        to: 360
                        duration: root.spinDuration
                        loops: Animation.Infinite
                        running: root.spinning
                        paused: running && root.spinPaused
                    }
                }
            }
            OpacityMask {
                anchors.fill: parent
                source: sourceImage
                maskSource: maskBox
                visible: root.hasImage
            }
        }
    }

    Loader {
        anchors.centerIn: parent
        active: !root.hasImage
        sourceComponent: MusicIcon {
            symbol: root.fallbackSymbol
            size: Math.round(root.size * MusicStyle.coverFallbackRatio)
            color: root.fallbackColor
        }
    }
}
