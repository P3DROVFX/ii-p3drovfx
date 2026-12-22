pragma ComponentBehavior: Bound
import QtQuick
import qs.music

// Landscape cards in a strip: the picture fills a wide frame, text on it.
Column {
    id: root
    property var section: ({})
    property string look: "immersive"
    readonly property var items: section?.items || []
    // Whole cards only: the frame stretches to fill the row.
    readonly property int fit: Math.max(1, Math.round((width + MusicStyle.gap) / (MusicStyle.feedWideWidth + MusicStyle.gap)))
    readonly property real card: (width - (fit - 1) * MusicStyle.gap) / fit
    spacing: MusicStyle.sectionHeadGap

    HomeHead {
        width: parent.width
        look: root.look
        section: root.section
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
        height: MusicStyle.feedWideHeight
        spacing: MusicStyle.gap
        step: root.card + spacing
        model: root.items
        delegate: HomeCoverCard {
            required property var modelData
            required property int index
            width: root.card
            height: MusicStyle.feedWideHeight
            radius: MusicStyle.bannerRadius
            titleSize: MusicStyle.dockCardTitleSize
            item: modelData
            list: root.items
            itemIndex: index
            sourceName: root.section?.title || ""
        }
    }
}
