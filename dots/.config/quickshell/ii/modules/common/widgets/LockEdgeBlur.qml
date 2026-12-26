import QtQuick

// Qt sizes the layer effect to the item, even if sourceRect includes extra
// room for shadows. Draw that padding at 1:1 so the content never shrinks.
Item {
    id: root
    property var source
    required property var motion

    ShaderEffect {
        anchors.fill: parent
        anchors.margins: root.source?.sourceRect.x ?? 0
        readonly property var source: root.source
        readonly property real blur: root.motion.blur
        readonly property real visibleWidth: root.motion.visibleWidth + 48 * (1 - root.motion.fold)
        readonly property vector2d extent: Qt.vector2d(width, height)
        fragmentShader: Qt.resolvedUrl("shaders/lockEdge.frag.qsb")
    }
}
