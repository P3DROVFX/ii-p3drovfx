import QtQuick
import qs.modules.common

// Analytic masks keep the card and each button to one draw, without
// sampling a copy of the page or blurring any of the controls' content.
ShaderEffect {
    id: neuralSurface
    required property real radius
    required property color surface
    required property color accent
    required property color ink
    property real isButton: 0
    // Compact hosts can limit diffusion to the space inside their bar.
    property real margin: isButton ? 12 : 22
    property real sideFade: margin
    // Local softness of the two button arcs, independent of paint bounds.
    property real diffusion: 1
    property real flash: 0
    property real heat: 0
    // How far a button's two arcs have traveled from `lights` to `pointer`.
    property real follow: 0
    property real phase: 0
    property real strength: 0
    // A second traveling light, for one that splits in two.
    property real phase2: 0
    property real strength2: 0
    // 1 is the full resting light. Lower values dim it and shrink the dots.
    property real vigor: 1
    // Raises a button's resting arcs above those of its neighbors.
    property real emphasis: 0
    // Where the light crosses a button's edge (x, y) and whether it does (0 or 1).
    property vector3d door: Qt.vector3d(0, 0, 0)
    property vector3d wave: Qt.vector3d(0, 0, 0)
    // Normalized resting positions. Cards default to the two lower corners.
    property vector4d lights: isButton > 0.5 ? Qt.vector4d(0.07, 0.14, 0.86, 0.94) : Qt.vector4d(0, 1, 1, 1)
    property vector2d pointer: Qt.vector2d(width / 2 - margin, height / 2 - margin)
    readonly property vector2d extent: Qt.vector2d(width, height)

    // Compute a constant-distance path once per frame, in logical pixels.
    // The second half is the first rotated by 180 degrees.
    readonly property vector3d orbit: strength > 0 && !Appearance.reducedMotion ? edgeLight(phase, strength) : Qt.vector3d(0, 0, 0)
    readonly property vector3d orbit2: strength2 > 0 && !Appearance.reducedMotion ? edgeLight(phase2, strength2) : Qt.vector3d(0, 0, 0)
    function edgeLight(turn: real, power: real): vector3d {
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
        return t < 0.5 ? Qt.vector3d(x, y, power) : Qt.vector3d(w - x, h - y, power)
    }
    // Phases on that same path: the middle of a bottom corner, and a height
    // on either side.
    function cornerPhase(right: bool): real {
        const w = width - 2 * margin, h = height - 2 * margin
        const r = Math.max(0, Math.min(radius, w / 2, h / 2))
        const eighth = Math.PI * r / 4
        const total = 2 * (w + h - 4 * r) + 8 * eighth
        return total <= 0 ? 0 : right ? 0.5 + (h - 2 * r + eighth) / total : 1 - eighth / total
    }
    function sidePhase(right: bool, y: real): real {
        const w = width - 2 * margin, h = height - 2 * margin
        const r = Math.max(0, Math.min(radius, w / 2, h / 2))
        const total = 2 * (w + h - 4 * r) + 2 * Math.PI * r
        const along = Math.max(0, Math.min(h - 2 * r, right ? y - r : h - r - y))
        return total <= 0 ? 0 : (right ? 0.5 : 0) + along / total
    }

    // Send one ring of dots out from a point.
    property int waveDuration: Appearance.animation.elementMoveEnter.duration
    property real waveProgress: 0
    function ripple(x: real, y: real): void {
        if (Appearance.reducedMotion)
            return
        waveAnimation.stop()
        waveProgress = 0
        wave = Qt.binding(() => Qt.vector3d(x, y, waveProgress))
        waveAnimation.start()
    }
    NumberAnimation on waveProgress {
        id: waveAnimation
        running: false
        from: 0
        to: 1
        duration: neuralSurface.waveDuration
        easing.type: Easing.OutQuad
    }

    anchors.fill: parent
    anchors.margins: -margin
    visible: GraphicsInfo.api !== GraphicsInfo.Software && status !== ShaderEffect.Error
    fragmentShader: Qt.resolvedUrl("shaders/neural.frag.qsb")

    Behavior on heat {
        enabled: !Appearance.reducedMotion
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
    }
    Behavior on follow {
        enabled: !Appearance.reducedMotion
        NumberAnimation {
            duration: Appearance.animation.elementMoveEnter.duration
            easing.type: Easing.OutCubic
        }
    }
}
