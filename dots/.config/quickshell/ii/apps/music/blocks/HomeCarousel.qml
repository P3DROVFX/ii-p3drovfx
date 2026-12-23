pragma ComponentBehavior: Bound
import QtQuick
import qs.music

// M3 Expressive carousel: one large card, the next ones narrower. The card under the pointer
// becomes the large one; the arrows and a sideways swipe turn the page.
Column {
    id: root
    property var section: ({})
    property string look: "dock"
    property real cardHeight: MusicStyle.feedSideWidth
    readonly property var items: section?.items || []
    readonly property int perPage: Math.max(2, Math.min(6, Math.floor(width / MusicStyle.feedBentoCell)))
    readonly property int pages: Math.max(1, Math.floor(items.length / perPage))
    property int page: 0
    property int selected: 0
    readonly property var shown: items.slice(page * perPage, page * perPage + perPage)
    spacing: MusicStyle.sectionHeadGap

    onPagesChanged: page = Math.min(page, pages - 1)
    function turn(direction: int): void {
        const next = Math.max(0, Math.min(pages - 1, page + direction));
        if (next === page) return;
        page = next;
        selected = 0;
    }

    HomeHead {
        width: parent.width
        visible: title.length > 0
        look: root.look
        section: root.section
        title: root.section?.title || ""
        subtitle: root.section?.subtitle || ""
        arrows: root.pages > 1
        atStart: root.page === 0
        atEnd: root.page >= root.pages - 1
        onShift: direction => root.turn(direction)
    }
    Row {
        id: strip
        width: parent.width
        height: root.cardHeight
        spacing: MusicStyle.gapSmall
        MusicPageSwipe {
            enabled: root.pages > 1
            onTurned: direction => root.turn(direction)
        }
        readonly property real room: width - spacing * (root.shown.length - 1)
        function weight(index: int): real {
            const d = Math.abs(index - Math.min(root.selected, root.shown.length - 1));
            return d === 0 ? 2.6 : d === 1 ? 1.3 : 0.8;
        }
        readonly property real total: root.shown.reduce((sum, _, i) => sum + weight(i), 0)

        // Follow the hand only when it rests: crossing the strip doesn't ripple every card.
        Timer {
            id: settle
            property int target: 0
            interval: MusicStyle.motionFast.duration / 2
            onTriggered: root.selected = target
        }
        Repeater {
            model: root.shown
            HomeCoverCard {
                id: card
                required property var modelData
                required property int index
                width: strip.room * strip.weight(index) / strip.total
                height: strip.height
                radius: MusicStyle.bannerRadius
                decode: 600
                item: modelData
                list: root.items
                itemIndex: root.page * root.perPage + index
                sourceName: root.section?.title || ""
                titleSize: index === root.selected ? MusicStyle.textCardTitleSize : MusicStyle.textLabelSize
                showText: width > MusicStyle.cardWidthNarrow
                onEngagedChanged: {
                    if (!engaged) return;
                    settle.target = index;
                    settle.restart();
                }
                Behavior on width {
                    enabled: MusicStyle.animate
                    NumberAnimation {
                        duration: MusicStyle.motion.duration
                        easing.type: MusicStyle.motion.type
                        easing.bezierCurve: MusicStyle.motion.bezierCurve
                    }
                }
            }
        }
    }
}
