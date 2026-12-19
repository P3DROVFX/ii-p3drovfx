import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.music

// Episode card (§7.3): l1, r23, cover 96 r18, caption, title (2 lines), meta, ▶ tonal.
AbstractButton {
    id: root
    property var item: ({})
    property string caption: ""
    readonly property bool current: !!item?.videoId && item.videoId === MusicPlayer.current?.videoId
    readonly property string meta: [item?.date || "", typeof item?.duration === "number" ? MusicStyle.longDuration(item.duration) : item?.duration || ""].filter(x => x).join(" · ")

    implicitHeight: MusicStyle.episodeCardCover + MusicStyle.episodeCardPad * 2
    padding: MusicStyle.episodeCardPad
    hoverEnabled: true
    Accessible.name: item?.title || ""
    onClicked: current ? MusicPlayer.togglePlay() : MusicPlayer.playCollection([item], 0, caption)
    HoverHandler { cursorShape: Qt.PointingHandCursor }

    background: Rectangle {
        radius: MusicStyle.cardCoverRadius
        color: root.current ? MusicStyle.colSecondaryContainer : root.hovered || root.visualFocus ? MusicStyle.colLayer2 : MusicStyle.colLayer1
        MusicFocusRing {
            active: root.visualFocus
            radiusValue: parent.radius
        }
    }

    contentItem: RowLayout {
        spacing: MusicStyle.episodeCardGap
        MusicCover {
            size: MusicStyle.episodeCardCover
            radius: MusicStyle.episodeCardCoverRadius
            url: root.item?.thumbnail || ""
            fallbackSymbol: "podcasts"
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: MusicStyle.gapTiny
            MusicText {
                Layout.fillWidth: true
                visible: text.length > 0
                text: (root.item?.podcast || root.item?.author || "").toUpperCase()
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: MusicStyle.colSubtext
                font.pixelSize: MusicStyle.textCaptionSize
                font.weight: MusicStyle.textCaptionWeight
                font.letterSpacing: MusicStyle.textCaptionTracking / 2
            }
            MusicText {
                Layout.fillWidth: true
                text: root.item?.title || ""
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                color: MusicStyle.colOnSurface
                font.pixelSize: MusicStyle.textLabelSize
                font.weight: MusicStyle.textSectionWeight
                lineHeightMode: Text.FixedHeight
                lineHeight: MusicStyle.episodeCardTitleLineHeight
            }
            MusicText {
                Layout.fillWidth: true
                visible: text.length > 0
                text: root.meta
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: MusicStyle.colSubtext
                font.pixelSize: MusicStyle.textSmallSize
                font.weight: MusicStyle.textSmallWeight
            }
        }
        MusicIconButton {
            symbol: root.current && MusicPlayer.isPlaying ? "pause" : "play_arrow"
            label: Translation.tr("Play")
            kind: "tonal"
            fillIcon: true
            size: MusicStyle.iconButton
            iconPx: MusicStyle.iconLarge
            onClicked: root.clicked()
        }
    }
}
