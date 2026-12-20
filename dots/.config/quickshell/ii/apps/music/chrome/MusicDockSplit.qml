pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// Dock A · split pill: player and tabs side by side on one 72 line, joined by 8 corners
// (player 36 8 8 36, tabs 8 36 36 8). Player always at the left hand.
Item {
    id: root
    property var track: null
    readonly property bool hasTrack: !!track
    readonly property Item originItem: hasTrack ? player : tabs
    signal expandRequested()
    signal contextMenuRequested()

    implicitWidth: row.implicitWidth
    implicitHeight: MusicStyle.dockBarHeight

    Row {
        id: row
        spacing: MusicStyle.dockGap

        MusicDockSurface {
            id: player
            visible: root.hasTrack
            width: MusicStyle.dockSplitPlayer
            height: MusicStyle.dockBarHeight
            topLeftRadius: MusicStyle.dockMiniRadius
            bottomLeftRadius: MusicStyle.dockMiniRadius
            topRightRadius: MusicStyle.dockJoinRadius
            bottomRightRadius: MusicStyle.dockJoinRadius
            color: MusicStyle.colFloatingPrimaryContainer
            onRightClicked: root.contextMenuRequested()
            onLeftClicked: root.expandRequested()

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: MusicStyle.dockMiniPadX
                anchors.rightMargin: MusicStyle.dockMiniPadX
                spacing: MusicStyle.dockSplitGap
                MusicCover {
                    size: MusicStyle.dockCover
                    shape: "Cookie12Sided"
                    url: root.track?.coverUrl || ""
                    fallbackBackground: MusicStyle.colOnPrimaryContainerSoft
                    fallbackColor: MusicStyle.colOnPrimaryContainer
                }
                MusicDockTrackText {
                    Layout.fillWidth: true
                    track: root.track
                    showSource: true
                    onActivated: root.expandRequested()
                }
                MusicIconButton {
                    visible: MusicStore.caps.like || (root.hasTrack && !MusicSources.isOnlineTrack(root.track))
                    symbol: "favorite"
                    label: Translation.tr("Like")
                    kind: "onpc-ghost"
                    fillIcon: MusicStore.likeState(root.track) === "yes"
                    size: MusicStyle.dockSplitLike
                    iconPx: MusicStyle.iconNormal
                    onClicked: MusicStore.toggleLike(root.track)
                }
                MusicIconButton {
                    symbol: MusicPlayer.isPlaying || MusicPlayer.isLoading ? "pause" : "play_arrow"
                    label: MusicPlayer.isPlaying ? Translation.tr("Pause") : Translation.tr("Play")
                    kind: "onpc"
                    fillIcon: true
                    busy: MusicPlayer.isLoading
                    size: MusicStyle.dockSplitPlay
                    iconPx: MusicStyle.dockPlayIcon
                    onClicked: MusicPlayer.togglePlay()
                }
            }
        }

        MusicDockSurface {
            id: tabs
            width: nav.implicitWidth + MusicStyle.dockBarPad * 2
            height: MusicStyle.dockBarHeight
            readonly property real joined: root.hasTrack ? MusicStyle.dockJoinRadius : MusicStyle.dockMiniRadius
            topLeftRadius: joined
            bottomLeftRadius: joined
            topRightRadius: MusicStyle.dockMiniRadius
            bottomRightRadius: MusicStyle.dockMiniRadius
            color: MusicStyle.colFloatingSurface
            MusicDockNav {
                id: nav
                anchors.centerIn: parent
            }
        }
    }
}
