pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import qs.services
import qs.music

// Related tab (§9.18): refreshes when the track changes and scrolls back to the top.
ListView {
    id: root
    readonly property string videoId: MusicPlayer.current?.videoId || ""
    clip: true
    spacing: MusicStyle.rowGap
    boundsBehavior: Flickable.StopAtBounds
    reuseItems: true
    ScrollBar.vertical: ScrollBar {}
    MusicQuery {
        id: query
        params: root.videoId ? { op: "related", videoId: root.videoId, limit: MusicStyle.radioLimit } : null
        onItemsChanged: root.positionViewAtBeginning()
    }
    model: query.ok ? query.items : []
    delegate: MusicTrackRow {
        required property var modelData
        required property int index
        width: root.width
        item: modelData
        itemIndex: index
        count: query.items.length
        showLike: false
        onActivated: MusicPlayer.playCollection(query.items, index, Translation.tr("Related"))
    }
    header: MusicQueryState {
        width: root.width
        query: query
        skeletonCount: 6
        emptySymbol: "explore"
        emptyTitle: Translation.tr("No related songs")
    }
}
