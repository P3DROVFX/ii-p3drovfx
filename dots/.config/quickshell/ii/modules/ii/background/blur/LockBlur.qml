import QtQuick
import Qt5Compat.GraphicalEffects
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

            // MultiEffect's reduced blur levels are upsampled for large radii and can expose
            // their tile boundaries on a monitor-sized source. Capture the wallpaper at the exact
            // screen bounds and use the true GaussianBlur implementation. With transparentBorder
            // disabled below, the kernel clamps to the real edge pixels instead of sampling the
            // transparent area outside the source and exposing the sharp wallpaper underneath.
            ShaderEffectSource {
                id: blurSource
                anchors.fill: parent
                sourceItem: lockBlurRoot.sourceItem
                textureSize: Qt.size(Math.max(1, Math.round(width / 2)), Math.max(1, Math.round(height / 2)))
                live: true
                smooth: true
                visible: false
            }

            GaussianBlur {
                anchors.fill: blurSource
                source: blurSource
                // Never animate the radius: Qt5Compat writes the Gaussian weights into the shader
                // source, so every radius value is a new shader, and the wallpaper window keeps a
                // GL pipeline for each until it closes (~35 MiB per lock/unlock). The entrance
                // fades this blurred copy in over the sharp wallpaper instead.
                radius: lockBlurRoot.configuredBlurRadius
                samples: Math.max(3, Math.round(lockBlurRoot.configuredBlurRadius * 2 + 1))
                opacity: lockBlurRoot.blurProgress
                transparentBorder: false
            }

            Rectangle {
                anchors.fill: parent
                color: CF.ColorUtils.transparentize(Appearance.colors.colLayer0, 0.7)
            }
        }
    }
}
