pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import qs.music

// Artists cut into M3 Expressive shapes; hover swaps the shape for the next one.
Column {
    id: root
    property var section: ({})
    property string look: "dock"
    property int seed: 0
    readonly property var items: section?.items || []
    spacing: MusicStyle.sectionHeadGap

    HomeHead {
        width: parent.width
        look: root.look
        title: root.section?.title || ""
        subtitle: root.section?.subtitle || ""
        arrows: strip.overflows
        atStart: strip.atXBeginning
        atEnd: strip.atXEnd
        onShift: direction => strip.shift(direction)
    }
    HomeStrip {
        id: strip
        width: parent.width
        height: MusicStyle.feedArtistShape + MusicStyle.gapSmall + MusicStyle.textLabelLineHeight
        step: MusicStyle.feedArtistShape + spacing
        model: root.items
        delegate: AbstractButton {
            id: artist
            required property var modelData
            required property int index
            readonly property bool engaged: artistHover.hovered || visualFocus
            readonly property int at: root.seed + index + (engaged ? 1 : 0)
            width: MusicStyle.feedArtistShape
            height: strip.height
            Accessible.name: modelData.title || ""
            onClicked: MusicStore.activate(modelData, root.items, index, "")
            HoverHandler { id: artistHover; cursorShape: Qt.PointingHandCursor }
            background: null
            contentItem: Column {
                spacing: MusicStyle.gapSmall
                MusicCover {
                    size: MusicStyle.feedArtistShape
                    shape: MusicStyle.feedShapes[artist.at % MusicStyle.feedShapes.length]
                    url: artist.modelData.thumbnail || ""
                    fallbackSymbol: "person"
                    scale: artist.down ? 0.96 : 1
                    Behavior on scale {
                        enabled: MusicStyle.animate
                        NumberAnimation { duration: MusicStyle.motionFast.duration }
                    }
                }
                MusicText {
                    width: MusicStyle.feedArtistShape
                    horizontalAlignment: Text.AlignHCenter
                    text: artist.modelData.title || ""
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: artist.engaged ? MusicStyle.colPrimary : MusicStyle.colOnSurface
                    font.pixelSize: MusicStyle.textLabelSize
                    font.weight: MusicStyle.textLabelWeight
                    lineHeightMode: Text.FixedHeight
                    lineHeight: MusicStyle.textLabelLineHeight
                }
            }
        }
    }
}
