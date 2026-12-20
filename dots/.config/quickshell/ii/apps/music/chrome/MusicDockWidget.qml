pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// Dock B · tabs + cover widget: the tabs alone at the left; the player is a 440 x 200
// widget at the right, its cover filling it and fading up into the container colour
// (like the wallpaper's cover media widget), with previous / pause / next at hand.
Item {
    id: root
    property var track: null
    readonly property bool hasTrack: !!track
    readonly property bool fillsWidth: true
    readonly property Item originItem: hasTrack ? player : tabs
    readonly property var artistLinks: MusicNav.artistsOf(track)
    signal expandRequested()
    signal contextMenuRequested()

    implicitWidth: tabs.width + (hasTrack ? MusicStyle.dockWidgetGap + MusicStyle.dockWidgetWidth : 0)
    implicitHeight: hasTrack ? MusicStyle.dockWidgetHeight : MusicStyle.dockBarHeight

    MusicDockSurface {
        id: tabs
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        width: nav.implicitWidth + MusicStyle.dockBarPad * 2
        height: MusicStyle.dockBarHeight
        radius: MusicStyle.dockMiniRadius
        color: MusicStyle.colFloatingSurface
        MusicDockNav {
            id: nav
            anchors.centerIn: parent
        }
    }

    MusicDockSurface {
        id: player
        visible: root.hasTrack
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        width: MusicStyle.dockWidgetWidth
        height: MusicStyle.dockWidgetHeight
        radius: MusicStyle.dockWidgetRadius
        color: MusicStyle.colFloatingPrimaryContainer
        onRightClicked: root.contextMenuRequested()
        onLeftClicked: root.expandRequested()

        MusicDockArt {
            anchors.fill: parent
            url: root.track?.coverUrl || ""
            vertical: true
            solidAt: 0.22
            halfAt: 0.58
            clearAt: 0.88
        }
        MusicIconButton {
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.margins: MusicStyle.dockWidgetInset
            symbol: "open_in_full"
            label: Translation.tr("Open Now Playing")
            kind: "pc-glass"
            size: MusicStyle.dockWidgetExpand
            iconPx: MusicStyle.iconSmall
            onClicked: root.expandRequested()
        }
        RowLayout {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: MusicStyle.dockWidgetPadL
            anchors.rightMargin: MusicStyle.dockWidgetPadR
            anchors.bottomMargin: MusicStyle.dockWidgetPadR
            spacing: MusicStyle.dockSplitGap
            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignBottom
                spacing: 0
                MusicDockCaption {
                    Layout.fillWidth: true
                    visible: text.length > 0
                    text: String(root.track?.source || "").trim()
                    tint: MusicStyle.colOnPrimaryContainer
                    opacity: 0.85
                }
                MusicText {
                    Layout.fillWidth: true
                    Layout.topMargin: MusicStyle.gapTiny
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
                }
                MusicArtistLinks {
                    Layout.fillWidth: true
                    visible: root.artistLinks.length > 0
                    artists: root.artistLinks
                    color: MusicStyle.colOnPrimaryContainer
                    hoverColor: MusicStyle.colOnPrimaryContainer
                    baseOpacity: 0.85
                    hoverOpacity: 1.0
                    pixelSize: MusicStyle.textBodySize
                    weight: Font.DemiBold
                    lineHeight: MusicStyle.dockTitleLine - 2
                }
            }
            Row {
                Layout.alignment: Qt.AlignBottom
                spacing: MusicStyle.dockGap
                MusicIconButton {
                    anchors.verticalCenter: parent.verticalCenter
                    symbol: "skip_previous"
                    label: Translation.tr("Previous")
                    kind: "onpc-soft"
                    fillIcon: true
                    size: MusicStyle.dockWidgetCtl
                    iconPx: MusicStyle.iconMedium
                    onClicked: MusicPlayer.previous()
                }
                MusicIconButton {
                    anchors.verticalCenter: parent.verticalCenter
                    symbol: MusicPlayer.isPlaying || MusicPlayer.isLoading ? "pause" : "play_arrow"
                    label: MusicPlayer.isPlaying ? Translation.tr("Pause") : Translation.tr("Play")
                    kind: "onpc"
                    fillIcon: true
                    busy: MusicPlayer.isLoading
                    size: MusicStyle.dockWidgetPlay
                    iconPx: MusicStyle.dockPlayIconLarge
                    onClicked: MusicPlayer.togglePlay()
                }
                MusicIconButton {
                    anchors.verticalCenter: parent.verticalCenter
                    symbol: "skip_next"
                    label: Translation.tr("Next")
                    kind: "onpc-soft"
                    fillIcon: true
                    isEnabled: MusicPlayer.canNext
                    size: MusicStyle.dockWidgetCtl
                    iconPx: MusicStyle.iconMedium
                    onClicked: MusicPlayer.next()
                }
            }
        }
    }
}
