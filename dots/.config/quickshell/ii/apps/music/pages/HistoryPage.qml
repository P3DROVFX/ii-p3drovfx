pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common.widgets
import qs.services
import qs.music

// 09 Histórico (§9.10): order received, repeats kept ("Repeated" on the 2nd consecutive
// occurrence), no dates or day groups. History sync row only with caps.historySync.
MusicPage {
    id: root
    pager: query
    readonly property var tracks: query.items
    MusicQuery {
        id: query
        params: MusicStore.signedIn ? { op: "page", section: "history" } : null
        useCache: false
    }
    model: query.ok ? root.tracks : []
    delegate: MusicTrackRow {
        required property var modelData
        required property int index
        width: root.width
        item: modelData
        itemIndex: index
        count: root.tracks.length
        showAlbum: true
        badge: index > 0 && root.tracks[index - 1]?.videoId === modelData.videoId ? Translation.tr("Repeated") : ""
        onActivated: MusicPlayer.playCollection(root.tracks, index, Translation.tr("History"))
    }

    header: Column {
        width: root.width
        spacing: MusicStyle.gap
        MusicHero {
            width: parent.width
            spec: MusicStyle.heroSpec.history
            caption: Translation.tr("Your account")
            title: Translation.tr("History")
            meta: Translation.tr("In the order received from the service, repeats included.")
            side: MusicStore.caps.historySync ? syncCard : null
            MusicButton {
                visible: root.tracks.length > 0
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "replay"
                label: Translation.tr("Play again")
                onClicked: MusicPlayer.playCollection(root.tracks, 0, Translation.tr("History"))
            }
        }
        Component {
            id: syncCard
            MusicBanner {
                caption: Translation.tr("Sync")
                title: Translation.tr("Send what this app plays to your history")
                body: MusicStore.historySync ? Translation.tr("On for this session.")
                    : Translation.tr("Off. It only applies to this session and does not change your Google Account history setting.")
                background: MusicStyle.colTertiaryContainer
                foreground: MusicStyle.colOnTertiaryContainer
                ornamentShape: "Cookie9Sided"
                StyledSwitch {
                    checked: MusicStore.historySync
                    onClicked: MusicStore.setHistorySync(!MusicStore.historySync)
                }
            }
        }
        MusicTrackHeader {
            width: parent.width
            visible: query.ok && root.tracks.length > 0
            showAlbum: true
        }
        MusicQueryState {
            width: parent.width
            query: query
            signInRequired: true
            emptySymbol: "history"
            emptyTitle: Translation.tr("Nothing has played here yet")
        }
    }
    footer: MusicListFooter {
        width: root.width
        query: query
        endText: Translation.tr("End of your history")
    }
}
