import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

Rectangle {
    id: root

    signal expandRequested()
    signal contextMenuRequested(real xPos, real yPos)

    readonly property var artistLinks: MusicNav.artistsOf(MusicPlayer.current)
    readonly property string timeStr: MusicPlayer.durationMs > 0
        ? (MusicStyle.formatTime(compactSeek.displayMs) + " / " + MusicStyle.formatTime(MusicPlayer.durationMs))
        : MusicStyle.formatTime(compactSeek.displayMs)
    readonly property string metaLine: {
        const artist = MusicPlayer.current?.artistsText ?? "";
        return artist.length > 0 ? (artist + " · " + timeStr) : timeStr;
    }

    implicitHeight: MusicStyle.playerBarHeight
    radius: MusicStyle.pill(MusicStyle.playerBarHeight)
    color: MusicStyle.colFloatingSurface
    clip: true

    // Opaque to the page underneath: clicks, hover and wheel stop here.
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        hoverEnabled: true
        onWheel: wheel => wheel.accepted = true
        onClicked: mouse => { if (mouse.button === Qt.RightButton) root.contextMenuRequested(mouse.x, mouse.y); }
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: MusicStyle.playerBarCompactPad
        anchors.rightMargin: MusicStyle.playerBarCompactPad
        spacing: MusicStyle.gapSmall

        Item {
            implicitWidth: MusicStyle.playerCover
            implicitHeight: MusicStyle.playerCover

            MusicCover {
                anchors.fill: parent
                url: MusicPlayer.current?.coverUrl ?? ""
                size: MusicStyle.playerCover
                // A circle concentric with the pill's end; the cookie while playing.
                radius: MusicStyle.playerCover / 2
                shape: MusicPlayer.isPlaying ? "Cookie12Sided" : ""
                fallbackBackground: MusicStyle.colLayer2
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.expandRequested()
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.leftMargin: MusicStyle.gapTiny
            Layout.alignment: Qt.AlignVCenter
            implicitHeight: compactTitleCol.implicitHeight

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton
                cursorShape: Qt.PointingHandCursor
                onClicked: root.expandRequested()
            }

            Column {
                id: compactTitleCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter

                MusicText {
                    width: parent.width
                    text: MusicPlayer.current?.title ?? ""
                    font.family: MusicStyle.fontMain
                    font.pixelSize: MusicStyle.textTitleRowSize
                    font.weight: MusicStyle.textTitleRowWeight
                    lineHeightMode: Text.FixedHeight
                    lineHeight: MusicStyle.textTitleRowLineHeight
                    color: MusicStyle.colOnSurface
                    elide: Text.ElideRight
                }

                MusicArtistLinks {
                    width: parent.width
                    artists: root.artistLinks
                    suffixText: root.artistLinks.length > 0 ? " · " + root.timeStr : ""
                    suffixTabular: true
                    fallbackText: root.timeStr
                    color: MusicStyle.colSubtext
                    hoverColor: MusicStyle.colPrimary
                    pixelSize: MusicStyle.textSmallSize
                    weight: MusicStyle.textSmallWeight
                    lineHeightMode: Text.FixedHeight
                    lineHeight: MusicStyle.textSmallLineHeight
                }
            }
        }

        MusicIconButton {
            symbol: "skip_previous"
            label: Translation.tr("Previous")
            kind: "text-surface"
            size: MusicStyle.iconButton
            iconPx: MusicStyle.iconLarge
            fillIcon: true
            isEnabled: MusicPlayer.canPrevious
            onClicked: MusicPlayer.previous()
        }

        MusicIconButton {
            symbol: MusicPlayer.isPlaying ? "pause" : "play_arrow"
            label: MusicPlayer.isPlaying ? Translation.tr("Pause") : Translation.tr("Play")
            kind: "filled"
            size: MusicStyle.iconButtonPlay
            iconPx: MusicStyle.iconXL
            fillIcon: true
            busy: MusicPlayer.isLoading
            onClicked: MusicPlayer.togglePlay()
        }

        MusicIconButton {
            symbol: "skip_next"
            label: Translation.tr("Next")
            kind: "text-surface"
            size: MusicStyle.iconButton
            iconPx: MusicStyle.iconLarge
            fillIcon: true
            isEnabled: MusicPlayer.canNext
            onClicked: MusicPlayer.next()
        }

        MusicIconButton {
            symbol: "expand_less"
            label: Translation.tr("Expand")
            kind: "tonal"
            size: MusicStyle.iconButton
            iconPx: MusicStyle.iconNormal
            onClicked: root.expandRequested()
        }
    }

    MusicSeekBar {
        id: compactSeek
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: MusicStyle.playerSeekFlatInsetLeft
        anchors.rightMargin: MusicStyle.playerSeekFlatInsetRight
        anchors.bottom: parent.bottom
        anchors.bottomMargin: MusicStyle.playerSeekFlatBottom
        flat: true
        positionMs: MusicPlayer.positionMs
        durationMs: MusicPlayer.durationMs
        playing: MusicPlayer.isPlaying
        onSeeked: ms => MusicPlayer.seek(ms)
    }
}
