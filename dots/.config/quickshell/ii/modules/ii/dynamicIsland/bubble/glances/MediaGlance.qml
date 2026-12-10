pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.ii.bar.widgets.media

Item {
    required property var host
    id: media

    /**
     * A track change is worth a word: for a few seconds the ring opens into a pill
     * with the start of the new title, then closes again. Kept short so the bar
     * beside it is pushed only a little and only briefly.
     */
    property bool showTitle: false
    readonly property real maxWidth: Math.round(host.diameter * 4.6)
    readonly property string title: StringUtils.cleanMusicTitle(MprisController.activePlayer?.trackTitle ?? "")
    /**
     * Pinned open (Settings > Dynamic Island > Media): the pill never folds back to
     * the ring. It stays at one fixed width - a width that followed each lyric line
     * would shove the bar beside it on every verse - and says the current lyric, or
     * the track name where there are none (and for a few seconds after a track change).
     */
    readonly property bool pinned: (Config.options.bar.floatingNotch.pinMediaBubble ?? false) && !host.glanceOnly
    readonly property real pinnedWidth: Math.round(host.diameter * 5.4)
    readonly property bool lyricsOn: media.pinned && !media.showTitle && !media.paused
        && (Config.options.lyricsService.enable ?? false) && LyricsService.hasSyncedLines
    readonly property string lyricLine: media.lyricsOn
        ? (LyricsService.syncedLines[LyricsService.currentIndex]?.text ?? "") : ""
    readonly property string shownText: media.lyricLine.trim() !== "" ? media.lyricLine.trim() : media.title
    /**
     * Paused, the ring opens into a pill with a play button beside it, so
     * resuming is one click away without opening anything.
     */
    readonly property bool paused: MprisController.activePlayer ? !MprisController.activePlayer.isPlaying : false
    readonly property real buttonWidth: Math.round(host.diameter * 1.3)
    /** The ring, rim and cover together, becomes the card's album-art backdrop. */
    readonly property var heroItems: [ring.ringItem]
    readonly property real preferredWidth: {
        if (host.glanceOnly)
            return host.diameter;
        if (media.pinned)
            return media.pinnedWidth;
        if (media.paused)
            return host.diameter + media.buttonWidth + 4;
        if (media.showTitle && media.title !== "")
            return Math.min(media.maxWidth, host.diameter + titleMetrics.advanceWidth + host.endPadding);
        return host.diameter;
    }
    /**
     * Two circles, whatever it is doing: between the ring it is while playing and
     * the pills it opens into while paused or on a new track. Weighed live, every
     * pause and every track change moved some other bubble across the island.
     */
    readonly property real balanceWidth: media.pinned ? media.pinnedWidth : 2 * host.diameter

    // Only a pinned pill shows lyrics, so only then does the service need to fetch them.
    onPinnedChanged: if (media.pinned) LyricsService.initiliazeLyrics()
    Component.onCompleted: if (media.pinned) LyricsService.initiliazeLyrics()

    // Measured apart from the label: the label is laid out at the width this
    // decides, and measuring the label itself would loop.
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
        onTriggered: media.showTitle = false
    }

    Connections {
        target: MprisController
        function onTrackChanged() {
            media.showTitle = true;
            titleTimer.restart();
        }
    }

    // The ring always sits in the circle at the pill's inner end.
    Item {
        id: ringSlot
        width: host.diameter
        height: host.diameter

        RingMedia {
            id: ring
            anchors.centerIn: parent
            vertical: true
            // Outside the bar: must not move the media popup's anchor or open it.
            previewMode: true
            // The vertical ring is drawn for a bar column; scale it to the bubble.
            scale: ring.ringSize > 0 ? (host.diameter - 6) / ring.ringSize : 1
            // Only the cover grows into the card: the rim zoomed with it, a pale
            // crescent at its edge.
            chromeOpacity: 1 - Math.min(1, host.handOff / 0.2)
        }
    }

    AnimatedStyledText {
        id: titleText
        anchors.left: ringSlot.right
        anchors.right: parent.right
        // A pinned, paused pill keeps the play button at its end.
        anchors.rightMargin: host.endPadding + (media.pinned && media.paused ? media.buttonWidth + 4 : 0)
        anchors.verticalCenter: parent.verticalCenter
        text: media.pinned ? media.shownText : media.title
        animateChange: media.pinned
        elide: Text.ElideRight
        maximumLineCount: 1
        font.pixelSize: Appearance.font.pixelSize.smaller
        font.weight: Font.DemiBold
        color: host.colText
        opacity: media.pinned ? 1 : (media.showTitle && !media.paused && !host.glanceOnly ? 1 : 0)
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(titleText)
        }
    }

    // Resume: a full-radius button in the island's accent, beside the ring.
    RippleButton {
        id: playButton
        x: media.pinned ? media.pinnedWidth - media.buttonWidth - 4 : host.diameter
        anchors.verticalCenter: parent.verticalCenter
        width: media.buttonWidth
        height: host.diameter - 8
        enabled: host.interactive && media.paused && !host.glanceOnly
        // Uncovered by the growing pill, and fading in as it is: no pop at the
        // pill's edge on the way out, none on the way back in.
        readonly property real revealed: Math.max(0, Math.min(1,
            (host.revealedWidth - playButton.x - playButton.width * 0.3) / (playButton.width * 0.7)))
        opacity: media.paused && !host.glanceOnly ? playButton.revealed : 0
        scale: 0.85 + 0.15 * playButton.revealed
        visible: opacity > 0
        buttonRadius: Appearance.rounding.full
        colBackground: Appearance.colors.colPrimary
        colBackgroundHover: Appearance.colors.colPrimaryHover
        colRipple: Appearance.colors.colPrimaryActive
        onClicked: MprisController.activePlayer?.togglePlaying()

        contentItem: MaterialSymbol {
            anchors.centerIn: parent
            text: "play_arrow"
            fill: 1
            iconSize: Math.round(host.diameter * 0.5)
            color: Appearance.colors.colOnPrimary
        }
    }
}
