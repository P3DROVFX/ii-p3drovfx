pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions as CF
import "../lockscreen"

Item {
    id: lockBlurRoot
    // The lock's look on this screen (GlobalStates.lockLookFor), handed in by
    // the wallpaper that owns this treatment.
    property bool lockLook: GlobalStates.lockLookActive

    required property var sourceItem
    // False until the wallpaper plane has its final size and the image has decoded. Do not build
    // the blur before then: a lock that happens during an autologin boot can otherwise retain an
    // incomplete source texture and leave a blurred/sharp band on the wallpaper.
    required property bool sourceReady
    required property real baseScale
    required property bool lockAnimationActive

    // Set while the overview-style lock animation owns the look: the effects then
    // belong to the backing wallpaper, and the zooming plane stays clean.
    property bool suppressed: false
    // The blur comes and goes while the lock is up, instead of with it: no wave, no wait.
    property bool onDemand: false

    property bool wallpaperIsVideo: false
    // True while the source subtree is actively animating or changing pixels
    // (wallpaper crossfades, separate lockscreen wallpaper fade, video, or settling).
    // Defaulting to true preserves live capture for callers that do not declare stability.
    property bool sourceDynamic: true
    // Opaque key representing the settled visual state of sourceItem; changing it
    // refreshes the non-live capture without tearing down the blur pipeline.
    property var sourceRevision: ""
    // One reversible clock holds the blur layer until the last pixel clears.
    property real blurProgress: 0
    property bool waveMode: false
    property bool fromBottom: false
    readonly property bool waveActive: waveMode && blurProgress > 0 && blurProgress < 1
    readonly property color lockTint: CF.ColorUtils.transparentize(Appearance.colors.colLayer0, 0.7)

    // The overview backing already fills the output. The default wallpaper
    // plane can extend beyond it and move while the lock zoom settles.
    property Item waveViewport: null
    readonly property vector4d waveFrame: {
        const view = waveViewport;
        if (!waveMode || blurProgress >= 1 || !view || view.width <= 0 || view.height <= 0)
            return Qt.vector4d(0, 0, 1, 1);
        const bounds = mapToItem(view, 0, 0, width, height);
        return Qt.vector4d(bounds.x / view.width, bounds.y / view.height,
                           bounds.width / view.width, bounds.height / view.height);
    }

    readonly property real sourceWidth: sourceItem ? sourceItem.width : 0
    readonly property real sourceHeight: sourceItem ? sourceItem.height : 0
    readonly property real configuredBlurRadius: Math.max(0, Math.min(50, Config.options.lock.blur.radius ?? 40))

    readonly property bool blurWanted: lockBlurRoot.lockLook || GlobalStates.scratchpadEmptyOverlayActive

    function syncBlurWanted() {
        wave.stop();
        fade.stop();
        if (!sourceReady) {
            blurProgress = 0;
            return;
        }

        const target = blurWanted ? 1 : 0;
        if (Appearance.reducedMotion) {
            waveMode = false;
            blurProgress = target;
            return;
        }
        if (blurProgress === target)
            return;

        // Latch the geometry only at an endpoint. If the session changes
        // direction mid-wave, reverse the current fade without a cut.
        if (blurProgress === 0) {
            waveMode = lockLook && !onDemand && configuredBlurRadius > 0 && Config.options.lock.blur.enable
                && (Config.options.lock.blur.animateFromCorners ?? true);
            fromBottom = false;
        } else if (blurProgress === 1) {
            fromBottom = waveMode;
        }
        const duration = Math.round((waveMode ? 1750 : 350) * Appearance.animMultiplier
                                    * Math.abs(target - blurProgress));
        if (waveMode) {
            wave.from = blurProgress;
            wave.to = target;
            wave.duration = duration;
            wave.begin();
        } else {
            fadeStep.to = target;
            fadeStep.duration = duration;
            fade.start();
        }
    }

    FrameClock {
        id: wave
        property real from: 0
        property real to: 0
        onSpentChanged: if (running)
            lockBlurRoot.blurProgress = from + (to - from) * eased([0.25, 0.28, 0.54, 0.96])
    }

    SequentialAnimation {
        id: fade
        PauseAnimation { duration: lockBlurRoot.blurWanted && !lockBlurRoot.onDemand ? Math.round(150 * Appearance.animMultiplier) : 0 }
        NumberAnimation {
            id: fadeStep
            target: lockBlurRoot
            property: "blurProgress"
            easing.type: Easing.OutCubic
        }
    }

    onBlurWantedChanged: syncBlurWanted()
    onSourceReadyChanged: syncBlurWanted()
    Component.onCompleted: syncBlurWanted()

    // The plane resizes whenever the wallpaper's real dimensions, the screen geometry or the zoom
    // scale land. Rebuild the effect so it captures the plane again at its new size.
    property bool reloadRequested: false
    onSourceWidthChanged: rebuildTimer.restart();
    onSourceHeightChanged: rebuildTimer.restart();

    Timer {
        id: rebuildTimer
        interval: 100
        repeat: false
        onTriggered: {
            if (!blurLoader.active)
                return;
            lockBlurRoot.reloadRequested = true;
            Qt.callLater(function() {
                lockBlurRoot.reloadRequested = false;
            });
        }
    }

    // Keep both axes on the same texel grid. At normal lock radii these two
    // half-size FP16 targets together cost as much as one full-size RGBA8
    // target. At low radii preserve the wallpaper detail at native resolution.
    readonly property bool reduced: configuredBlurRadius >= 8
    readonly property real pixelRatio: Math.max(1, Screen.devicePixelRatio)
    readonly property real gridScale: reduced ? 0.5 : pixelRatio
    readonly property size gridSize: Qt.size(Math.max(1, Math.round(width * gridScale)),
                                             Math.max(1, Math.round(height * gridScale)))
    readonly property real gridRadius: configuredBlurRadius * gridScale / pixelRatio

    component GaussianPass: ShaderEffect {
        anchors.fill: parent
        required property Item source
        required property vector2d texelStep
        readonly property real radius: lockBlurRoot.gridRadius
        fragmentShader: Qt.resolvedUrl("../shaders/lockGaussian.frag.qsb")
        visible: false
        blending: false
        layer.enabled: lockBlurRoot.configuredBlurRadius > 0
        layer.textureSize: lockBlurRoot.gridSize
        layer.smooth: true
        layer.format: lockBlurRoot.reduced ? ShaderEffectSource.RGBA16F : ShaderEffectSource.RGBA8
    }

    Loader {
        id: blurLoader
        active: (Config.options.lock.blur.enable || GlobalStates.scratchpadEmptyOverlayActive) && lockBlurRoot.sourceReady && !lockBlurRoot.reloadRequested
            && (lockBlurRoot.blurWanted || lockBlurRoot.blurProgress > 0) && !lockBlurRoot.wallpaperIsVideo
            && !lockBlurRoot.suppressed
        anchors.fill: parent
        // The scratchpad uses the ordinary fade. A whole-layer fade would
        // erase the wave before it could reach the opposite edge on unlock.
        opacity: lockBlurRoot.waveMode ? 1 : lockBlurRoot.blurProgress
        sourceComponent: Item {
            anchors.fill: parent
            clip: true

            ShaderEffectSource {
                id: blurSource
                anchors.fill: parent
                sourceItem: lockBlurRoot.configuredBlurRadius > 0 ? lockBlurRoot.sourceItem : null
                textureSize: lockBlurRoot.gridSize
                wrapMode: ShaderEffectSource.ClampToEdge
                live: lockBlurRoot.sourceDynamic
                smooth: true
                visible: false

                function refreshStaticCapture() {
                    if (!lockBlurRoot.sourceDynamic && lockBlurRoot.sourceReady
                            && lockBlurRoot.configuredBlurRadius > 0 && width > 0 && height > 0)
                        blurSource.scheduleUpdate();
                }

                Component.onCompleted: {
                    blurSource.refreshStaticCapture();
                    Qt.callLater(blurSource.refreshStaticCapture);
                }
                onWidthChanged: blurSource.refreshStaticCapture()
                onHeightChanged: blurSource.refreshStaticCapture()
                onTextureSizeChanged: blurSource.refreshStaticCapture()
                onSourceItemChanged: blurSource.refreshStaticCapture()

                Connections {
                    target: lockBlurRoot
                    function onSourceDynamicChanged() {
                        if (!lockBlurRoot.sourceDynamic)
                            blurSource.refreshStaticCapture();
                    }
                    function onSourceRevisionChanged() {
                        blurSource.refreshStaticCapture();
                    }
                    function onSourceReadyChanged() {
                        if (lockBlurRoot.sourceReady)
                            blurSource.refreshStaticCapture();
                    }
                }
            }

            GaussianPass {
                id: horizontal
                source: blurSource
                texelStep: Qt.vector2d(1 / lockBlurRoot.gridSize.width, 0)
            }

            GaussianPass {
                id: vertical
                source: horizontal
                texelStep: Qt.vector2d(0, 1 / lockBlurRoot.gridSize.height)
            }

            // Reveal the cached Gaussian result in the reconstruction pass.
            ShaderEffect {
                anchors.fill: parent
                visible: lockBlurRoot.configuredBlurRadius > 0
                property Item source: vertical
                readonly property real blurOpacity: lockBlurRoot.waveMode ? 1 : lockBlurRoot.blurProgress
                readonly property real waveProgress: lockBlurRoot.waveMode ? lockBlurRoot.blurProgress : 1
                readonly property real fromBottom: lockBlurRoot.fromBottom ? 1 : 0
                readonly property vector4d waveFrame: lockBlurRoot.waveFrame
                readonly property color tint: lockBlurRoot.lockTint
                readonly property vector2d gridSize: Qt.vector2d(lockBlurRoot.gridSize.width, lockBlurRoot.gridSize.height)
                readonly property real reduced: lockBlurRoot.reduced ? 1 : 0
                fragmentShader: Qt.resolvedUrl("../shaders/lockReconstruct.frag.qsb")
            }

            Rectangle {
                anchors.fill: parent
                visible: lockBlurRoot.configuredBlurRadius === 0
                color: lockBlurRoot.lockTint
            }
        }
    }
}
