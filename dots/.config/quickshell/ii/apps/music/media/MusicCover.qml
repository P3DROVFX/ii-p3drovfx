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
    // Static rotation of the shape outline (the picture stays upright).
    property real shapeRotation: 0

    property bool thumbFailed: false
    onUrlChanged: thumbFailed = false

    readonly property bool useShape: root.shape.length > 0
    readonly property real dpr: Screen.devicePixelRatio || 1
    readonly property int pxW: Math.max(1, Math.round((root.width || root.size) * root.dpr))
    readonly property int pxH: Math.max(1, Math.round((root.height || root.size) * root.dpr))
    readonly property int decodePx: Math.min(1200, Math.max(60, Math.ceil(Math.max(root.pxW, root.pxH) / 60) * 60))
    readonly property string rawUrl: MusicStyle.normalizeImageUrl(root.url)
    readonly property string resizedUrl: MusicStyle.thumb(root.url, root.decodePx)
    readonly property string effectiveUrl: (root.thumbFailed || !root.resizedUrl) ? root.rawUrl : root.resizedUrl
    readonly property bool hasImage: root.effectiveUrl.length > 0 && sourceImage.status === Image.Ready

    implicitWidth: root.size
    implicitHeight: root.size

    // Rounded rectangle backdrop & clip for non-shaped covers.
    ClippingRectangle {
        anchors.fill: parent
        visible: !root.useShape
        radius: root.radius
        color: root.fallbackBackground
    }

    // Async fetch + decode image; rectangular covers reuse the cached pixmap
    // inside ClippingRectangle, shaped covers mask via an offscreen layer.
    Image {
        id: sourceImage
        anchors.fill: parent
        source: root.effectiveUrl
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: true
        visible: false
        layer.enabled: root.useShape
        sourceSize: Qt.size(root.decodePx, root.decodePx)
        onStatusChanged: {
            if (status === Image.Error && !root.thumbFailed
                && root.resizedUrl !== root.rawUrl && root.rawUrl.length > 0) {
                root.thumbFailed = true;
            }
        }
    }

    // Non-shaped cover clipped cleanly to root.radius.
    ClippingRectangle {
        anchors.fill: parent
        visible: !root.useShape && root.hasImage
        radius: root.radius
        color: "transparent"
        Image {
            anchors.fill: parent
            source: root.hasImage ? root.effectiveUrl : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: false
            cache: true
            sourceSize: Qt.size(root.decodePx, root.decodePx)
        }
    }

    Loader {
        anchors.fill: parent
        active: root.useShape
        sourceComponent: Item {
            // Visible fallback shape while loading or on error.
            MaterialShape {
                id: fallbackShape
                anchors.fill: parent
                visible: !root.hasImage
                implicitSize: root.size
                shape: fallbackShape.getShape(root.shape)
                color: root.fallbackBackground
                rotation: mask.rotation
            }
            // Offscreen opaque mask texture so the cover never inherits fallback alpha.
            Item {
                id: maskBox
                anchors.fill: parent
                visible: false
                layer.enabled: true
                MaterialShape {
                    id: mask
                    anchors.fill: parent
                    implicitSize: root.size
                    shape: mask.getShape(root.shape)
                    color: "black"
                    rotation: root.shapeRotation
                    NumberAnimation on rotation {
                        from: root.shapeRotation
                        to: root.shapeRotation + 360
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
