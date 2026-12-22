pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// Suggestions for an own playlist (§9.12): radio of the first track minus what is there,
// each row with "Add" (tonal 40).
Column {
    id: root
    property string playlistId: ""
    property string playlistTitle: ""
    property var seed: null
    property var exclude: []
    property var added: ({})
    readonly property var items: query.items.filter(t => t.videoId && !exclude.includes(t.videoId)).slice(0, MusicStyle.playlistSuggestions)
    spacing: MusicStyle.listRowGap
    topPadding: MusicStyle.sectionTop
    visible: items.length > 0
    MusicQuery {
        id: query
        params: root.seed?.videoId ? { op: "radio", videoId: root.seed.videoId, limit: MusicStyle.playlistSuggestions * 2 } : null
    }
    MusicSectionHead {
        width: parent.width
        title: Translation.tr("Suggestions for this playlist")
        subtitle: Translation.tr("Based on the songs already here")
        MusicButton {
            kind: "text"
            symbol: "refresh"
            label: Translation.tr("Refresh")
            onClicked: query.load(true)
        }
    }
    Repeater {
        model: root.items
        MusicTrackRow {
            selectable: false
            id: row
            required property var modelData
            required property int index
            width: root.width
            item: modelData
            itemIndex: index
            count: root.items.length
            showAlbum: true
            showLike: false
            onActivated: MusicPlayer.playCollection([modelData], 0, "")
            MusicButton {
                parent: row.contentItem
                Layout.alignment: Qt.AlignVCenter
                kind: "tonal"
                size: MusicStyle.buttonHeightSmall
                symbol: root.added[row.modelData.videoId] ? "check" : "add"
                label: root.added[row.modelData.videoId] ? Translation.tr("Added") : Translation.tr("Add")
                isEnabled: !root.added[row.modelData.videoId]
                onClicked: MusicStore.addToPlaylist(root.playlistId, root.playlistTitle, row.modelData, result => {
                    if (result.ok) {
                        const copy = Object.assign({}, root.added);
                        copy[row.modelData.videoId] = true;
                        root.added = copy;
                    } else {
                        MusicStore.toast(Translation.tr("Could not add to the playlist"), "error", "error", "", null);
                    }
                })
            }
        }
    }
}
