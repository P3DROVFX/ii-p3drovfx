import QtQuick
import qs.music

// Ordering or filtering half a list lies: while `active`, brings every page of the query.
QtObject {
    id: root
    property MusicQuery query: null
    property bool active: false
    property int limit: 5000
    readonly property bool working: active && !!query && query.status === "ready" && query.hasMore
        && !query.moreError && query.items.length < limit
    readonly property bool due: working && !query.loadingMore
    onDueChanged: if (due) Qt.callLater(() => { if (root.due) root.query.more(); })
}
