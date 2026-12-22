pragma ComponentBehavior: Bound
import QtQuick
import qs.music

// Portrait posters in a strip. Ranked lists get a giant condensed number tucked behind each
// poster; unranked ones (artists you may like) stand alone.
Column {
    id: root
    property var section: ({})
    property string look: "immersive"
    property bool ranked: false
    readonly property var items: section?.items || []
    readonly property real numberRoom: ranked ? MusicStyle.feedPosterNumber * 0.5 : 0
    readonly property real posterHeight: MusicStyle.feedPosterWidth * 4 / 3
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
        height: root.posterHeight
        step: MusicStyle.feedPosterWidth + root.numberRoom + spacing
        model: root.items
        delegate: Item {
            id: slot
            required property var modelData
            required property int index
            // Two digits need more room than one.
            readonly property real room: root.ranked ? root.numberRoom * (index >= 9 ? 1.65 : 1) : 0
            width: MusicStyle.feedPosterWidth + room
            height: root.posterHeight
            MusicText {
                visible: root.ranked
                anchors.left: parent.left
                anchors.bottom: parent.bottom
                anchors.bottomMargin: -MusicStyle.feedPosterNumber * 0.16
                text: String(slot.index + 1)
                axes: MusicStyle.axesDisplay
                color: poster.engaged ? MusicStyle.colPrimary : MusicStyle.colSubtext
                Behavior on color {
                    enabled: MusicStyle.animate
                    ColorAnimation { duration: MusicStyle.motionFast.duration }
                }
                font.pixelSize: MusicStyle.feedPosterNumber
                font.letterSpacing: -MusicStyle.gapTiny
            }
            HomeCoverCard {
                id: poster
                anchors.right: parent.right
                width: MusicStyle.feedPosterWidth
                height: root.posterHeight
                radius: MusicStyle.bannerRadius
                titleSize: MusicStyle.textTitleRowSize
                item: slot.modelData
                list: root.items
                itemIndex: slot.index
                sourceName: root.section?.title || ""
            }
        }
    }
}
