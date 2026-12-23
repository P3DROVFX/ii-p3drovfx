import QtQuick

/** The card of a DockMorphPopup and its shadow, drawn by one shader pass. */
ShaderEffect {
    id: root

    property rect cardRect: Qt.rect(0, 0, 0, 0)
    property real cornerRadius: 0
    property color fillColor: "transparent"
    property color shadowColor: "transparent"
    property vector2d leadAxis: Qt.vector2d(0, -1)
    property real bow: 0
    property real pinch: 0
    property real shadowBlur: 18
    property real shadowDrop: 2

    readonly property vector2d resolution: Qt.vector2d(root.width, root.height)
    readonly property vector4d box: Qt.vector4d(
        root.cardRect.x + root.cardRect.width / 2, root.cardRect.y + root.cardRect.height / 2,
        root.cardRect.width, root.cardRect.height)

    fragmentShader: Qt.resolvedUrl("shaders/dockMorph.frag.qsb")
}
