import QtQuick
import qs.modules.common

/**
 * The body of a stacked pill: its progress as a rim round the capsule, and a picture
 * inside it when there is one. One shader for both, so a cover needs no mask of its own.
 */
Item {
    id: rim

    /** 0 to 1; below zero there is nothing to count and no rim. */
    property real progress: -1
    property real chromeOpacity: 1
    property color rimColor: Appearance.colors.colPrimary
    property color trackColor: Appearance.colors.colSecondaryContainer
    property Image art: null
    /** What is laid over the picture, for a word written on it. */
    property color veil: "transparent"
    /** Fills the capsule where there is no picture. */
    property color fill: "transparent"

    readonly property bool hasArt: rim.art !== null && rim.art.status === Image.Ready
    readonly property bool hasRim: rim.progress >= 0
    readonly property real rimWidth: Math.max(2.5, rim.height * 0.095)
    /** The capsule's edge, from the bubble's: clear of the rim, or the ring of surface. */
    readonly property real inset: rim.hasRim ? rim.rimWidth + 1 : Math.max(3, Math.round(rim.height * 0.1))

    // The sweep moves by the pixel. A track's position ticks several times a second and
    // each step would redraw the whole island window for nothing.
    readonly property real perimeter: 2 * Math.max(0, rim.width - rim.height) + Math.PI * rim.height
    readonly property real sweep: !rim.hasRim ? -1
        : Math.min(1, Math.round(rim.progress * rim.perimeter) / Math.max(1, rim.perimeter))
    /** Eased only across a jump (a seek, a new track): a pixel at a time needs no easing. */
    property real shownSweep: rim.sweep
    Behavior on shownSweep {
        enabled: !Appearance.reducedMotion && rim.sweep >= 0 && rim.shownSweep >= 0
            && Math.abs(rim.sweep - rim.shownSweep) > 0.03
        NumberAnimation {
            duration: Appearance.animation.elementMove.duration
            easing.type: Appearance.animation.elementMove.type
            easing.bezierCurve: Appearance.animation.elementMove.bezierCurve
        }
    }

    property real artOpacity: rim.hasArt ? 1 : 0
    Behavior on artOpacity {
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(rim)
    }
    property color shownVeil: rim.veil
    Behavior on shownVeil {
        animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(rim)
    }

    Rectangle {
        anchors.fill: parent
        anchors.margins: rim.inset
        radius: height / 2
        color: rim.fill
        opacity: 1 - rim.artOpacity
    }

    ShaderEffect {
        anchors.fill: parent
        visible: rim.hasRim || rim.art !== null
        property vector2d resolution: Qt.vector2d(width, height)
        property color rimColor: Qt.rgba(rim.rimColor.r, rim.rimColor.g, rim.rimColor.b, rim.rimColor.a * rim.chromeOpacity)
        property color trackColor: Qt.rgba(rim.trackColor.r, rim.trackColor.g, rim.trackColor.b, rim.trackColor.a * rim.chromeOpacity)
        property color veilColor: rim.shownVeil
        property real progress: rim.shownSweep
        property real rimWidth: rim.rimWidth
        property real inset: rim.inset
        property real artAspect: rim.hasArt && rim.art.implicitHeight > 0 ? rim.art.implicitWidth / rim.art.implicitHeight : 1
        property real artOpacity: rim.artOpacity
        property var art: rim.art
        fragmentShader: Qt.resolvedUrl("../shaders/pillRim.frag.qsb")
    }
}
