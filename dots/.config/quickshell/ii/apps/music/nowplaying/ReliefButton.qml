import QtQuick
import qs.music

// Button of the relief Now Playing: dark glass over the map, or solid ink when `selected`.
NowPlayingStageButton {
    id: root
    required property ReliefMap map
    // It changes colour when the ink of the next cover gets to it.
    property real wet: 0
    readonly property color own: root.map.blend(root.map.baseColor, root.map.baseColor2, root.wet)
    readonly property color ownInk: root.map.blend(root.map.inkColor, root.map.inkColor2, root.wet)
    function soak(): void { root.wet = root.map.wetAt(root.mapToItem(root.map, root.width / 2, root.height / 2)); }
    Connections {
        target: root.map
        function onSpreadChanged() { root.soak(); }
    }
    bg: "transparent"
    bgHover: Qt.alpha(root.ownInk, MusicStyle.reliefHover.a)
    bgActive: Qt.alpha(root.ownInk, MusicStyle.reliefPress.a)
    ink: root.ownInk
    selectedBg: root.ownInk
    selectedInk: root.own
    ReliefGlass {
        z: -2                  // under the button's own background
        anchors.fill: parent
        visible: !root.selected
        map: root.map
        glass: Qt.rgba(root.own.r * 0.72, root.own.g * 0.72, root.own.b * 0.72, MusicStyle.reliefGlass.a)
        topLeft: root.topLeftRadius
        topRight: root.topRightRadius
        bottomRight: root.bottomRightRadius
        bottomLeft: root.bottomLeftRadius
    }
}
