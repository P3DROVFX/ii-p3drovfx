import QtQuick
import qs.music

// Grid helper: how many columns of `cell` fit in `width`, and the stretched cell width.
QtObject {
    property real width: 0
    property real cell: MusicStyle.cardWidth
    property real gap: MusicStyle.shelfGap
    property int minColumns: MusicStyle.gridColumnsMin
    readonly property int columns: Math.max(minColumns, Math.floor((width + gap) / (cell + gap)))
    readonly property real cellWidth: Math.floor((width - gap * (columns - 1)) / columns)
    function rows(list) {
        const out = [];
        for (let i = 0; i < (list || []).length; i += columns) out.push({ offset: i, items: list.slice(i, i + columns) });
        return out;
    }
}
