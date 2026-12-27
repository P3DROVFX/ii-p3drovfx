pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// Dock C · vertical pill with cover: the stacked dock's shape (player 40 40 8 8 over the
// tabs 8 8 34 34), but the player's cover fills its right side and fades into the
// container colour; display title, artists on a chip, glass buttons.
Item {
    id: root
    property var track: null
    readonly property bool hasTrack: !!track
    readonly property Item originItem: hasTrack ? player : tabs
    readonly property string chipText: {
        const names = MusicNav.artistsOf(track).map(a => a.name).join(", ");
        const src = String(track?.source || "").trim();
        return [names, src].filter(Boolean).join(" · ");
    }
    signal expandRequested()
    signal contextMenuRequested()

    // An Item root: a ColumnLayout would overwrite implicitWidth with its content's.
    implicitWidth: Math.max(MusicStyle.dockCoverWidth, 720)
    implicitHeight: column.implicitHeight

    ColumnLayout {
    id: column
    anchors.fill: parent
    spacing: MusicStyle.dockGap

    MusicDockSurface {
        id: player
        visible: root.hasTrack
        Layout.fillWidth: true
        Layout.preferredHeight: MusicStyle.dockCoverHeight
        topLeftRadius: MusicStyle.dockCoverRadius
        topRightRadius: MusicStyle.dockCoverRadius
        bottomLeftRadius: MusicStyle.dockJoinRadius
        bottomRightRadius: MusicStyle.dockJoinRadius
        color: MusicStyle.colFloatingPrimaryContainer
        onRightClicked: root.contextMenuRequested()
        onLeftClicked: root.expandRequested()

        MusicDockArt {
            anchors.fill: parent
            url: root.track?.coverUrl || ""
        }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: MusicStyle.dockCoverPadL
            anchors.rightMargin: MusicStyle.dockCoverPadR
            spacing: MusicStyle.gapSmall
            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 160
                spacing: 0
                MusicText {
                    Layout.fillWidth: true
                    text: root.track?.title || ""
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    axes: MusicStyle.axesDisplay
                    color: MusicStyle.colOnPrimaryContainer
                    font.pixelSize: MusicStyle.dockDisplayTitle
                    lineHeightMode: Text.FixedHeight
                    lineHeight: MusicStyle.dockDisplayTitleLine
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: root.expandRequested() }
                    MusicTapTarget { label: Translation.tr("Open Now playing"); onActivated: root.expandRequested() }
                }
                Rectangle {
                    visible: root.chipText.length > 0
                    Layout.topMargin: MusicStyle.gapSmall - 2
                    Layout.preferredWidth: Math.min(chip.implicitWidth + MusicStyle.chipPadX * 2, parent.width)
                    Layout.maximumWidth: parent.width
                    Layout.preferredHeight: MusicStyle.dockCoverChip
                    radius: height / 2
                    color: MusicStyle.colOnPrimaryContainer
                    MusicText {
                        id: chip
                        anchors.fill: parent
                        anchors.leftMargin: MusicStyle.chipPadX
                        anchors.rightMargin: MusicStyle.chipPadX
                        verticalAlignment: Text.AlignVCenter
                        text: root.chipText
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: MusicStyle.colPrimaryContainer
                        font.pixelSize: MusicStyle.textCaptionSize
                        font.weight: Font.Bold
                    }
                }
            }
            MixPillButton {
                showLabel: false
                btnHeight: MusicStyle.dockCoverCtl
                btnWidth: MusicStyle.dockCoverCtl
                iconSize: 20
            }
            MusicIconButton {
                visible: MusicStore.caps.like || (root.hasTrack && !MusicSources.isOnlineTrack(root.track))
                isEnabled: !!root.track?.videoId && MusicSources.canRemoteMutate(MusicSources.sourceKindOf(root.track.videoId))
                symbol: "favorite"
                label: Translation.tr("Like")
                kind: "pc-glass"
                fillIcon: MusicStore.likeState(root.track) === "yes"
                size: MusicStyle.dockCoverCtl
                iconPx: MusicStyle.iconNormal
                onClicked: MusicStore.toggleLike(root.track)
            }
            Row {
                Layout.alignment: Qt.AlignVCenter
                spacing: MusicStyle.dockGap
                MusicIconButton {
                    anchors.verticalCenter: parent.verticalCenter
                    symbol: "skip_previous"
                    label: Translation.tr("Previous")
                    kind: "pc-glass"
                    fillIcon: true
                    isEnabled: MusicPlayer.canPrevious
                    size: MusicStyle.dockCoverCtl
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
                    size: MusicStyle.dockCoverPlay
                    iconPx: MusicStyle.dockPlayIconLarge
                    onClicked: MusicPlayer.togglePlay()
                }
                MusicIconButton {
                    anchors.verticalCenter: parent.verticalCenter
                    symbol: "skip_next"
                    label: Translation.tr("Next")
                    kind: "pc-glass"
                    fillIcon: true
                    isEnabled: MusicPlayer.canNext
                    size: MusicStyle.dockCoverCtl
                    iconPx: MusicStyle.iconNormal
                    onClicked: MusicPlayer.next()
                }
            }
            MusicIconButton {
                symbol: "queue_music"
                label: Translation.tr("Open queue")
                kind: "pc-glass"
                size: MusicStyle.dockCoverCtl
                iconPx: MusicStyle.iconNormal
                onClicked: MusicStore.openQueuePanel()
            }
        }

        MixBarOverlay {
            anchors.fill: parent
            z: 5
            curTrack: root.track
            cornerRadius: MusicStyle.dockCoverRadius
            showTransport: true
            showArtists: true
            showPercent: true
            showExpand: true
            coverSize: 60
            coverRadius: 20
            onExpandRequested: root.expandRequested()
        }
    }

    MusicDockSurface {
        id: tabs
        Layout.fillWidth: true
        Layout.preferredHeight: MusicStyle.dockNavHeight
        readonly property real joined: root.hasTrack ? MusicStyle.dockJoinRadius : MusicStyle.dockNavRadius
        topLeftRadius: joined
        topRightRadius: joined
        bottomLeftRadius: MusicStyle.dockNavRadius
        bottomRightRadius: MusicStyle.dockNavRadius
        color: MusicStyle.colFloatingSurface
        MusicDockNav {
            anchors.fill: parent
            anchors.margins: MusicStyle.dockNavPad
            fill: true
            itemHeight: MusicStyle.dockNavItemHeight
            itemPad: MusicStyle.dockBarItemPadTight
        }
    }
}
}
