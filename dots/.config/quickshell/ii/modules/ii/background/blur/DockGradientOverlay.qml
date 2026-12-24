import QtQuick
import Qt5Compat.GraphicalEffects
import qs
import qs.services
import qs.modules.common

Item {
    id: dockOverlayRoot
    // The lock's look on this screen (GlobalStates.lockLookFor), handed in by
    // the wallpaper that owns this treatment.
    property bool lockLook: GlobalStates.lockLookActive
    property string screenName: ""
    anchors.fill: parent

    // The source must use this overlay's screen coordinate space. Keeping the
    // overlay outside WallpaperImage makes its fade fixed while this capture
    // still reflects the wallpaper's animated pixels.
    required property var sourceItem
    required property int screenWidth
    required property int screenHeight
    // Same zero-extra-pass video edge blur path as BarGradientOverlay.
    property Item shellVideo: null
    property var shellVideoMotion: null
    readonly property bool videoEdgeActive: dockOverlayRoot.shellVideo !== null && videoEdge.status === Loader.Ready

    readonly property var dockInset: dockOverlayRoot.screenName !== ""
        ? (GlobalStates.dockInsets[dockOverlayRoot.screenName] ?? null)
        : null
    readonly property string liveSide: dockInset?.side ?? ""
    // Keep the last valid edge and extent while fading out so hiding the dock
    // dissolves the blur in place instead of jumping to a default edge.
    property string latchedSide: "bottom"
    property real latchedExtent: 56
    onDockInsetChanged: {
        if (dockInset && dockInset.side) {
            latchedSide = dockInset.side;
            if (dockInset.blurExtent > 0)
                latchedExtent = dockInset.blurExtent;
        }
    }

    readonly property bool dockReady: (Config.options.dock?.enable ?? false)
        && !dockOverlayRoot.lockLook
        && !!(dockInset?.revealed)
        && liveSide !== ""
    readonly property bool shouldShowBlur: dockReady && (Config.options.dock?.gradientBlur ?? false)
    readonly property bool shouldShowShadow: dockReady && (Config.options.dock?.edgeShadow ?? false)

    readonly property string side: dockOverlayRoot.liveSide !== "" ? dockOverlayRoot.liveSide : dockOverlayRoot.latchedSide
    readonly property bool isVertical: side === "left" || side === "right"
    readonly property bool isAtEnd: side === "bottom" || side === "right"
    readonly property int dockExtent: Math.max(1, Math.round(dockOverlayRoot.dockInset?.blurExtent ?? dockOverlayRoot.latchedExtent))
    readonly property int fadeSpan: 180
    readonly property int overlaySpan: dockExtent + fadeSpan

    Item {
        id: dockBlurOverlay
        anchors.fill: parent

        visible: opacity > 0.001
        opacity: dockOverlayRoot.shouldShowBlur ? 1.0 : 0.0
        Behavior on opacity {
            NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
        }

        readonly property bool isVertical: dockOverlayRoot.isVertical
        readonly property bool isAtEnd: dockOverlayRoot.isAtEnd
        readonly property int dockExtent: dockOverlayRoot.dockExtent
        readonly property int overlaySpan: dockOverlayRoot.overlaySpan
        // Full blur under the dock, then a long progressive fade past its inner edge.
        readonly property real solidExtent: dockExtent * 0.85
        // Wallpaper captured past the band's end, so the kernel there samples
        // real pixels instead of clamping onto the last row. Two strong radii.
        readonly property int padding: 2 * strongRadius * 2
        readonly property int axisMax: Math.max(1, isVertical ? parent.width : parent.height)
        readonly property int captureSpan: Math.min(axisMax, overlaySpan + padding)
        readonly property int captureX: isVertical ? (isAtEnd ? parent.width - captureSpan : 0) : 0
        readonly property int captureY: !isVertical ? (isAtEnd ? parent.height - captureSpan : 0) : 0
        readonly property int captureW: isVertical ? captureSpan : parent.width
        readonly property int captureH: !isVertical ? captureSpan : parent.height
        // Blur radii at the capture's half resolution: ~20 px and ~48 px on screen.
        readonly property int mediumRadius: 10
        readonly property int strongRadius: 24

        Loader {
            id: videoEdge
            active: dockOverlayRoot.shellVideo !== null && dockBlurOverlay.visible
            x: dockBlurOverlay.isVertical && dockBlurOverlay.isAtEnd ? parent.width - width : 0
            y: !dockBlurOverlay.isVertical && dockBlurOverlay.isAtEnd ? parent.height - height : 0
            width: dockBlurOverlay.isVertical ? dockBlurOverlay.overlaySpan : parent.width
            height: dockBlurOverlay.isVertical ? parent.height : dockBlurOverlay.overlaySpan
            source: Qt.resolvedUrl("VideoEdgeBlur.qml")
            onLoaded: {
                item.video = Qt.binding(() => dockOverlayRoot.shellVideo);
                item.follow = Qt.binding(() => dockOverlayRoot.shellVideoMotion);
                item.edge = Qt.binding(() => dockBlurOverlay.isVertical
                    ? (dockBlurOverlay.isAtEnd ? Qt.RightEdge : Qt.LeftEdge)
                    : (dockBlurOverlay.isAtEnd ? Qt.BottomEdge : Qt.TopEdge));
                item.solid = Qt.binding(() => dockBlurOverlay.solidExtent / Math.max(1, dockBlurOverlay.overlaySpan));
                item.strongSigma = 2 * (dockBlurOverlay.strongRadius + 1) / 3.3333;
                item.mediumSigma = 2 * (dockBlurOverlay.mediumRadius + 1) / 3.3333;
            }
        }

        Item {
            visible: !dockOverlayRoot.videoEdgeActive
            x: dockBlurOverlay.captureX
            y: dockBlurOverlay.captureY
            width: dockBlurOverlay.captureW
            height: dockBlurOverlay.captureH

            // Half resolution: the band is about to be blurred by tens of
            // pixels, so the lost detail never shows and the kernels cost a quarter.
            ShaderEffectSource {
                id: dockBlurCapture
                sourceItem: dockOverlayRoot.sourceItem
                sourceRect: Qt.rect(dockBlurOverlay.captureX, dockBlurOverlay.captureY,
                    dockBlurOverlay.captureW, dockBlurOverlay.captureH)
                width: Math.max(1, Math.round(dockBlurOverlay.captureW / 2))
                height: Math.max(1, Math.round(dockBlurOverlay.captureH / 2))
                textureSize: Qt.size(width, height)
                // Only capture while the overlay is actually on screen.
                live: dockBlurOverlay.visible && !dockOverlayRoot.videoEdgeActive
                hideSource: false
                smooth: true
                visible: false
            }

            GaussianBlur {
                id: mediumBlur
                width: dockBlurCapture.width
                height: dockBlurCapture.height
                source: dockBlurCapture
                radius: dockBlurOverlay.mediumRadius
                samples: dockBlurOverlay.mediumRadius * 2 + 1
                transparentBorder: false
                visible: dockBlurOverlay.visible && !dockOverlayRoot.videoEdgeActive
            }

            GaussianBlur {
                id: strongBlur
                width: dockBlurCapture.width
                height: dockBlurCapture.height
                source: dockBlurCapture
                radius: dockBlurOverlay.strongRadius
                samples: dockBlurOverlay.strongRadius * 2 + 1
                transparentBorder: false
                visible: dockBlurOverlay.visible && !dockOverlayRoot.videoEdgeActive
            }

            ShaderEffectSource {
                id: mediumBlurTexture
                sourceItem: mediumBlur
                hideSource: true
                live: dockBlurOverlay.visible && !dockOverlayRoot.videoEdgeActive
                smooth: true
                visible: false
            }

            ShaderEffectSource {
                id: strongBlurTexture
                sourceItem: strongBlur
                hideSource: true
                live: dockBlurOverlay.visible && !dockOverlayRoot.videoEdgeActive
                smooth: true
                visible: false
            }

            // Full strength under the dock, then a progressive fade past it
            // (reusing barBlur.frag). The padding is drawn transparent.
            ShaderEffect {
                anchors.fill: parent
                property var mediumBlur: mediumBlurTexture
                property var strongBlur: strongBlurTexture
                readonly property real axisLength: Math.max(1, dockBlurOverlay.captureSpan)
                property real bandSolid: dockBlurOverlay.solidExtent / axisLength
                property real bandSize: dockBlurOverlay.overlaySpan / axisLength
                property real alongY: dockBlurOverlay.isVertical ? 0 : 1
                property real fromEnd: dockBlurOverlay.isAtEnd ? 1 : 0
                fragmentShader: Qt.resolvedUrl("../shaders/barBlur.frag.qsb")
            }
        }
    }

    // Soft, non-directional ambient shadow along the dock's edge (pure analytical
    // shader, zero texture reads, independent of the blur gradient toggle).
    Item {
        id: dockShadowOverlay
        anchors.fill: parent

        visible: opacity > 0.001
        opacity: dockOverlayRoot.shouldShowShadow ? 1.0 : 0.0
        Behavior on opacity {
            NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
        }

        readonly property int axisMax: Math.max(1, dockOverlayRoot.isVertical ? parent.width : parent.height)
        readonly property int bandSpan: Math.min(axisMax, dockOverlayRoot.overlaySpan)

        ShaderEffect {
            x: dockOverlayRoot.isVertical && dockOverlayRoot.isAtEnd ? parent.width - width : 0
            y: !dockOverlayRoot.isVertical && dockOverlayRoot.isAtEnd ? parent.height - height : 0
            width: dockOverlayRoot.isVertical ? dockShadowOverlay.bandSpan : parent.width
            height: dockOverlayRoot.isVertical ? parent.height : dockShadowOverlay.bandSpan
            property real bandSolid: (dockOverlayRoot.dockExtent * 0.5) / Math.max(1, dockShadowOverlay.bandSpan)
            property real strength: 0.22
            property real alongY: dockOverlayRoot.isVertical ? 0 : 1
            property real fromEnd: dockOverlayRoot.isAtEnd ? 1 : 0
            fragmentShader: Qt.resolvedUrl("../shaders/dockEdgeShadow.frag.qsb")
        }
    }
}
