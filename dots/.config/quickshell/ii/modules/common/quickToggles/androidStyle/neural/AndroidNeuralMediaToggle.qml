pragma ComponentBehavior: Bound

import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

NeuralTile {
    id: root

    readonly property var player: MprisController.activePlayer
    readonly property bool hasTrack: MprisController.hasRecognizedTrack(player)
    readonly property bool playing: hasTrack && MprisController.isPlaying
    readonly property string title: hasTrack
        ? StringUtils.cleanMusicTitle(player?.trackTitle) || player?.identity || Translation.tr("Unknown Title")
        : Translation.tr("No media")
    readonly property string artist: hasTrack ? player?.trackArtist || player?.identity || "" : ""
    readonly property real length: hasTrack ? MprisController.trackLengthOf(player) : 0
    readonly property real seconds: live && length > 0 ? MprisController.trackPositionOf(player) : 0
    readonly property bool musicEnabled: Config.options.musicApp?.enable ?? true

    card.lights: Qt.vector4d(1.00, 0.07, 0.47, 0.00)
    tooltipText: hasTrack ? title + (artist ? " · " + artist : "") : Translation.tr("Neural Media")
    actionName: !hasTrack && musicEnabled ? Translation.tr("Music") : ""
    onActivated: GlobalStates.openMusicApp()

    // Only request MPRIS positions for a visible progress indicator.
    Timer {
        interval: 1000
        repeat: true
        running: root.polling && root.playing && root.length > 0 && (record.visible || seek.active)
        onTriggered: root.player?.positionChanged()
    }

    readonly property bool strip: roomHeight < 76
    readonly property bool portrait: !strip && (roomWidth < 143 || roomHeight > roomWidth * 0.99)
    readonly property bool tiny: strip && roomWidth < 114
    readonly property int gap: Math.max(4, Math.min(portrait ? 9 : 14, Math.round(shortSide * 0.055)))
    readonly property bool showBar: length > 0 && !strip && (portrait ? roomHeight >= 190 : roomHeight >= 124)
    // In a column, reserve the transport and both lines of metadata first.
    // In a row, the record and the controls divide the width instead.
    readonly property real verticalControl: Math.max(28, Math.min(50, roomHeight * 0.22, (roomWidth - 2 * gap) / 3.2))
    readonly property real verticalReserve: (transport.visible ? verticalControl + gap : 0)
        + (showBar ? 24 : 0) + (artist ? Math.max(40, Math.min(58, roomWidth * 0.34)) : 32)
    readonly property real artWidth: !portrait ? Math.min(roomHeight * 1.23, roomWidth * (tiny ? 0.45 : strip ? 0.26 : 0.39))
        : Math.max(0, Math.min(roomWidth, roomHeight * 0.55, roomHeight - verticalReserve - gap))
    readonly property bool artVisible: artWidth >= 31
    readonly property real artSpan: artVisible ? artWidth + gap : 0
    readonly property real textSpace: portrait ? roomWidth : Math.max(0, roomWidth - artSpan)
    readonly property real buttonSpace: strip && !tiny ? textSpace * 0.56 : textSpace
    readonly property real control: Math.floor(portrait ? verticalControl
        : strip ? Math.min(48, roomHeight * 0.88, (buttonSpace - gap * 2) / (textSpace >= 233 ? 3 : textSpace >= 184 ? 2 : 1))
        : Math.max(27, Math.min(54, roomHeight * 0.38, textSpace >= 94 ? (textSpace - gap * 2) / 3.14 : textSpace * 0.36)))
    readonly property bool showNext: hasTrack && (strip ? textSpace >= 184 : textSpace >= control * 2 + gap)
    readonly property bool showPrevious: showNext && (strip ? textSpace >= 233 : textSpace >= control * 3 + gap * 2)
    readonly property real controlsHeight: (transport.visible ? control + gap : 0) + (showBar ? 24 : 0)
    readonly property real availableH: roomHeight - (portrait ? artSpan : 0)
    readonly property real metaHeight: strip ? roomHeight : Math.max(0, Math.min(availableH - controlsHeight,
        artist ? Math.min(114, Math.max(54, textSpace * 0.56)) : 64))
    readonly property real topInset: strip ? 0 : (availableH - metaHeight - controlsHeight) / 2

    NeuralRecord {
        id: record
        visible: root.artVisible
        x: root.portrait ? (parent.width - width) / 2 : root.strip ? 0 : parent.width - width
        y: root.portrait ? root.topInset : (parent.height - height) / 2
        width: root.artWidth
        height: Math.min(parent.height, width)
        imageSource: visible && root.live && root.hasTrack ? CoverArt.source(MprisController.artUrl) : ""
        lifted: root.lifted
        progress: root.length > 0 && !root.showBar ? root.seconds / root.length : -1
    }

    Item {
        id: info
        visible: !root.tiny
        width: Math.max(0, root.textSpace - (root.strip && transport.visible ? transport.width + root.gap : 0))
        height: root.metaHeight
        x: root.strip ? root.artSpan : 0
        y: root.topInset + (root.portrait ? root.artSpan : 0)
        readonly property bool twoLines: root.artist !== "" && height >= 35

        TileLabel {
            width: parent.width
            height: info.twoLines ? parent.height * 0.58 : parent.height
            text: root.title
            horizontalAlignment: root.portrait ? Text.AlignHCenter : Text.AlignLeft
            display: true
            weight: 810
            stretch: 103
            minimumPixelSize: Math.min(16, Math.max(11, Math.round(height * 0.45)))
            font.pixelSize: Math.max(minimumPixelSize, Math.round(Math.min(height * 0.79, width * 0.23, 44)))
        }
        TileLabel {
            visible: info.twoLines
            width: parent.width
            height: parent.height * 0.42
            y: parent.height - height
            horizontalAlignment: root.portrait ? Text.AlignHCenter : Text.AlignLeft
            color: Appearance.colors.colPrimary
            font.pixelSize: Math.max(10, Math.round(Math.min(20, height * 0.7, width * 0.16)))
            text: root.artist
        }
    }
    Loader {
        id: seek
        active: root.showBar
        y: info.y + info.height
        width: root.textSpace
        height: 24
        sourceComponent: NeuralSeek {
            objectName: "seek"
            seconds: root.seconds
            duration: root.length
            seekable: root.player?.canSeek ?? false
            onSeek: fraction => MprisController.seekFraction(root.player, fraction)
        }
    }
    Row {
        id: transport
        visible: root.hasTrack || root.musicEnabled
        spacing: root.gap
        x: root.strip ? parent.width - width : root.portrait ? (parent.width - width) / 2 : 0
        y: root.strip ? (parent.height - height) / 2 : parent.height - height - root.topInset

        TileAction {
            objectName: "previous"
            visible: root.showPrevious
            height: root.control
            width: height
            materialIcon: "skip_previous"
            label: Translation.tr("Previous track")
            enabled: MprisController.canGoPrevious
            onClicked: MprisController.previous()
        }
        TileAction {
            objectName: "play"
            width: Math.max(0, Math.min(root.control * (root.strip ? 1.34 : 1.88),
                root.buttonSpace - (root.control + root.gap) * (root.showPrevious ? 2 : root.showNext ? 1 : 0)))
            height: root.control
            tone: NeuralButton.Tone.Primary
            emphasized: root.playing
            materialIcon: !root.hasTrack ? "music_note" : root.playing ? "pause" : "play_arrow"
            label: !root.hasTrack ? Translation.tr("Music") : root.playing ? Translation.tr("Pause") : Translation.tr("Play")
            enabled: !root.hasTrack || MprisController.canTogglePlaying
            onClicked: root.hasTrack ? MprisController.togglePlaying() : GlobalStates.openMusicApp()
        }
        TileAction {
            objectName: "next"
            visible: root.showNext
            height: root.control
            width: height
            materialIcon: "skip_next"
            label: Translation.tr("Next track")
            enabled: MprisController.canGoNext
            onClicked: MprisController.next()
        }
    }
}
