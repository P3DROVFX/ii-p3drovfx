import QtQuick
import qs.music

// Fades a scrolling list of the relief Now Playing out at the edge it continues past. For the
// list's `layer.effect`.
ShaderEffect {
    id: root
    required property Flickable view
    property var source
    readonly property real above: Math.max(0, Math.min(1, (view.contentY - view.originY) / 24))
    readonly property real below: Math.max(0, Math.min(1, (view.originY + view.contentHeight - view.height - view.contentY) / 24))
    property real startClear: -0.01
    property real startSolid: 24 * above / Math.max(1, height)
    property real endSolid: 1 - 24 * below / Math.max(1, height)
    property real endClear: 1.01
    readonly property real vertical: 1
    fragmentShader: Qt.resolvedUrl("../chrome/shaders/edgeFadeMask.frag.qsb")
}
