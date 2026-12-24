import QtQuick
import qs.modules.common

// Analytic masks keep the card and each button to one draw, without
// sampling a copy of the page or blurring any of the controls' content.
ShaderEffect {
    required property real radius
    required property color surface
    required property color accent
    required property color ink
    property real isButton: 0
    readonly property real margin: isButton ? 12 : 22
    property real sideFade: margin
    property real flash: 0
    property real heat: 0
    property real phase: 0
    property real strength: 0
    property vector4d lights: Qt.vector4d(0.07, 0.14, 0.86, 0.94)
    property vector2d pointer: Qt.vector2d(width / 2 - margin, height / 2 - margin)
    readonly property vector2d extent: Qt.vector2d(width, height)

    // Compute a constant-distance path once per frame, in logical pixels.
    // The second half is the first rotated by 180 degrees.
    readonly property vector3d orbit: strength > 0 && !Appearance.reducedMotion ? edgeLight(phase) : Qt.vector3d(0, 0, 0)
    function edgeLight(turn: real): vector3d {
        const w = width - 2 * margin, h = height - 2 * margin
        if (w <= 0 || h <= 0)
            return Qt.vector3d(0, 0, 0)
        const t = turn - Math.floor(turn)
        const r = Math.min(radius, w / 2, h / 2)
        const vertical = h - 2 * r, horizontal = w - 2 * r
        const arc = Math.PI * r / 2
        const d = (t * 2 % 1) * (vertical + horizontal + 2 * arc)
        let x, y
        if (d < vertical) {
            x = 0
            y = h - r - d
        } else if (d < vertical + arc) {
            const a = (d - vertical) / r
            x = r * (1 - Math.cos(a))
            y = r * (1 - Math.sin(a))
        } else if (d < vertical + arc + horizontal) {
            x = r + d - vertical - arc
            y = 0
        } else {
            const a = (d - vertical - arc - horizontal) / r
            x = w - r + r * Math.sin(a)
            y = r * (1 - Math.cos(a))
        }
        return t < 0.5 ? Qt.vector3d(x, y, strength) : Qt.vector3d(w - x, h - y, strength)
    }

    anchors.fill: parent
    anchors.margins: -margin
    visible: GraphicsInfo.api !== GraphicsInfo.Software && status !== ShaderEffect.Error
    fragmentShader: Qt.resolvedUrl("shaders/neural.frag.qsb")

    Behavior on heat {
        enabled: !Appearance.reducedMotion
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
    }
}
