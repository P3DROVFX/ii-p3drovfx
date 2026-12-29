pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common.widgets
import qs.services
import qs.music
import "MarqueeLayout.js" as Layout

// Lyrics of the marquee Now Playing: the verse being sung fills the page and lights up word
// by word, the ones around it stay small. Unsynced lyrics scroll as one big text.
Item {
    id: root
    required property NowPlayingClock clock
    property real coverWidth: 226          // room for the cover at the end of the first line
    property real verseTop: 50             // cap top of the verse, below our top edge
    readonly property bool narrow: width < 700
    readonly property real verseCap: lyrics.showSynced && root.verse.length > 0 && verseText.cap > 0 ? verseText.cap : 10000

    // Providers, word timing, translation and the menus are the lyrics tab's own.
    NowPlayingLyrics {
        id: lyrics
        headless: true
        visible: false
        width: 0
        height: 0
    }
    readonly property var lines: lyrics.showSynced
        ? Array.from(lyrics.activeSyncedLines) : []
    readonly property int currentLine: {
        const at = root.clock.ms / 1000 + lyrics.lyricsOffsetSec + 0.05;
        let i = -1;
        while (i + 1 < root.lines.length && root.lines[i + 1].time <= at) i++;
        return i;
    }
    readonly property int shownLine: Math.max(0, root.currentLine)
    function textAt(i: int): string {
        return i >= 0 && i < root.lines.length ? String(root.lines[i]?.text ?? "").trim() : "";
    }
    readonly property string verse: root.textAt(root.shownLine)
    readonly property string translated: lyrics.translations?.[root.verse] ?? ""
    readonly property var wordStarts: Layout.wordStarts(verseText.tokens, root.verse, root.lines[root.shownLine], root.lines[root.shownLine + 1]?.time ?? 0)
    readonly property int litWords: {
        if (root.currentLine < 0) return 0;
        const at = root.clock.ms / 1000 + lyrics.lyricsOffsetSec + 0.05;
        let n = 0;
        while (n < root.wordStarts.length && root.wordStarts[n] <= at) n++;
        return n;
    }
    function jump(i: int): void {
        if (i >= 0 && i < root.lines.length) {
            MusicPlayer.seek(Math.max(0, (Number(root.lines[i].time) - lyrics.lyricsOffsetSec) * 1000));
        }
    }

    component Verse: MusicText {
        id: small
        property int line: -1
        visible: lyrics.showSynced && text.length > 0
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: MusicStyle.marqueeInk
        opacity: smallMouse.containsMouse ? 1 : 0.8
        font.pixelSize: root.narrow ? 20 : 26
        axes: MusicStyle.axesTable[4]
        lineHeightMode: Text.FixedHeight
        lineHeight: 32
        MouseArea {
            id: smallMouse
            enabled: small.line >= 0
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.jump(small.line)
        }
    }

    Verse {
        width: parent.width
        line: root.shownLine - 1
        text: root.textAt(line)
    }

    MarqueeText {
        id: verseText
        y: root.verseTop - capTop + enter
        width: parent.width
        height: implicitHeight
        boxHeight: Math.max(80, nextVerse.y - root.verseTop - 20)
        maxSize: Math.min(250, boxHeight * 0.55)
        maxLines: root.narrow ? 5 : 4
        coverWidth: root.coverWidth
        visible: lyrics.showSynced && root.verse.length > 0
        text: root.verse
        byWord: true
        litWords: root.litWords
        property real enter: 0
        // A new verse rises into place.
        Connections {
            target: root
            enabled: MusicStyle.animate
            function onShownLineChanged() { verseIn.restart(); }
        }
        ParallelAnimation {
            id: verseIn
            NumberAnimation { target: verseText; property: "opacity"; from: 0; to: 1; duration: 220; easing.type: Easing.OutCubic }
            NumberAnimation { target: verseText; property: "enter"; from: 36; to: 0; duration: 380; easing.type: Easing.OutQuint }
        }
    }

    // Between verses, only the music.
    MusicIcon {
        x: -size * 0.12
        y: root.verseTop - size * 0.12
        visible: lyrics.showSynced && root.verse.length === 0
        symbol: "music_note"
        size: Math.min(300, verseText.boxHeight * 0.8)
        color: MusicStyle.marqueeInk
    }

    Verse {
        id: nextVerse
        anchors.bottom: parent.bottom
        width: parent.width - tools.width - MusicStyle.gapLarge
        line: root.translated ? -1 : root.shownLine + 1
        text: root.translated || root.textAt(root.shownLine + 1)
    }

    // Unsynced: the whole text, scrolled by hand.
    Flickable {
        id: plain
        anchors.top: parent.top
        anchors.bottom: tools.top
        anchors.bottomMargin: MusicStyle.gap
        width: parent.width - (root.coverWidth > 0 ? root.coverWidth + 32 : 0)
        visible: lyrics.showPlain
        clip: true
        contentHeight: plainColumn.implicitHeight
        boundsBehavior: MusicStyle.scrollBounce ? Flickable.DragOverBounds : Flickable.StopAtBounds
        TouchpadScrollHandler {
            flickable: plain
            forceEnabled: true
            bounce: MusicStyle.scrollBounce
        }
        Column {
            id: plainColumn
            width: parent.width
            Repeater {
                model: lyrics.showPlain ? lyrics.shownLines : []
                Column {
                    id: plainLine
                    required property string modelData
                    readonly property string other: lyrics.translations?.[modelData.trim()] ?? ""
                    width: plainColumn.width
                    MusicText {
                        width: parent.width
                        text: plainLine.modelData || " "
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        color: MusicStyle.marqueeInk
                        axes: MusicStyle.axesMarqueeText
                        font.pixelSize: root.narrow ? 28 : 40
                        lineHeight: 1.1
                    }
                    MusicText {
                        width: parent.width
                        visible: text.length > 0
                        text: plainLine.other
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        color: MusicStyle.marqueeInk
                        opacity: 0.8
                        font.pixelSize: 20
                        bottomPadding: 8
                    }
                }
            }
        }
    }

    // Still looking: three dim lines where the verse will be.
    Column {
        y: root.verseTop
        spacing: 40
        visible: lyrics.searching
        SequentialAnimation on opacity {
            running: lyrics.searching && MusicStyle.animate
            loops: Animation.Infinite
            NumberAnimation { from: 1; to: 0.45; duration: 700; easing.type: Easing.InOutSine }
            NumberAnimation { from: 0.45; to: 1; duration: 700; easing.type: Easing.InOutSine }
        }
        Repeater {
            model: [0.62, 0.9, 0.46]
            Rectangle {
                required property real modelData
                width: (root.width - root.coverWidth) * modelData
                height: Math.max(40, (root.height - root.verseTop) * 0.18)
                radius: 28
                color: MusicStyle.marqueeWell
            }
        }
    }

    // Nothing found, or nothing to sing.
    Item {
        anchors.fill: parent
        visible: lyrics.instrumental || lyrics.notFound
        MarqueeText {
            id: none
            y: root.verseTop - capTop
            width: parent.width - root.coverWidth - 32
            height: implicitHeight
            boxHeight: Math.max(80, root.height - root.verseTop - 140)
            maxSize: 130
            text: lyrics.instrumental ? Translation.tr("Instrumental") : Translation.tr("Lyrics unavailable for this song")
            byWord: true
        }
        NowPlayingStageButton {
            y: none.y + none.height + 32
            symbol: lyrics.effectiveProvider === "source" ? "upload_file" : "refresh"
            text: lyrics.effectiveProvider === "source" ? Translation.tr("Add lyrics") : Translation.tr("Search again")
            bg: MusicStyle.marqueeWell
            bgHover: MusicStyle.marqueeWellHover
            bgActive: MusicStyle.marqueeWellActive
            ink: MusicStyle.marqueeInk
            onClicked: {
                if (lyrics.effectiveProvider === "source") {
                    lyrics.pickLyricsFile();
                } else {
                    LyricsService.retrySearch();
                    if (lyrics.isSourceTrack) lyrics.loadSourceLyrics();
                    else lyrics.loadYouTube();
                }
            }
        }
    }

    // Lyrics source and translation.
    Row {
        id: tools
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        spacing: 3
        NowPlayingStageButton {
            id: sourceBtn
            implicitHeight: 40
            corners: [20, 8, 8, 20]
            symbol: lyrics.effectiveProvider === "auto" && lyrics.useSourceLyrics
                ? (lyrics.sourceCustom ? "edit_note" : lyrics.isLocalTrack ? "folder" : "dns")
                : lyrics.chosen.icon
            label: Translation.tr("Lyrics source") + (lyrics.sourceName ? " · " + lyrics.sourceName : "")
            iconPx: 20
            bg: MusicStyle.marqueeWell
            bgHover: MusicStyle.marqueeWellHover
            bgActive: MusicStyle.marqueeWellActive
            ink: MusicStyle.marqueeInk
            onClicked: lyrics.openSources(sourceBtn)
        }
        NowPlayingStageButton {
            id: translateBtn
            implicitHeight: 40
            corners: [8, 20, 20, 8]
            enabled: lyrics.showSynced || lyrics.showPlain
            symbol: MusicLyricsTranslation.failed ? "error" : "translate"
            busy: MusicLyricsTranslation.loading
            selected: MusicStore.lyricsTranslation.length > 0
            label: MusicLyricsTranslation.failed ? Translation.tr("Could not translate the lyrics")
                : MusicStore.lyricsTranslation ? Translation.tr("Translated to %1").arg(MusicLyricsTranslation.languageName(MusicStore.lyricsTranslation))
                : Translation.tr("Translate lyrics")
            iconPx: 20
            bg: MusicStyle.marqueeWell
            bgHover: MusicStyle.marqueeWellHover
            bgActive: MusicStyle.marqueeWellActive
            ink: MusicStyle.marqueeInk
            selectedBg: MusicStyle.marqueeInk
            selectedInk: MusicStyle.marqueeBg
            onClicked: lyrics.openTranslation(translateBtn)
        }
    }
}
