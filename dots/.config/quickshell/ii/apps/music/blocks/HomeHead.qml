import QtQuick
import qs.services
import qs.music

// Head of a feed block: title in the look's voice, optional page arrows, extra actions.
MusicSectionHead {
    id: root
    property string look: "rail"
    property bool arrows: false
    property bool atStart: false
    property bool atEnd: false
    signal shift(int direction)

    titleSize: look === "immersive" ? MusicStyle.immersiveSectionTitle : MusicStyle.textSectionSize
    MusicIconButton {
        visible: root.arrows
        symbol: "chevron_left"
        label: Translation.tr("Previous")
        kind: "layer"
        size: MusicStyle.iconButtonSmall
        isEnabled: !root.atStart
        onClicked: root.shift(-1)
    }
    MusicIconButton {
        visible: root.arrows
        symbol: "chevron_right"
        label: Translation.tr("Next")
        kind: "layer"
        size: MusicStyle.iconButtonSmall
        isEnabled: !root.atEnd
        onClicked: root.shift(1)
    }
}
