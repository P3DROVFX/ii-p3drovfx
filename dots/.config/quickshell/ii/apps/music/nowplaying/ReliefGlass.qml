import QtQuick
import qs.music

// A piece of dark glass over the relief map. The blur is the map's own, shared by all of them;
// the vertex shader finds which part of the page is behind. Inside a layer, `target` is where
// that layer sits on the page.
ShaderEffect {
    id: root
    required property ReliefMap map
    property rect target: Qt.rect(0, 0, map.width, map.height)
    property real topLeft: 0
    property real topRight: topLeft
    property real bottomRight: topLeft
    property real bottomLeft: topLeft

    // Uniforms.
    property vector4d area: Qt.vector4d(target.x / Math.max(1, map.width), target.y / Math.max(1, map.height),
        target.width / Math.max(1, map.width), target.height / Math.max(1, map.height))
    property var behind: root.map.blurred
    property vector2d size: Qt.vector2d(width, height)
    property vector4d corners: Qt.vector4d(topLeft, topRight, bottomRight, bottomLeft)
    readonly property color glass: MusicStyle.reliefGlass
    property vector4d tint: Qt.vector4d(glass.r, glass.g, glass.b, glass.a)
    vertexShader: Qt.resolvedUrl("shaders/reliefGlass.vert.qsb")
    fragmentShader: Qt.resolvedUrl("shaders/reliefGlass.frag.qsb")
}
