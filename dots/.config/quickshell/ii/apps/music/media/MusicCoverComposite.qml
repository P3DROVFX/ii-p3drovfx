pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Widgets
import qs.music

// Playlist without its own cover: 2×2 of the first track covers, outer radius 23 (§7.2).
ClippingRectangle {
    id: root
    property var urls: []
    property string url: ""      // the playlist's own cover wins
    property real size: MusicStyle.heroSideCoverPlaylist
    readonly property var picks: (Array.isArray(root.urls) ? root.urls : []).filter(u => !!u).slice(0, 4)
    implicitWidth: size
    implicitHeight: size
    radius: MusicStyle.cardCoverRadius
    color: MusicStyle.colSurfaceHighest
    MusicCover {
        anchors.fill: parent
        visible: !!root.url || root.picks.length < 4
        size: root.size
        radius: 0
        url: root.url || root.picks[0] || ""
    }
    Grid {
        visible: !root.url && root.picks.length >= 4
        columns: 2
        Repeater {
            model: root.url ? [] : root.picks.length >= 4 ? root.picks : []
            MusicCover {
                required property var modelData
                size: root.size / 2
                radius: 0
                url: modelData
            }
        }
    }
}
