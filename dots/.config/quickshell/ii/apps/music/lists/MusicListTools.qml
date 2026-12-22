pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// Filter field and order of a track list. The page keeps the state; this only edits it.
GridLayout {
    id: root
    property string sort: "order"
    property string filter: ""
    property string orderLabel: Translation.tr("Most recent")
    property bool loadingAll: false
    signal sortPicked(string id)
    signal filterPicked(string text)

    columns: width < MusicStyle.narrowBreakpoint ? 1 : 3
    columnSpacing: MusicStyle.gap
    rowSpacing: MusicStyle.gapSmall
    MusicField {
        Layout.fillWidth: root.columns === 1
        Layout.preferredWidth: MusicStyle.listFilterWidth
        leadingSymbol: "search"
        placeholder: Translation.tr("Filter this list")
        text: root.filter
        onTextEdited: value => root.filterPicked(value)
    }
    MusicChipRow {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        Layout.preferredWidth: 0
        items: [
            { id: "order", label: root.orderLabel },
            { id: "title", label: Translation.tr("Title") },
            { id: "artist", label: Translation.tr("Artist") },
            { id: "album", label: Translation.tr("Album") },
            { id: "plays", label: Translation.tr("Most played") }
        ]
        selectedId: root.sort
        onSelected: id => root.sortPicked(id)
    }
    MusicText {
        visible: root.loadingAll
        text: Translation.tr("Loading the rest…")
        color: MusicStyle.colSubtext
        font.pixelSize: MusicStyle.textSmallSize
    }
}
