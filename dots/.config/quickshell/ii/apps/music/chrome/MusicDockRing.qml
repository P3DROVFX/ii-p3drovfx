pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import qs.modules.common.functions
import qs.services
import qs.music

// Dock D · single pill with ring: everything in one 84 capsule. Round cover inside a
// progress ring, title, pause, and the tabs on a recessed track.
Item {
    id: root
    property var track: null
    property bool preview: false
    readonly property bool hasTrack: !!track
    readonly property Item originItem: capsule
    readonly property real progress: !MusicPlayer.hasTrack ? (preview ? 0.35 : 0)
        : MusicPlayer.durationMs > 0 ? Math.max(0, Math.min(1, MusicPlayer.positionMs / MusicPlayer.durationMs)) : 0
    signal expandRequested()
    signal contextMenuRequested()

    implicitWidth: capsule.width
    implicitHeight: MusicStyle.dockRingHeight

    MusicDockSurface {
        id: capsule
        width: row.implicitWidth + MusicStyle.dockBarPad + MusicStyle.dockMiniPadX
        height: MusicStyle.dockRingHeight
        radius: height / 2
        color: MusicStyle.colFloatingSurface
        onRightClicked: if (root.hasTrack) root.contextMenuRequested()

        RowLayout {
            id: row
            anchors.verticalCenter: parent.verticalCenter
            x: MusicStyle.dockBarPad
            spacing: MusicStyle.dockSplitGap

            Item {
                id: ring
                visible: root.hasTrack
                implicitWidth: MusicStyle.dockRing
                implicitHeight: MusicStyle.dockRing
                readonly property real r: (MusicStyle.dockRing - MusicStyle.dockRingStroke) / 2 - 1
                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeColor: ColorUtils.transparentize(MusicStyle.colOutline, 0.5)
                        strokeWidth: MusicStyle.dockRingStroke
                        fillColor: "transparent"
                        PathAngleArc {
                            centerX: MusicStyle.dockRing / 2
                            centerY: MusicStyle.dockRing / 2
                            radiusX: ring.r
                            radiusY: ring.r
                            startAngle: -90
                            sweepAngle: 360
                        }
                    }
                    ShapePath {
                        strokeColor: MusicStyle.colPrimary
                        strokeWidth: MusicStyle.dockRingStroke
                        fillColor: "transparent"
                        capStyle: ShapePath.RoundCap
                        PathAngleArc {
                            centerX: MusicStyle.dockRing / 2
                            centerY: MusicStyle.dockRing / 2
                            radiusX: ring.r
                            radiusY: ring.r
                            startAngle: -90
                            sweepAngle: 360 * root.progress
                        }
                    }
                }
                MusicCover {
                    anchors.centerIn: parent
                    size: MusicStyle.dockRingCover
                    radius: MusicStyle.dockRingCover / 2
                    url: root.track?.coverUrl || ""
                }
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: root.expandRequested() }
                MusicTapTarget { label: Translation.tr("Open Now playing"); radiusValue: width / 2; onActivated: root.expandRequested() }
            }
            MusicDockTrackText {
                visible: root.hasTrack
                Layout.preferredWidth: MusicStyle.dockRingText
                track: root.track
                tint: MusicStyle.colOnSurface
                titleSize: MusicStyle.dockTitleSmall
                titleLine: MusicStyle.dockTitleSmallLine
                onActivated: root.expandRequested()
            }
            Row {
                visible: root.hasTrack
                Layout.alignment: Qt.AlignVCenter
                spacing: MusicStyle.dockGap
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
                    kind: "text-neutral"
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
                    kind: "filled"
                    fillIcon: true
                    busy: MusicPlayer.isLoading
                    size: MusicStyle.dockRingPlay
                    iconPx: MusicStyle.dockPlayIconLarge
                    onClicked: MusicPlayer.togglePlay()
                }
                MusicIconButton {
                    anchors.verticalCenter: parent.verticalCenter
                    symbol: "skip_next"
                    label: Translation.tr("Next")
                    kind: "text-neutral"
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
                    kind: "text-neutral"
                    size: MusicStyle.dockTabsCtl
                    iconPx: MusicStyle.iconNormal
                    onClicked: MusicStore.openQueuePanel()
                }
            }
            Rectangle {
                Layout.leftMargin: root.hasTrack ? MusicStyle.dockGap : 0
                implicitWidth: nav.implicitWidth + MusicStyle.dockRingInsetPad * 2
                implicitHeight: MusicStyle.dockRingInset
                radius: height / 2
                color: MusicStyle.colDockInset
                MusicDockNav {
                    id: nav
                    anchors.centerIn: parent
                    spacing: MusicStyle.dockRingItemGap
                    itemPad: MusicStyle.dockBarItemPadTight
                }
            }
        }
    }
}
