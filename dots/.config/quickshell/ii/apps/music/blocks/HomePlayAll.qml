import QtQuick
import qs.services
import qs.music

// ▶ in the head of a shelf made of the user's own songs: plays the whole shelf in order.
// The other shelves are suggestions, where each song starts a radio.
MusicIconButton {
    property var section: null
    readonly property var items: section?.items || []
    visible: section?.yours === true && !!items[0]?.videoId
    symbol: "play_arrow"
    label: Translation.tr("Play all")
    kind: "tonal"
    size: MusicStyle.iconButtonSmall
    onClicked: MusicPlayer.playCollection(items, 0, section.title)
}
