pragma ComponentBehavior: Bound
import QtQuick
import qs.services
import qs.music

// One block of the endless feed, drawn in the voice of the layout that hosts it.
// Shelves rotate through each layout's own treatments so neighbours never look alike.
Item {
    id: root
    property var block: null
    property string look: "rail"        // rail | dock | immersive
    property string variant: ""         // forces a shelf treatment
    property bool narrow: false
    property real topPadding: 0
    readonly property int n: block?.n ?? 0
    readonly property var items: block?.section?.items || []

    readonly property var treatments: look === "dock" ? ["carousel", "cards", "bento"]
        : look === "immersive" ? ["wide", "bento", "spotlight", "carousel"]
        : ["cards", "bento", "tiles", "spotlight"]
    readonly property string treatment: {
        const wanted = root.variant || treatments[n % treatments.length];
        // The mosaic needs a full page of covers, tiles need more than a couple.
        if (wanted === "bento" && items.length < 7) return "cards";
        if (wanted === "carousel" && items.length < 4) return "cards";
        return wanted;
    }
    implicitHeight: loader.height + topPadding

    Loader {
        id: loader
        y: root.topPadding
        width: root.width
        height: item?.implicitHeight ?? 0
        sourceComponent: {
            switch (root.block?.kind ?? "") {
            case "": return null;
            case "because": return because;
            case "chart": return root.look === "immersive" ? posters : chart;
            case "artist": return root.look === "rail" ? artistShelf : artistCard;
            case "genre": return genre;
            case "artists": return root.look === "rail" ? shelf
                : root.look === "immersive" || root.block.ranked ? posters : shapes;
            }
            switch (root.treatment) {
            case "carousel": return carousel;
            case "bento": return bento;
            case "wide": return wide;
            case "tiles": return tiles;
            default: return shelf;
            }
        }
    }

    Component { id: because; HomeBecause { block: root.block; look: root.look; narrow: root.narrow } }
    Component { id: chart; HomeChart { block: root.block; look: root.look; narrow: root.narrow } }
    Component { id: artistCard; HomeArtistCard { block: root.block; look: root.look; narrow: root.narrow } }
    Component { id: genre; HomeGenreBand { block: root.block; look: root.look; narrow: root.narrow } }
    Component { id: shapes; HomeArtistShapes { section: root.block?.section ?? ({}); look: root.look; seed: root.n } }
    Component { id: carousel; HomeCarousel { section: root.block?.section ?? ({}); look: root.look } }
    Component { id: bento; HomeBento { section: root.block?.section ?? ({}); look: root.look; flip: root.n % 2 === 1 } }
    Component { id: wide; HomeWideShelf { section: root.block?.section ?? ({}); look: root.look } }
    Component {
        id: posters
        HomePosters {
            section: root.block?.section ?? ({})
            look: root.look
            ranked: root.block?.kind === "chart" || root.block?.ranked === true
        }
    }
    Component {
        id: shelf
        MusicShelf {
            topPadding: 0
            section: root.block?.section ?? ({})
            subtitle: root.block?.section?.subtitle || ""
            cardOverride: root.treatment === "spotlight" || root.look === "immersive" ? MusicStyle.cardWidthLarge : 0
            display: root.treatment === "spotlight" && root.look !== "immersive"
        }
    }
    Component {
        id: artistShelf
        MusicShelf {
            topPadding: 0
            section: root.block?.section ?? ({})
            subtitle: root.block?.reason === "yours" ? Translation.tr("From an artist you play") : Translation.tr("An artist to discover")
            avatar: root.block?.artist?.thumbnail || ""
            moreLabel: Translation.tr("Open artist")
            onMore: MusicNav.openArtist(root.block?.artist?.title || "", root.block?.artist?.browseId || "")
        }
    }
    Component {
        id: tiles
        Column {
            id: grid
            readonly property int columns: Math.max(1, Math.min(MusicStyle.tileMaxColumns,
                Math.floor((width + MusicStyle.tileGap) / (MusicStyle.tileMinWidth + MusicStyle.tileGap))))
            readonly property int shown: Math.floor(Math.min(root.items.length, columns * 3) / columns) * columns || root.items.length
            spacing: MusicStyle.sectionHeadGap
            HomeHead {
                width: parent.width
                look: root.look
                section: root.block?.section ?? null
                title: root.block?.section?.title || ""
                subtitle: root.block?.section?.subtitle || ""
            }
            Grid {
                width: parent.width
                columns: grid.columns
                columnSpacing: MusicStyle.tileGap
                rowSpacing: MusicStyle.tileGap
                Repeater {
                    model: root.items.slice(0, grid.shown)
                    MusicTile {
                        required property var modelData
                        required property int index
                        width: (grid.width - (grid.columns - 1) * MusicStyle.tileGap) / grid.columns
                        item: modelData
                        itemIndex: index
                        list: root.items
                        sourceName: root.block?.section?.title || ""
                    }
                }
            }
        }
    }
}
