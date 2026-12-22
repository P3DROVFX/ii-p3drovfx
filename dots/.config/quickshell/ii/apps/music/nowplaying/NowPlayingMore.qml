pragma ComponentBehavior: Bound
import QtQuick
import qs.services
import qs.music

// The recommendations under the queue, the same in every Now Playing: title, filters and songs.
// `view` gives the sizes and colours (NowPlayingUpNext, or the object NowPlayingQueue makes).
Column {
    id: root
    required property var view
    required property NowPlayingSuggestions suggestions
    signal chosen(int index)
    onChosen: index => root.suggestions.play(index)
    visible: root.suggestions.visibleBlock || root.suggestions.filters.length > 0

    Item {
        width: parent.width
        height: root.view.big ? 60 : 48
        MusicIcon {
            id: icon
            x: root.view.big ? 0 : 8
            anchors.verticalCenter: parent.verticalCenter
            symbol: "auto_awesome"
            size: root.view.big ? 24 : 18
            color: root.view.ink
        }
        MusicText {
            anchors.left: icon.right
            anchors.leftMargin: root.view.big ? 10 : 6
            anchors.right: refresh.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            text: Translation.tr("Recommendations")
            elide: Text.ElideRight
            axes: root.view.big ? MusicStyle.axesMarqueeText : null
            color: root.view.ink
            font.pixelSize: root.view.big ? 24 : 15
            font.weight: Font.Bold
        }
        NowPlayingStageButton {
            id: refresh
            anchors.right: parent.right
            anchors.rightMargin: root.view.big ? 10 : 2
            anchors.verticalCenter: parent.verticalCenter
            visible: root.suggestions.canRefresh
            implicitWidth: root.view.big ? 44 : 40
            implicitHeight: 40
            symbol: "refresh"
            iconPx: 20
            label: Translation.tr("Refresh recommendations")
            bg: "transparent"
            bgHover: root.view.rowHover
            bgActive: root.view.rowActive
            ink: root.view.ink
            onClicked: root.suggestions.load(true)
        }
    }
    MusicChipRow {
        width: parent.width
        height: visible ? implicitHeight + 12 : 0
        visible: root.suggestions.filters.length > 0
        items: root.suggestions.filters
        selectedId: MusicPlayer.queueRecFilter
        onSelected: id => MusicPlayer.setQueueRecFilter(id)
        scheme: ({
            colOnSurface: root.view.ink,
            colSurfaceHigh: root.view.rowColor,
            colSurfaceHighest: root.view.rowHover,
            colLayer2Active: root.view.rowActive,
            colOnSecondaryContainer: root.view.nowInk,
            colSecondaryContainer: root.view.nowBg,
            colSecondaryContainerHover: root.view.nowBg,
            colSecondaryContainerActive: root.view.nowBg
        })
    }
    Column {
        width: parent.width
        // The songs of the last filter wait here for the ones of the new.
        opacity: root.suggestions.loading && root.suggestions.items.length > root.suggestions.refillAt ? 0.45 : 1
        Behavior on opacity {
            enabled: MusicStyle.animate
            NumberAnimation { duration: MusicStyle.motionFast.duration }
        }
        Repeater {
            model: root.suggestions.rows
            Item {
                id: rec
                required property string videoId
                required property int index
                width: root.width
                height: root.view.pitch
                NowPlayingUpNextRow {
                    width: parent.width
                    view: root.view
                    song: root.suggestions.songs[rec.videoId]
                    first: rec.index === 0
                    last: rec.index === root.suggestions.rows.count - 1
                    onChosen: root.chosen(rec.index)
                }
            }
        }
    }
    MusicText {
        width: parent.width
        visible: root.suggestions.shown && text.length > 0
        text: root.suggestions.note
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        topPadding: 14
        bottomPadding: 14
        color: root.view.sub
        font.pixelSize: MusicStyle.textBodySize
    }
    NowPlayingStageButton {
        anchors.horizontalCenter: parent.horizontalCenter
        visible: root.suggestions.shown && root.suggestions.failed
        implicitHeight: 40
        symbol: "refresh"
        text: Translation.tr("Try again")
        bg: root.view.rowColor
        bgHover: root.view.rowHover
        bgActive: root.view.rowActive
        ink: root.view.ink
        onClicked: root.suggestions.load(true)
    }
}
