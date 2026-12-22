pragma ComponentBehavior: Bound
import QtQuick
import qs.music

// One row of a card grid. Grids are ListViews of rows (chunks of `columns` items), so the
// page keeps a single scroller with header and footer and only visible rows exist.
Row {
    id: root
    property var items: []
    property var list: []
    property int offset: 0
    property int columns: 1
    property real cardWidth: MusicStyle.cardWidth
    property real coverHeight: cardWidth
    property string sourceName: ""
    property string shape: ""
    property bool leadingNew: false     // first row of the Playlists tab starts with the dashed tile
    spacing: MusicStyle.shelfGap
    bottomPadding: MusicStyle.gapHuge
    MusicNewPlaylistTile {
        visible: root.leadingNew
        cardWidth: root.cardWidth
    }
    Repeater {
        model: root.items
        MusicCard {
            required property var modelData
            required property int index
            item: modelData
            itemIndex: root.offset + index
            list: root.list
            sourceName: root.sourceName
            cardWidth: root.cardWidth
            coverHeight: root.coverHeight
            shape: root.shape
        }
    }

    // Splits a list into rows; the card width fills the available width.
    function chunk(list, columns) {
        const out = [];
        for (let i = 0; i < list.length; i += columns) out.push({ offset: i, items: list.slice(i, i + columns) });
        return out;
    }
}
