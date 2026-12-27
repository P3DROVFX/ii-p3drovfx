pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

// Full-page Lyrics matching MixLetra (solid colPrimaryContainer page).
// Huge left-aligned lyrics on the left, NowPlayingMixSyncCard on the right.
Rectangle {
    id: root

    required property var np
    signal tabPicked(string tab)

    readonly property color pc: MusicStyle.colPrimaryContainer
    readonly property color onpc: MusicStyle.colOnPrimaryContainer
    readonly property bool narrow: width < 860
    readonly property string videoId: MusicPlayer.current?.videoId || ""
    readonly property real offsetSec: root.videoId ? MusicMix.lyricsOffsetOf(root.videoId) : 0.0

    NowPlayingLyrics {
        id: lyricsData
        headless: true
        visible: false
        width: 0
        height: 0
    }

    NowPlayingClock {
        id: clock
        active: root.visible && root.opacity > 0.01
    }

    readonly property bool synced: lyricsData.showSynced
    readonly property var lines: root.synced
        ? Array.from(lyricsData.isSourceTrack ? lyricsData.sourceSyncedLines : LyricsService.syncedLines)
        : lyricsData.showPlain ? Array.from(lyricsData.shownLines).map(t => ({ text: t })) : []
    readonly property int currentLine: {
        if (!root.synced || root.lines.length === 0) return -1;
        const pos = clock.ms / 1000 + root.offsetSec + 0.05;
        let idx = 0;
        for (let i = 0; i < root.lines.length; i++) {
            if (Number(root.lines[i]?.time || 0) <= pos) idx = i;
            else break;
        }
        return idx;
    }

    color: root.pc

    // Sync card anchored on top-right (wide) or top (narrow)
    NowPlayingMixSyncCard {
        id: syncCard
        videoId: root.videoId
        primaryPage: true
        anchors.right: parent.right
        anchors.rightMargin: root.narrow ? 16 : 32
        anchors.top: parent.top
        anchors.topMargin: root.narrow ? 84 : 96
        width: root.narrow ? parent.width - 32 : 296
        compact: root.narrow
    }

    // Lyrics column on the left
    Item {
        anchors.left: parent.left
        anchors.leftMargin: root.narrow ? 16 : 32
        anchors.top: root.narrow ? syncCard.bottom : parent.top
        anchors.topMargin: root.narrow ? 16 : 112
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 116
        anchors.right: root.narrow ? parent.right : syncCard.left
        anchors.rightMargin: root.narrow ? 16 : 32
        clip: true

        ListView {
            id: list
            anchors.fill: parent
            model: root.lines
            spacing: root.narrow ? 14 : 22
            boundsBehavior: MusicStyle.scrollBounce ? Flickable.DragOverBounds : Flickable.StopAtBounds

            // The current line glides to the middle; the ends of the song stay put.
            currentIndex: root.currentLine
            highlightRangeMode: root.synced ? ListView.ApplyRange : ListView.NoHighlightRange
            preferredHighlightBegin: height / 2 - 40
            preferredHighlightEnd: height / 2 + 40
            highlightMoveDuration: MusicStyle.animate ? 450 : 0
            highlightMoveVelocity: -1

            delegate: Item {
                id: lineItem
                required property var modelData
                required property int index
                readonly property bool isCurrent: root.synced ? (index === root.currentLine) : true
                readonly property string lineText: String(modelData?.text ?? modelData ?? "").trim()
                readonly property int fontPx: root.narrow ? 30 : Math.min(56, Math.max(36, Math.round(root.width * 0.04375)))

                width: list.width
                height: lyricLabel.lineCount * lyricLabel.lineHeight   // implicitHeight adds the font's own leading

                MusicText {
                    id: lyricLabel
                    y: Math.round(-0.09 * lineItem.fontPx)
                    width: parent.width
                    text: lineItem.lineText || (root.synced ? "♪" : " ")
                    wrapMode: Text.WordWrap
                    color: root.onpc
                    opacity: lineItem.isCurrent ? 1.0 : 0.5
                    font.pixelSize: lineItem.fontPx
                    font.letterSpacing: -0.035 * lineItem.fontPx
                    axes: MusicStyle.axesMixLyricsLine
                    lineHeightMode: Text.FixedHeight
                    lineHeight: Math.round(lineItem.fontPx * 1.08)
                    Behavior on opacity {
                        enabled: MusicStyle.animate
                        NumberAnimation { duration: 250; easing.type: Easing.OutCubic }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    enabled: root.synced
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        const targetSec = Math.max(0, Number(lineItem.modelData?.time || 0));
                        const seekMs = Math.max(0, (targetSec - root.offsetSec) * 1000);
                        MusicPlayer.seek(seekMs);
                        clock.ms = seekMs;
                    }
                }
            }
        }

        // Soft ends: scrolled lines do not cut hard.
        Repeater {
            model: 2
            Rectangle {
                required property int index
                anchors.left: parent.left
                anchors.right: parent.right
                y: index === 0 ? 0 : parent.height - height
                height: 48
                rotation: index === 0 ? 180 : 0
                opacity: (index === 0 ? list.atYBeginning : list.atYEnd) ? 0 : 1
                Behavior on opacity { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration } }
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Qt.rgba(root.pc.r, root.pc.g, root.pc.b, 0) }
                    GradientStop { position: 1.0; color: root.pc }
                }
            }
        }

        MusicText {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            visible: lyricsData.searching || lyricsData.instrumental || lyricsData.notFound
            text: lyricsData.searching
                ? Translation.tr("Searching for lyrics")
                : lyricsData.instrumental
                    ? Translation.tr("Instrumental")
                    : Translation.tr("Lyrics unavailable for this song")
            wrapMode: Text.WordWrap
            color: root.onpc
            opacity: 0.75
            font.pixelSize: root.narrow ? 24 : 36
            axes: MusicStyle.axesMixLyricsLine
        }
    }

    NowPlayingMixChrome {
        anchors.fill: parent
        np: root.np
        activeTab: "lyrics"
        onTabPicked: tab => root.tabPicked(tab)
    }
}
