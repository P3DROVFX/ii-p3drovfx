pragma ComponentBehavior: Bound
import QtQuick
import qs.music

// Mosaic: one double-size cover and small squares around it. The big one swaps sides from
// block to block (`flip`); the arrows turn the page when more items are left.
Column {
    id: root
    property var section: ({})
    property string look: "rail"
    property bool flip: false
    readonly property var items: section?.items || []
    // Fewer items make bigger cells, never holes.
    readonly property int columns: Math.max(3, Math.min(2 + Math.floor((items.length - 1) / 2),
        Math.max(4, Math.floor((width + MusicStyle.gap) / (MusicStyle.feedBentoCell + MusicStyle.gap)))))
    readonly property real cell: (width - (columns - 1) * MusicStyle.gap) / columns
    readonly property int perPage: 1 + (columns - 2) * 2
    readonly property int pages: Math.max(1, Math.ceil(items.length / perPage))
    property int page: 0
    // The last page slides back so the mosaic is never half empty.
    readonly property int first: Math.max(0, Math.min(page * perPage, items.length - perPage))
    spacing: MusicStyle.sectionHeadGap

    onPagesChanged: page = Math.min(page, pages - 1)

    HomeHead {
        width: parent.width
        look: root.look
        section: root.section
        title: root.section?.title || ""
        subtitle: root.section?.subtitle || ""
        arrows: root.pages > 1
        atStart: root.page === 0
        atEnd: root.page >= root.pages - 1
        onShift: direction => root.page = Math.max(0, Math.min(root.pages - 1, root.page + direction))
    }
    Item {
        width: parent.width
        height: root.cell * 2 + MusicStyle.gap
        Repeater {
            model: root.items.slice(root.first, root.first + root.perPage)
            HomeCoverCard {
                required property var modelData
                required property int index
                readonly property int slot: index - 1
                readonly property int column: index === 0 ? (root.flip ? root.columns - 2 : 0)
                    : (root.flip ? 0 : 2) + slot % (root.columns - 2)
                x: column * (root.cell + MusicStyle.gap)
                y: index === 0 ? 0 : Math.floor(slot / (root.columns - 2)) * (root.cell + MusicStyle.gap)
                width: index === 0 ? root.cell * 2 + MusicStyle.gap : root.cell
                height: width
                radius: index === 0 ? MusicStyle.bannerRadius : MusicStyle.cardCoverRadius
                decode: index === 0 ? 600 : 300
                titleSize: index === 0 ? MusicStyle.featureTitleSize : MusicStyle.textBodySize
                showSubtitle: index === 0
                item: modelData
                list: root.items
                itemIndex: root.first + index
                sourceName: root.section?.title || ""
            }
        }
    }
}
