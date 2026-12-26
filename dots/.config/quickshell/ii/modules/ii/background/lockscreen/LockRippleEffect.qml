pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.modules.common

// Only the wallpaper is a child. Keep the deformation in screen coordinates
// while the wallpaper's own zoom and parallax animate inside this layer.
Item {
    id: root
    anchors.fill: parent
    required property string screenName
    property point origin
    property real progress: 0
    readonly property bool available: (Config.options.lock.rippleEffect ?? true)
        && !Appearance.reducedMotion && GraphicsInfo.api !== GraphicsInfo.Software

    Connections {
        target: GlobalStates

        function onUnlockRippleRequested(screenName, origin) {
            if (screenName !== root.screenName || !root.available)
                return;
            root.origin = origin;
            startDelay.restart();
        }

        function onScreenLockedChanged() {
            if (GlobalStates.screenLocked)
                root.cancelRipple();
        }
    }

    function cancelRipple() {
        startDelay.stop();
        sweep.stop();
    }
    onAvailableChanged: if (!available) cancelRipple()

    // Let the compositor present the first unlock frame before lighting the rim.
    Timer {
        id: startDelay
        interval: Math.round(48 * Appearance.animMultiplier)
        onTriggered: sweep.restart()
    }

    NumberAnimation {
        id: sweep
        target: root
        property: "progress"
        from: 0
        to: 1
        duration: Math.round(1280 * Appearance.animMultiplier)
        easing.type: Easing.Linear // The shader eases the radius separately from the fade.
    }

    layer.enabled: sweep.running
    layer.smooth: true
    layer.effect: ShaderEffect {
        property var source
        readonly property real progress: root.progress
        readonly property vector2d extent: Qt.vector2d(Math.max(1, root.width), Math.max(1, root.height))
        readonly property vector2d origin: Qt.vector2d(root.origin.x, root.origin.y)
        readonly property color accent: Appearance.colors.colPrimary
        fragmentShader: Qt.resolvedUrl("../shaders/unlockRipple.frag.qsb")
    }
}
