pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// Dock E · player inside the tab bar: one 72 bar; the player is a segment of it right
// after the current tab, with previous / pause / next. Changing tab slides it along.
Item {
    id: root
    property var track: null
    readonly property bool hasTrack: !!track
    readonly property Item originItem: hasTrack ? segment : bar
    // The player follows the current tab; off the tabs (artist, album…) it follows Home.
    readonly property int split: Math.max(0, probe.currentIndex) + 1
    signal expandRequested()
    signal contextMenuRequested()

    implicitWidth: bar.width
    implicitHeight: MusicStyle.dockBarHeight

    MusicDockNav { id: probe; visible: false; to: 0 }

    MusicDockSurface {
        id: bar
        width: row.implicitWidth + MusicStyle.dockBarPad * 2
        height: MusicStyle.dockBarHeight
        radius: height / 2
        color: MusicStyle.colFloatingSurface
        onRightClicked: if (root.hasTrack) root.contextMenuRequested()

        Row {
            id: row
            x: MusicStyle.dockBarPad
            anchors.verticalCenter: parent.verticalCenter
            spacing: MusicStyle.dockGap
            move: Transition {
                enabled: MusicStyle.animate
                NumberAnimation {
                    properties: "x"
                    duration: MusicStyle.motion.duration
                    easing.type: MusicStyle.motion.type
                    easing.bezierCurve: MusicStyle.motion.bezierCurve
                }
            }

            MusicDockNav {
                anchors.verticalCenter: parent.verticalCenter
                to: root.split
                itemPad: MusicStyle.dockBarItemPadTight
            }
            Rectangle {
                id: segment
                visible: root.hasTrack
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(MusicStyle.dockTabsPlayer, 424)
                height: MusicStyle.dockBarItem
                radius: height / 2
                color: MusicStyle.colFloatingPrimaryContainer
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onClicked: mouse => {
                        if (mouse.button === Qt.RightButton) root.contextMenuRequested();
                        else root.expandRequested();
                    }
                }
                MusicTapTarget { z: 0; label: Translation.tr("Open Now playing"); radiusValue: segment.radius; onActivated: root.expandRequested() }
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: MusicStyle.dockTabsPad
                    anchors.rightMargin: MusicStyle.dockTabsPad
                    spacing: MusicStyle.gapSmall + 2
                    MusicCover {
                        size: MusicStyle.dockTabsCover
                        shape: "Cookie12Sided"
                        url: root.track?.coverUrl || ""
                        fallbackBackground: MusicStyle.colOnPrimaryContainerSoft
                        fallbackColor: MusicStyle.colOnPrimaryContainer
                    }
                    MusicDockTrackText {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 140
                        track: root.track
                        titleSize: MusicStyle.dockTitleSmall
                        titleLine: MusicStyle.dockTitleSmallLine
                        onActivated: root.expandRequested()
                    }
                    Row {
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 2
                        MixPillButton {
                            anchors.verticalCenter: parent.verticalCenter
                            showLabel: false
                            btnHeight: MusicStyle.dockTabsCtl
                            btnWidth: MusicStyle.dockTabsCtl
                            iconSize: 20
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
                            size: Math.max(MusicStyle.dockTabsPlay, 48)
                            iconPx: MusicStyle.iconMedium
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
                    cornerRadius: segment.radius
                    showTransport: false
                    showArtists: false
                    showPercent: false
                    showExpand: false
                    coverSize: MusicStyle.dockTabsCover
                    coverRadius: 15
                    onExpandRequested: root.expandRequested()
                }
            }
            MusicDockNav {
                anchors.verticalCenter: parent.verticalCenter
                from: root.split
                itemPad: MusicStyle.dockBarItemPadTight
            }
        }
    }
}
