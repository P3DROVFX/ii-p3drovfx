pragma ComponentBehavior: Bound
import QtQuick
import Qt5Compat.GraphicalEffects
import Quickshell.Widgets
import qs.modules.common.widgets
import qs.music
import "MusicShapeMorph.js" as MusicShapeMorph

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

    // While `lifted` (hover), a square cover turns from its rounded corners into this
    // MaterialShape and back. The mask only exists while the shape is on screen.
    property string hoverShape: ""
    property bool lifted: false
    readonly property bool canMorph: !root.useShape && root.hoverShape.length > 0 && root.width > 0 && Math.abs(root.width - root.height) < 1
    property real morph: root.lifted && root.canMorph ? 1 : 0
    Behavior on morph {
        enabled: MusicStyle.animate
        MusicSpring {}
    }
    readonly property bool morphing: root.canMorph && (root.lifted || root.morph !== 0)
    readonly property bool morphShown: root.morphing && morphLoader.item !== null && morphLoader.item.painted

    // Set by covers that resize while they are on screen, so the picture is decoded once.
    property real decodeSize: 0
    // A picture that arrives while the cover is on screen fades in instead of appearing.
    property bool fadeIn: false
    property real arrived: root.hasImage ? 1 : 0
    Behavior on arrived {
        enabled: root.fadeIn && root.visible && root.hasImage && MusicStyle.animate
        NumberAnimation { duration: 260; easing.type: Easing.OutCubic }
    }
    property bool thumbFailed: false
    onUrlChanged: thumbFailed = false

    readonly property bool useShape: root.shape.length > 0
    readonly property real dpr: Screen.devicePixelRatio || 1
    readonly property int pxW: Math.max(1, Math.round((root.width || root.size) * root.dpr))
    readonly property int pxH: Math.max(1, Math.round((root.height || root.size) * root.dpr))
    readonly property int decodePx: Math.min(1200, Math.max(60, Math.ceil((root.decodeSize > 0 ? root.decodeSize * root.dpr : Math.max(root.pxW, root.pxH)) / 60) * 60))
    readonly property string rawUrl: MusicStyle.normalizeImageUrl(root.url)
    readonly property string resizedUrl: MusicStyle.thumb(root.url, root.decodePx)
    readonly property string effectiveUrl: (root.thumbFailed || !root.resizedUrl) ? root.rawUrl : root.resizedUrl
    readonly property bool hasImage: root.effectiveUrl.length > 0 && sourceImage.status === Image.Ready

    // From one shape to another: MaterialShape's own morph, eased to the pace of the hover spring.
    component ShapeSwap: NumberAnimation {
        duration: Math.round(MusicStyle.motion.duration * 0.8)
        easing.type: Easing.BezierSpline
        easing.bezierCurve: [0.3, 0.35, 0.2, 1.02, 1, 1]
    }

    implicitWidth: root.size
    implicitHeight: root.size

    // Rounded rectangle backdrop & clip for non-shaped covers.
    ClippingRectangle {
        anchors.fill: parent
        visible: !root.useShape && !root.morphShown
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
        layer.enabled: root.useShape || root.morphing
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
        visible: !root.useShape && root.hasImage && !root.morphShown
        opacity: root.arrived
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
                animation: ShapeSwap {}
                anchors.fill: parent
                visible: root.arrived < 1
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
                    animation: ShapeSwap {}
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
                        paused: running && (root.spinPaused || !MusicPlayer.windowVisible)
                    }
                }
            }
            OpacityMask {
                anchors.fill: parent
                source: sourceImage
                maskSource: maskBox
                visible: root.hasImage
                opacity: root.arrived
            }
        }
    }

    Loader {
        id: morphLoader
        anchors.fill: parent
        active: root.morphing
        sourceComponent: Item {
            // The rounded rectangle stays until the first outline is painted.
            property bool painted: false
            Item {
                id: morphMask
                anchors.fill: parent
                visible: false
                layer.enabled: true
                Canvas {
                    readonly property var from: MusicShapeMorph.square(root.radius / Math.max(1, root.width))
                    readonly property var to: MusicShapeMorph.shape(root.hoverShape)
                    readonly property real progress: Math.max(0, root.morph)
                    anchors.fill: parent
                    onFromChanged: requestPaint()
                    onToChanged: requestPaint()
                    onProgressChanged: requestPaint()
                    onPaint: {
                        const ctx = getContext("2d");
                        ctx.clearRect(0, 0, width, height);
                        ctx.fillStyle = "black";
                        MusicShapeMorph.fill(ctx, from, to, progress, Math.min(width, height));
                    }
                    onPainted: parent.parent.painted = true
                }
            }
            Rectangle {
                id: morphFallback
                anchors.fill: parent
                visible: false
                color: root.fallbackBackground
                layer.enabled: !root.hasImage
            }
            OpacityMask {
                anchors.fill: parent
                visible: parent.painted
                source: root.hasImage ? sourceImage : morphFallback
                maskSource: morphMask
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
