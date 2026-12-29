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
            width: Math.max(MusicStyle.dockSplitPlayer, 504)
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
                    Layout.minimumWidth: 140
                    track: root.track
                    showSource: true
                    onActivated: root.expandRequested()
                }
                Row {
                    Layout.alignment: Qt.AlignVCenter
                    spacing: MusicStyle.dockGap
                    MixPillButton {
                        anchors.verticalCenter: parent.verticalCenter
                        showLabel: false
                        btnHeight: MusicStyle.dockTabsCtl
                        btnWidth: MusicStyle.dockTabsCtl
                        iconSize: 20
                        topLeftR: MusicStyle.dockTabsCtl / 2
                        bottomLeftR: MusicStyle.dockTabsCtl / 2
                        topRightR: 8
                        bottomRightR: 8
                    }
                    MusicIconButton {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: MusicStore.caps.like || (root.hasTrack && !MusicSources.isOnlineTrack(root.track))
                        isEnabled: !!root.track?.videoId && MusicSources.canRemoteMutate(MusicSources.sourceKindOf(root.track.videoId))
                        symbol: "favorite"
                        label: Translation.tr("Like")
                        kind: "onpc-ghost"
                        fillIcon: MusicStore.likeState(root.track) === "yes"
                        size: MusicStyle.dockTabsCtl
                        iconPx: MusicStyle.iconNormal
                        onClicked: MusicStore.toggleLike(root.track)
                    }
                    MusicIconButton {
                        anchors.verticalCenter: parent.verticalCenter
                        symbol: "skip_previous"
                        label: Translation.tr("Previous")
                        kind: "onpc-ghost"
                        fillIcon: true
                        isEnabled: MusicPlayer.canPrevious
                        size: MusicStyle.dockTabsCtl
                        iconPx: MusicStyle.iconNormal
                        onClicked: MusicPlayer.previous()
                    }
                    MusicIconButton {
                        anchors.verticalCenter: parent.verticalCenter
                        symbol: MusicPlayer.isPlaying || MusicPlayer.isLoading ? "pause" : "play_arrow"
                        label: MusicPlayer.isPlaying ? Translation.tr("Pause") : Translation.tr("Play")
                        kind: "onpc"
                        fillIcon: true
                        busy: MusicPlayer.isLoading
                        size: MusicStyle.dockSplitPlay
                        iconPx: MusicStyle.dockPlayIcon
                        onClicked: MusicPlayer.togglePlay()
                    }
                    MusicIconButton {
                        anchors.verticalCenter: parent.verticalCenter
                        symbol: "skip_next"
                        label: Translation.tr("Next")
                        kind: "onpc-ghost"
                        fillIcon: true
                        isEnabled: MusicPlayer.canNext
                        size: MusicStyle.dockTabsCtl
                        iconPx: MusicStyle.iconNormal
                        onClicked: MusicPlayer.next()
                    }
                    MusicIconButton {
                        anchors.verticalCenter: parent.verticalCenter
                        symbol: "queue_music"
                        label: Translation.tr("Open queue")
                        kind: "onpc-ghost"
                        size: MusicStyle.dockTabsCtl
                        iconPx: MusicStyle.iconNormal
                        onClicked: MusicStore.openQueuePanel()
                    }
                }
            }

            MixBarOverlay {
                anchors.fill: parent
                z: 5
                curTrack: root.track
                cornerRadius: MusicStyle.dockMiniRadius
                showTransport: false
                showArtists: false
                showPercent: false
                showExpand: false
                coverSize: MusicStyle.dockCover
                coverRadius: 15
                onExpandRequested: root.expandRequested()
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
