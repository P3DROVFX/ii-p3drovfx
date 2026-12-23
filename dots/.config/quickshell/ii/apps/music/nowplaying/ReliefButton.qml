import QtQuick
import qs.music

// Button of the relief Now Playing: dark glass over the map, or solid ink when `selected`.
NowPlayingStageButton {
    id: root
    required property ReliefMap map
    bg: "transparent"
    bgHover: MusicStyle.reliefHover
    bgActive: MusicStyle.reliefPress
    ink: MusicStyle.reliefInk
    selectedBg: MusicStyle.reliefInk
    selectedInk: MusicStyle.reliefBase
    ReliefGlass {
        z: -2                  // under the button's own background
        anchors.fill: parent
        visible: !root.selected
        map: root.map
        topLeft: root.topLeftRadius
        topRight: root.topRightRadius
        bottomRight: root.bottomRightRadius
        bottomLeft: root.bottomLeftRadius
    }
}
