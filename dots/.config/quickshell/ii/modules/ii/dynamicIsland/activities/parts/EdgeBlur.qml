import QtQuick

/**
 * Both ends of a strip going out of focus, more the closer to the edge. Use as
 * `layer.effect`, on an item with some room above and below what it draws: past the
 * layer there is nothing to blur with.
 */
ShaderEffect {
    property var source
    /** How far in from each edge it reaches. */
    property real band: 64
    property real maxRadius: 12
    /** How much of it each end has, 0 to 1. */
    property real startAmount: 1
    property real endAmount: 1
    property real edgeOpacity: 0.25
    readonly property real itemWidth: width
    readonly property real itemHeight: height
    fragmentShader: Qt.resolvedUrl("shaders/edgeBlur.frag.qsb")
}
