import QtQuick
import QtQuick.Layouts
import qs.music

// Hero side card (Lançamentos "Em destaque", Busca "Melhor resultado", Rádio "Semente"):
// r32, pad 20, shaped cover, caption + title + subtitle, actions below.
Rectangle {
    id: root
    property var item: null
    property string caption: ""
    property string title: item?.title || ""
    property string subtitle: item ? MusicStore.cardSubtitle(item) : ""
    property int cover: MusicStyle.bestResultCover
    property string coverShape: ""
    property int titleSize: MusicStyle.featureTitleSize
    property color foreground: MusicStyle.colOnSecondaryContainer
    property color captionColor: foreground
    default property alias actions: actionRow.data
    radius: MusicStyle.bannerRadius
    color: MusicStyle.colSecondaryContainer
    implicitHeight: row.implicitHeight + MusicStyle.sideCardPad * 2

    RowLayout {
        id: row
        anchors.fill: parent
        anchors.margins: MusicStyle.sideCardPad
        spacing: MusicStyle.sideCardGap
        MusicCover {
            size: root.cover
            url: root.item?.thumbnail || ""
            shape: root.coverShape
            radius: root.item?.type === "artist" ? MusicStyle.pill(root.cover) : MusicStyle.cardCoverRadius
        }
        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            spacing: 0
            MusicText {
                Layout.fillWidth: true
                visible: text.length > 0
                text: root.caption
                elide: Text.ElideRight
                color: root.captionColor
                font.pixelSize: MusicStyle.textCaptionSize
                font.weight: MusicStyle.textCaptionWeight
                font.letterSpacing: MusicStyle.heroCaptionTracking
                font.capitalization: Font.AllUppercase
            }
            MusicText {
                Layout.fillWidth: true
                text: root.title
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                color: root.foreground
                font.pixelSize: root.titleSize
                font.weight: MusicStyle.textCardTitleWeight
            }
            MusicText {
                Layout.fillWidth: true
                visible: text.length > 0
                text: root.subtitle
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: root.foreground
                opacity: 0.85
                font.pixelSize: MusicStyle.textBodySize
            }
            RowLayout {
                id: actionRow
                Layout.topMargin: children.length ? MusicStyle.gap : 0
                spacing: MusicStyle.gapSmall
            }
        }
    }
}
