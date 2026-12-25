pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.ii.bar.widgets.media

/**
 * The track as a pill: its cover fills it, its position runs round the rim. A new track
 * says its name for a few seconds; paused, a play button sits on the cover. Behind another
 * bubble it is the same thing as a circle.
 *
 * On its own beside the island (not stacked) it folds, while it just plays, to the bar's
 * scalloped ring, and opens into the pill when it has something to say or to offer.
 */
Item {
    id: media
    required property var host

    readonly property var player: MprisController.activePlayer
    readonly property string title: StringUtils.cleanMusicTitle(media.player?.trackTitle ?? "")
    readonly property bool paused: media.player ? !media.player.isPlaying : false
    property bool showTitle: false

    /** Pinned open in Settings: always as wide, saying the lyric, or the track's name. */
    readonly property bool pinned: Config.options.bar.floatingNotch.pinMediaBubble ?? false
    readonly property bool lyricsOn: media.pinned && !media.showTitle && !media.paused
        && (Config.options.lyricsService.enable ?? false) && LyricsService.hasSyncedLines
    readonly property string lyricLine: media.lyricsOn
        ? (LyricsService.syncedLines[LyricsService.currentIndex]?.text ?? "").trim() : ""
    readonly property string shownText: media.lyricLine !== "" ? media.lyricLine : media.title
    readonly property bool speaking: !media.host.compact && media.shownText !== ""
        && (media.pinned || (media.showTitle && !media.paused))

    readonly property real restWidth: Math.round(media.host.diameter * 2.3)
    readonly property real pinnedWidth: Math.round(media.host.diameter * 5.4)
    /** Not stacked: the scalloped ring while there is nothing but the cover to show. */
    readonly property bool ringed: !media.host.stacked
    readonly property bool folded: media.ringed && !media.pinned && !media.speaking && !media.paused
    /** 0 the ring, 1 the pill, read off the pill's own width so that one turns into the other. */
    readonly property real open: !media.ringed ? 1 : media.unfolded ? media.widened : 0
    readonly property real widened: {
        const d = media.host.diameter;
        // Past what the spring overshoots on its way home.
        const t = Math.max(0, Math.min(1, (cover.width - d * 1.08) / (d * 0.9)));
        return t * t * (3 - 2 * t);
    }
    /**
     * From leaving the ring until it is back home. A folded ring growing into its card is
     * no pill: for a moment its width read as one, and the card took the wrong cover.
     */
    property bool unfolded: false
    function noteFold() {
        if (!media.folded)
            media.unfolded = true;
        else if (media.widened <= 0)
            media.unfolded = false;
    }
    onFoldedChanged: media.noteFold()
    onWidenedChanged: media.noteFold()
    readonly property real preferredWidth: media.pinned ? media.pinnedWidth
        : media.folded ? media.host.diameter
        : media.speaking ? Math.max(media.restWidth, Math.min(Math.round(media.host.diameter * 4.6),
            titleMetrics.advanceWidth + 2 * media.host.endPadding + 4))
        : media.restWidth
    /** The pill's, folded or not: every pause and track change would move another bubble across. */
    readonly property real balanceWidth: media.pinned ? media.pinnedWidth : media.restWidth
    /** The cover grows into the card's backdrop. */
    readonly property var heroItems: [media.open > 0 ? cover : (ring.item?.ringItem ?? cover)]

    onPinnedChanged: if (media.pinned) LyricsService.initiliazeLyrics()
    Component.onCompleted: {
        media.noteFold();
        if (media.pinned)
            LyricsService.initiliazeLyrics();
    }

    TextMetrics {
        id: titleMetrics
        text: media.title
        font.pixelSize: Appearance.font.pixelSize.smaller
        font.weight: Font.DemiBold
        font.family: Appearance.font.family.main
    }

    Timer {
        id: titleTimer
        interval: 4000
        // Not under an open card: the cover it grew from would change size on the way.
        onTriggered: {
            if (media.host.handOff > 0)
                titleTimer.restart();
            else
                media.showTitle = false;
        }
    }
    Connections {
        target: MprisController
        function onTrackChanged() {
            media.showTitle = true;
            titleTimer.restart();
        }
    }
    // Most players only say where they are when asked. The ring asks for itself.
    Timer {
        running: !media.ringed && !media.paused && media.visible && media.host.visible
        interval: Config.options.resources.updateInterval
        repeat: true
        onTriggered: media.player?.positionChanged()
    }

    Image {
        id: artImage
        visible: false
        source: CoverArt.source(MprisController.artUrl)
        asynchronous: true
        cache: false
        fillMode: Image.PreserveAspectCrop
        sourceSize: Qt.size(192, 192)
    }

    // Under the pill, which covers it before it goes.
    Loader {
        id: ring
        anchors.centerIn: cover
        active: media.ringed
        visible: media.open < 1
        opacity: 1 - Math.max(0, media.open * 2 - 1)
        sourceComponent: RingMedia {
            id: ringMedia
            vertical: true
            // Outside the bar: must not move the media popup's anchor or open it.
            previewMode: true
            // Drawn for a bar column; scaled to the bubble.
            scale: ringMedia.ringSize > 0 ? (media.host.diameter - 6) / ringMedia.ringSize : 1
            chromeOpacity: 1 - Math.min(1, media.host.handOff / 0.2)
        }
    }

    PillRim {
        id: cover
        opacity: Math.min(1, media.open * 2)
        visible: opacity > 0
        /** The share of the pill's height the whole cover spans: it is cropped to the capsule. */
        readonly property real heroFill: Math.max(1, cover.width - 2 * cover.inset) / Math.max(1, cover.height)
        x: media.host.toRight ? 0 : media.width - cover.width
        width: Math.max(media.host.diameter, media.host.handOff > 0
            ? Math.min(media.host.width, media.host.revealedWidth) : media.host.revealedWidth / media.host.swell)
        height: media.host.diameter
        progress: MprisController.trackProgressOf(media.player)
        // Only the cover grows into the card.
        chromeOpacity: 1 - Math.min(1, media.host.handOff / 0.2)
        art: artImage
        fill: Appearance.colors.colSecondaryContainer
        veil: ColorUtils.applyAlpha(Appearance.m3colors.m3surfaceContainerLowest,
            media.speaking ? 0.72 : (media.paused ? 0.45 : 0))

        MaterialSymbol {
            anchors.centerIn: parent
            visible: opacity > 0
            opacity: cover.hasArt || media.speaking || media.paused ? 0 : 1
            text: "music_note"
            fill: 1
            iconSize: media.host.glyphSize(0.5)
            color: Appearance.colors.colOnSecondaryContainer
        }

        AnimatedStyledText {
            id: label
            anchors.fill: parent
            anchors.leftMargin: media.host.endPadding
            anchors.rightMargin: media.host.endPadding + (media.paused ? play.width : 0)
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: media.pinned ? media.shownText : media.title
            animateChange: media.pinned
            elide: Text.ElideRight
            maximumLineCount: 1
            font.pixelSize: Appearance.font.pixelSize.smaller
            font.weight: Font.DemiBold
            color: Appearance.m3colors.m3onSurface
            opacity: media.speaking ? 1 : 0
            visible: opacity > 0
            Behavior on opacity {
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(label)
            }
        }
    }

    RippleButton {
        id: play
        readonly property bool offered: media.paused && !media.host.compact && media.host.handOff <= 0
        width: Math.round(media.host.diameter * 0.66)
        height: play.width
        x: media.pinned ? media.pinnedWidth - play.width - cover.inset - 2 : (cover.width - play.width) / 2
        anchors.verticalCenter: parent.verticalCenter
        enabled: play.offered && media.host.interactive
        opacity: play.offered ? 1 : 0
        scale: play.offered ? 1 : 0.6
        visible: opacity > 0
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(play)
        }
        Behavior on scale {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(play)
        }
        buttonRadius: Appearance.rounding.full
        colBackground: Appearance.colors.colPrimary
        colBackgroundHover: Appearance.colors.colPrimaryHover
        colRipple: Appearance.colors.colPrimaryActive
        onClicked: media.player?.togglePlaying()

        contentItem: MaterialSymbol {
            anchors.centerIn: parent
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: "play_arrow"
            fill: 1
            iconSize: Math.round(play.width * 0.72)
            color: Appearance.colors.colOnPrimary
        }
    }

    // Behind another bubble there is no room for a button, only for the state.
    MaterialSymbol {
        anchors.centerIn: cover
        visible: media.paused && media.host.compact
        text: "pause"
        fill: 1
        iconSize: media.host.glyphSize(0.46)
        color: Appearance.m3colors.m3onSurface
    }
}
