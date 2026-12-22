pragma ComponentBehavior: Bound
import QtQuick
import qs.services
import qs.music

// 10 Uploads (§9.11): list; missing artist → "Unknown artist"; a failed file keeps a
// badge and stays clickable; an expired session keeps the list visible but disabled.
MusicPage {
    id: root
    readonly property var tracks: query.items.map(t => (t.artists || []).length ? t : Object.assign({}, t, { artists: [Translation.tr("Unknown artist")] }))
    property var failed: ({})
    readonly property bool expired: query.status === "expired"
    MusicQuery {
        id: query
        params: MusicStore.signedIn ? { op: "uploads" } : null
    }
    function play(index) {
        const t = root.tracks[index];
        if (!MusicStore.caps.uploadsPlayback || root.expired) return;
        MusicStore.backend.call({ op: "playUpload", videoId: t.videoId }, result => {
            const copy = Object.assign({}, root.failed);
            if (result.ok) delete copy[t.videoId];
            else copy[t.videoId] = true;
            root.failed = copy;
        });
    }
    listRows: query.ok ? root.tracks : []
    delegate: MusicTrackRow {
        readonly property var modelData: root.rowData[index] ?? ({})
        required property int index
        width: root.width
        item: modelData
        itemIndex: index
        count: root.tracks.length
        showAlbum: true
        enabled: !root.expired
        badge: root.failed[modelData.videoId] ? Translation.tr("Could not play") : ""
        onActivated: root.play(index)
    }

    header: Column {
        width: root.width
        spacing: MusicStyle.gap
        MusicHero {
            width: parent.width
            spec: MusicStyle.heroSpec.uploads
            caption: Translation.tr("Library · Uploads")
            title: Translation.tr("Uploads")
            side: MusicBanner {
                caption: Translation.tr("Your files")
                title: Translation.tr("Played with your session")
                body: MusicStore.caps.uploadsPlayback ? "" : Translation.tr("Playback of uploads is not available yet.")
                background: MusicStyle.colSurfaceHighest
                foreground: MusicStyle.colOnSurface
                ornamentShape: "Clover4Leaf"
            }
            MusicButton {
                visible: root.tracks.length > 0 && MusicStore.caps.uploadsPlayback
                kind: "filled"
                size: MusicStyle.heroActionSize
                symbol: "play_arrow"
                label: Translation.tr("Play")
                onClicked: root.play(0)
            }
        }
        MusicStatusRow {
            width: parent.width
            visible: root.expired && root.tracks.length > 0
            symbol: "lock_clock"
            text: Translation.tr("Your session expired")
            actionLabel: Translation.tr("Reconnect")
            onRetry: MusicStore.signIn()
        }
        MusicQueryState {
            width: parent.width
            query: query
            signInRequired: true
            emptySymbol: "upload"
            emptyTitle: Translation.tr("No uploaded files")
        }
    }
}
