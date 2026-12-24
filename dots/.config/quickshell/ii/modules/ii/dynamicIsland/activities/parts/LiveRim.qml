import QtQuick
import qs.modules.common

/**
 * A live card's progress, drawn along the card's own outline, with a light at its tip.
 *
 * Ticks are followed at the pace they come in and anything bigger is eased, so a value
 * that moves once a second still travels. A step under a couple of pixels is simply taken:
 * nobody sees it, and easing it would redraw the island's whole window on every frame.
 */
Item {
    id: rim

    /** 0 to 1, clockwise from the top centre. */
    property real progress: 0
    /** The value already moves on every frame: draw it as it is. */
    property bool live: false
    property real radius: Appearance.rounding.large
    property real rimWidth: 6
    property real inset: 7
    property color rimColor: Appearance.colors.colPrimary
    property color trackColor: Appearance.colors.colSecondaryContainer
    /** The light at the tip, 0 to 1; `flash()` raises it for a moment. */
    property real glow: 1
    property real shown: 0
    property real burst: 0

    readonly property real perimeter: Math.max(1, 2 * (rim.width + rim.height) - 1.72 * rim.radius)

    function flash() {
        if (!Appearance.reducedMotion)
            flare.restart();
    }
    function follow() {
        const travel = Math.abs(rim.progress - rim.shown) * rim.perimeter;
        glide.stop();
        if (rim.live && travel < 40 || Appearance.reducedMotion || travel < 2) {
            rim.shown = rim.progress;
            return;
        }
        const tick = travel < 40;
        glide.duration = tick ? 1000 : Appearance.animation.elementMove.duration * 1.4;
        glide.easing.type = tick ? Easing.Linear : Easing.OutQuint;
        glide.to = rim.progress;
        glide.start();
    }
    onProgressChanged: rim.follow()
    Component.onCompleted: rim.shown = rim.progress

    NumberAnimation {
        id: glide
        target: rim
        property: "shown"
    }
    SequentialAnimation {
        id: flare
        NumberAnimation { target: rim; property: "burst"; to: 1; duration: Appearance.animation.elementMoveSnap.duration; easing.type: Easing.OutQuad }
        NumberAnimation { target: rim; property: "burst"; to: 0; duration: 2 * Appearance.animation.elementMoveEnter.duration; easing.type: Easing.InOutQuad }
    }
    Behavior on glow {
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(rim)
    }
    Behavior on rimColor {
        animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(rim)
    }
    Behavior on trackColor {
        animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(rim)
    }

    ShaderEffect {
        anchors.fill: parent
        property vector2d resolution: Qt.vector2d(width, height)
        property color rimColor: rim.rimColor
        property color trackColor: rim.trackColor
        property real progress: rim.shown
        property real rimWidth: rim.rimWidth
        property real inset: rim.inset
        property real radius: rim.radius
        property real glow: Math.min(1.6, rim.glow + 0.6 * rim.burst)
        fragmentShader: Qt.resolvedUrl("shaders/liveRim.frag.qsb")
    }
}
