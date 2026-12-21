pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common.widgets
import qs.services
import qs.music
import "SourceHelpers.js" as SH

// 09 Histórico (§9.10): order received, repeats kept ("Repeated" on the 2nd consecutive
// occurrence), no dates or day groups. History sync row only with caps.historySync.
MusicPage {
    id: root
    pager: query
    readonly property var tracks: MusicSources.online ? query.items : SH.normalizeTracks(MusicSources.history, MusicSources.current)
    readonly property var playableTracks: root.tracks.filter(t => MusicSources.isTrackPlayable(t))
    function playableIndexFor(trackIndex) {
        if (trackIndex < 0 || trackIndex >= root.tracks.length) return -1;
        if (!MusicSources.isTrackPlayable(root.tracks[trackIndex])) return -1;
        let rel = 0;
        for (let i = 0; i < trackIndex; i++) {
            if (MusicSources.isTrackPlayable(root.tracks[i])) rel++;
        }
        return rel;
    }
    MusicQuery {
        id: query
        params: MusicSources.online && MusicStore.signedIn ? { op: "page", section: "history" } : null
        useCache: false
    }
    function playContinuation() {
        return MusicSources.online ? { query: query } : null;
    }
    model: (!MusicSources.online || query.ok) ? root.tracks : []
    delegate: MusicTrackRow {
        required property var modelData
        required property int index
        width: root.width
        item: modelData
        itemIndex: index
        count: root.tracks.length
        showAlbum: true
        badge: index > 0 && root.tracks[index - 1]?.videoId === modelData.videoId ? Translation.tr("Repeated") : ""
        onActivated: {
            const playIdx = root.playableIndexFor(index);
            if (playIdx < 0) return;
            MusicPlayer.playCollection(root.playableTracks, playIdx, Translation.tr("History"), "history", "", root.playContinuation());
        }
    }

    header: Column {
        width: root.width
        spacing: MusicStyle.gap
        SourceStateBanner {
            width: parent.width
        }
        MusicHero {
            width: parent.width
            spec: MusicStyle.heroSpec.history
            caption: MusicSources.online ? Translation.tr("Your account")
                : MusicSources.local ? Translation.tr("From this computer")
                : Translation.tr("From the server")
            title: Translation.tr("History")
            meta: MusicSources.online
                ? Translation.tr("In the order received from the service, repeats included.")
                : MusicSources.local
                ? Translation.tr("Recently played from your local folders.")
                : Translation.tr("Recently played on %1.").arg(MusicSources.name)
            side: MusicSources.online && MusicStore.caps.historySync ? syncCard : null
            MusicButton {
                visible: root.tracks.length > 0
                isEnabled: root.playableTracks.length > 0
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "replay"
                label: Translation.tr("Play again")
                onClicked: MusicPlayer.playCollection(root.playableTracks, 0, Translation.tr("History"), "history", "", root.playContinuation())
            }
            MusicIconButton {
                visible: root.tracks.length > 1 && MusicStore.caps.shuffle
                isEnabled: root.playableTracks.length > 1
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "shuffle"
                label: Translation.tr("Shuffle")
                onClicked: MusicPlayer.playShuffled(root.playableTracks, Translation.tr("History"), "history", "", root.playContinuation())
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
        MusicQueryState {
            width: parent.width
            visible: MusicSources.online
            query: query
            signInRequired: true
            emptySymbol: "history"
            emptyTitle: Translation.tr("Nothing has played here yet")
        }
        MusicEmptyState {
            width: parent.width
            visible: !MusicSources.online && !MusicSources.loading && root.tracks.length === 0
            kind: "empty"
            symbol: "history"
            title: Translation.tr("Nothing has played here yet")
        }
    }
    footer: MusicListFooter {
        width: root.width
        query: query
        endText: Translation.tr("End of your history")
    }
}
