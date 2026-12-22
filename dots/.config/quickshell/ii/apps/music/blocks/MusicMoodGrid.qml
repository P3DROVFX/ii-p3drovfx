pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.music

// Mood tiles from the `moods` op. `group` = -1 uses the first group; `limit` 0 shows all.
GridLayout {
    id: root
    property var items: query.items.length ? (query.items[Math.max(0, group)]?.items || []) : []
    property int group: -1
    property int limit: 0
    property bool loadOwn: true
    columns: width < MusicStyle.narrowBreakpoint ? MusicStyle.gridColumnsMin : MusicStyle.moodColumnsWide
    columnSpacing: MusicStyle.gap
    rowSpacing: MusicStyle.gap
    MusicQuery {
        id: query
        params: root.loadOwn ? { op: "moods" } : null
        extract: d => Array.isArray(d) ? d : d?.sections || []
    }
    Repeater {
        model: root.limit > 0 ? root.items.slice(0, root.limit) : root.items
        MusicMoodTile {
            required property var modelData
            required property int index
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            label: modelData.title || ""
            symbol: MusicStore.moodIcon(modelData.title || "")
            colorIndex: index
            onClicked: MusicNav.go("mood", { id: modelData.params, title: modelData.title })
        }
    }
}
