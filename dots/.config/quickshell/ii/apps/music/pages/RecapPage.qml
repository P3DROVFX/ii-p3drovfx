pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// 17 Recap † (§9.19): only reachable with caps.recap; shows what the service sends.
MusicPage {
    id: root
    readonly property var recap: query.data || ({})
    readonly property var sections: (recap.sections || []).filter(s => (s.items || []).length)
    MusicQuery {
        id: query
        params: ({ op: "recap" })
        extract: d => d?.sections || []
    }
    model: query.ok && recap.available ? root.sections : []
    spacing: MusicStyle.gapLarge
    delegate: MusicShelf {
        required property var modelData
        width: root.width
        section: modelData
    }
    header: Column {
        width: root.width
        MusicHero {
            width: parent.width
            spec: MusicStyle.heroSpec.recap
            caption: Translation.tr("Your recap")
            title: root.recap.title || Translation.tr("Recap")
            meta: root.recap.available === false ? Translation.tr("The service has no recap for this account right now.") : ""
            MusicButton {
                visible: (root.recap.items || []).length > 0
                kind: "filled"
                size: MusicStyle.heroActionSize
                symbol: "play_arrow"
                label: Translation.tr("Play your top songs")
                onClicked: MusicPlayer.playCollection(root.recap.items, 0, Translation.tr("Recap"))
            }
        }
        MusicQueryState {
            width: parent.width
            query: query
            emptyTitle: Translation.tr("No recap yet")
        }
    }
}
