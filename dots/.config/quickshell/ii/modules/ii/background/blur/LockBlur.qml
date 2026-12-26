pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions as CF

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

    property bool wallpaperIsVideo: false
    // The blurred copy fades in independently from the layer opacity. This keeps the lock
    // entrance progressive even though the Gaussian effect is created lazily.
    property real blurProgress: 0.0

    readonly property real sourceWidth: sourceItem ? sourceItem.width : 0
    readonly property real sourceHeight: sourceItem ? sourceItem.height : 0
    readonly property real configuredBlurRadius: Math.max(0, Math.min(50, Config.options.lock.blur.radius ?? 40))

    readonly property bool blurWanted: lockBlurRoot.lockLook || GlobalStates.scratchpadEmptyOverlayActive

    function startBlurEntrance() {
        blurInAnimation.stop();
        blurOutAnimation.stop();
        blurProgress = 0.0;
        blurInAnimation.start();
    }

    function syncBlurWanted() {
        if (lockBlurRoot.blurWanted) {
            lockBlurRoot.startBlurEntrance();
        } else {
            blurInAnimation.stop();
            blurOutAnimation.stop();
            blurOutAnimation.start();
        }
    }

    // If the shell locks or scratchpad overlay opens before the wallpaper has decoded, defer the entrance clock until the
    // source is actually available; otherwise the blur would finish invisibly and appear at full
    // strength in one frame when sourceReady eventually becomes true.
    onSourceReadyChanged: if (sourceReady && lockBlurRoot.blurWanted)
        startBlurEntrance();

    SequentialAnimation {
        id: blurInAnimation
        PauseAnimation { duration: Math.round(150 * Appearance.animMultiplier) }
        NumberAnimation {
            target: lockBlurRoot
            property: "blurProgress"
            to: 1.0
            duration: Math.round(350 * Appearance.animMultiplier)
            easing.type: Easing.OutCubic
        }
    }

    NumberAnimation {
        id: blurOutAnimation
        target: lockBlurRoot
        property: "blurProgress"
        to: 0.0
        duration: Math.round(350 * Appearance.animMultiplier)
        easing.type: Easing.OutCubic
    }

    // React to blurWanted itself, not to GlobalStates.lockLookActive: lockLook is a per-screen
    // binding updated after that signal, so a handler on it read the old value and ran the
    // exit animation on lock - the blur loaded at radius 0 and the wallpaper stayed sharp.
    onBlurWantedChanged: lockBlurRoot.syncBlurWanted()

    Component.onCompleted: {
        if (lockBlurRoot.blurWanted && sourceReady)
            startBlurEntrance();
    }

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
            && (lockBlurRoot.blurWanted || opacityAnim.running) && !lockBlurRoot.wallpaperIsVideo
            && !lockBlurRoot.suppressed
        anchors.fill: parent
        opacity: lockBlurRoot.blurWanted ? 1.0 : 0.0
        Behavior on opacity {
            SequentialAnimation {
                id: opacityAnim
                PauseAnimation { duration: lockBlurRoot.blurWanted ? Math.round(150 * Appearance.animMultiplier) : 0 }
                NumberAnimation {
                    duration: Math.round(350 * Appearance.animMultiplier)
                    easing.type: Easing.OutCubic
                }
            }
        }
        sourceComponent: Item {
            anchors.fill: parent
            clip: true

            ShaderEffectSource {
                id: blurSource
                anchors.fill: parent
                sourceItem: lockBlurRoot.configuredBlurRadius > 0 ? lockBlurRoot.sourceItem : null
                textureSize: lockBlurRoot.gridSize
                wrapMode: ShaderEffectSource.ClampToEdge
                smooth: true
                visible: false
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

            // Only the reconstruction runs at display resolution for a wide
            // blur. Fading this output leaves both Gaussian layers cached.
            ShaderEffect {
                anchors.fill: parent
                visible: lockBlurRoot.configuredBlurRadius > 0
                opacity: lockBlurRoot.blurProgress
                property Item source: vertical
                readonly property vector2d gridSize: Qt.vector2d(lockBlurRoot.gridSize.width, lockBlurRoot.gridSize.height)
                readonly property real reduced: lockBlurRoot.reduced ? 1 : 0
                fragmentShader: Qt.resolvedUrl("../shaders/lockReconstruct.frag.qsb")
            }

            Rectangle {
                anchors.fill: parent
                color: CF.ColorUtils.transparentize(Appearance.colors.colLayer0, 0.7)
            }
        }
    }
}
