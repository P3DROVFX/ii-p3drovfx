import QtQuick
import qs.services
import qs.music

// "See all" in the head of a home section that has a page of its own.
MusicButton {
    property var section: null
    visible: MusicStore.signedIn && MusicStore.isListenAgainSection(section)
    kind: "text"
    size: MusicStyle.buttonHeightSmall
    label: Translation.tr("See all")
    onClicked: MusicNav.go("listenagain", { title: section?.title || "" })
}
