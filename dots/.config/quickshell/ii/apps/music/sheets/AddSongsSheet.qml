pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// Add songs to an own playlist (§10.2): search Songs, `add` 40 per row turns into "Added".
// The playlist page reloads as additions land (MusicStore.playlistChanged).
MusicSideSheet {
    id: root
    property var args: ({})
    property var added: ({})
    property var sending: ({})
    property string term: ""
    signal done()

    title: Translation.tr("Add songs")
    owner: args.title || ""
    symbol: "playlist_add"
    onCloseRequested: done()
    Keys.onEscapePressed: done()
    Component.onCompleted: field.focusField()

    MusicQuery {
        id: query
        params: root.term ? { op: "search", query: root.term, filter: "songs" } : null
    }
    Timer {
        id: debounce
        interval: MusicStyle.searchDebounce
        onTriggered: root.term = field.text.trim()
    }
    function mark(map, id, value) {
        const copy = Object.assign({}, root[map]);
        if (value) copy[id] = true;
        else delete copy[id];
        root[map] = copy;
    }

    MusicField {
        id: field
        Layout.fillWidth: true
        leadingSymbol: "search"
        placeholder: Translation.tr("Search songs")
        onTextEdited: debounce.restart()
        onAccepted: root.term = text.trim()
    }
    MusicText {
        Layout.fillWidth: true
        visible: query.status === "empty"
        text: Translation.tr("No results for “%1”").arg(root.term)
        color: MusicStyle.colSubtext
        font.pixelSize: MusicStyle.textBodySize
    }
    MusicSkeleton {
        Layout.fillWidth: true
        visible: query.busy
        shown: visible
        variant: "rows"
        count: 4
    }
    ColumnLayout {
        Layout.fillWidth: true
        spacing: MusicStyle.rowGap
        Repeater {
            model: query.ok ? query.items : []
            MusicTrackRow {
                id: row
                required property var modelData
                required property int index
                Layout.fillWidth: true
                item: modelData
                itemIndex: index
                count: query.items.length
                showLike: false
                onActivated: MusicPlayer.playCollection([modelData], 0, "")
                MusicButton {
                    parent: row.contentItem
                    kind: root.added[row.modelData.videoId] ? "text" : "tonal"
                    size: MusicStyle.buttonHeightSmall
                    symbol: root.added[row.modelData.videoId] ? "check" : "add"
                    label: root.added[row.modelData.videoId] ? Translation.tr("Added") : ""
                    busy: !!root.sending[row.modelData.videoId]
                    isEnabled: !root.added[row.modelData.videoId]
                    onClicked: {
                        root.mark("sending", row.modelData.videoId, true);
                        MusicStore.addToPlaylist(root.args.playlistId, root.args.title, row.modelData, result => {
                            root.mark("sending", row.modelData.videoId, false);
                            if (result.ok) root.mark("added", row.modelData.videoId, true);
                            else MusicStore.toast(Translation.tr("Could not add to the playlist"), "error", "error", "", null);
                        });
                    }
                }
            }
        }
    }

    footer: MusicButton {
        Layout.fillWidth: true
        kind: "filled"
        size: MusicStyle.heroActionSize
        label: Translation.tr("Done")
        onClicked: root.done()
    }
}
