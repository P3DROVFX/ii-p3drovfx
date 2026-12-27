import QtQuick
import qs.services
import qs.music

// Between the two songs of a mix: how they are being mixed. It opens the desk.
NowPlayingStageButton {
    id: root
    required property var np
    required property NowPlayingTurn turn
    property real side: 1
    property real room: 1000           // px between the two songs
    implicitHeight: 44
    corners: 22
    symbol: "instant_mix"
    iconPx: 20
    pad: 18
    text: root.room > 190 ? root.np.mixPreset : ""
    label: Translation.tr("Mixing") + (root.np.mixPreset ? ": " + root.np.mixPreset : "")
    bg: MusicStyle.colTertiaryContainer
    bgHover: MusicStyle.colTertiaryContainer
    bgActive: MusicStyle.colTertiaryContainer
    ink: MusicStyle.colOnTertiaryContainer
    z: 4
    opacity: root.turn.paired ? root.side * root.turn.ease(0.14, 0.3) * (1 - root.turn.ease(0.68, 0.8)) : 0
    visible: opacity > 0 && root.np.deskTab.length > 0
    onClicked: root.np.showTab("desk")
}
