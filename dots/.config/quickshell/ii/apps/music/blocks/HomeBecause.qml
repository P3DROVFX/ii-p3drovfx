pragma ComponentBehavior: Bound
import QtQuick
import qs.services
import qs.music

// "Because you listened to X": the song that started it on a card of its own, and the songs
// it led to beside it. rail = quiet surface, dock = tinted with a shaped cover, immersive =
// the cover fills the card.
Item {
    id: root
    property var block: ({})
    property string look: "rail"
    property bool narrow: false
    readonly property var seed: block?.seed || ({})
    readonly property var tracks: block?.section?.items || []
    readonly property int columns: Math.max(1, Math.min(3, Math.floor(list.width / MusicStyle.tileMinWidth)))
    readonly property var tint: {
        const n = (root.block?.n ?? 0) % 3;
        if (root.look !== "dock") return { bg: MusicStyle.colLayer1, fg: MusicStyle.colOnSurface };
        return n === 0 ? { bg: MusicStyle.colSecondaryContainer, fg: MusicStyle.colOnSecondaryContainer }
            : n === 1 ? { bg: MusicStyle.colTertiaryContainer, fg: MusicStyle.colOnTertiaryContainer }
            : { bg: MusicStyle.colPrimaryContainer, fg: MusicStyle.colOnPrimaryContainer };
    }
    readonly property string reason: block?.reason === "liked" ? Translation.tr("Because you liked")
        : block?.reason === "played" ? Translation.tr("Because you listened to") : Translation.tr("If you like")
    implicitHeight: narrow ? side.height + MusicStyle.gap + list.height : list.height

    Rectangle {
        id: side
        width: root.narrow ? parent.width : MusicStyle.feedSideWidth
        height: root.narrow ? MusicStyle.feedSeedCover : list.height
        radius: MusicStyle.bannerRadius
        color: root.tint.bg

        HomeCoverCard {
            anchors.fill: parent
            visible: root.look === "immersive"
            enabled: visible
            item: visible ? root.seed : ({})
            list: [root.seed]
            caption: root.reason
            titleSize: MusicStyle.featureTitleSize
            radius: MusicStyle.bannerRadius
            decode: 600
        }
        MusicCover {
            id: cover
            visible: root.look !== "immersive"
            x: MusicStyle.feedPad
            y: root.narrow ? (parent.height - height) / 2 : MusicStyle.feedPad
            size: Math.min(MusicStyle.feedSeedCover, root.narrow ? parent.height - MusicStyle.feedPad * 2
                : parent.height - words.implicitHeight - MusicStyle.feedPad * 2 - MusicStyle.gap)
            radius: MusicStyle.cardCoverRadius
            shape: root.look === "dock" ? MusicStyle.feedShapes[(root.block?.n ?? 0) % MusicStyle.feedShapes.length] : ""
            url: visible ? root.seed.thumbnail || "" : ""
        }
        Column {
            id: words
            visible: root.look !== "immersive"
            anchors.left: root.narrow ? cover.right : parent.left
            anchors.right: parent.right
            anchors.leftMargin: root.narrow ? MusicStyle.gapLarge : MusicStyle.feedPad
            anchors.rightMargin: MusicStyle.feedPad
            y: root.narrow ? (parent.height - height) / 2 : parent.height - height - MusicStyle.feedPad
            spacing: MusicStyle.gapTiny
            MusicDockCaption {
                width: parent.width
                text: root.reason
                tint: root.tint.fg
            }
            MusicText {
                width: parent.width
                text: root.seed.title || ""
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: root.tint.fg
                font.pixelSize: MusicStyle.textCardTitleSize
                font.weight: MusicStyle.textCardTitleWeight
            }
            MusicText {
                width: parent.width
                text: MusicStore.subtitle(root.seed)
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: root.tint.fg
                opacity: 0.8
                font.pixelSize: MusicStyle.textSmallSize
            }
        }
        MusicIconButton {
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: MusicStyle.gapLarge
            size: MusicStyle.iconButtonMedium
            iconPx: MusicStyle.iconMedium
            kind: "filled"
            symbol: "sensors"
            label: Translation.tr("Start radio")
            onClicked: MusicStore.startRadio(root.seed)
        }
    }

    Rectangle {
        id: list
        x: root.narrow ? 0 : side.width + MusicStyle.gap
        y: root.narrow ? side.height + MusicStyle.gap : 0
        width: parent.width - x
        height: grid.height + MusicStyle.gap * 2
        radius: MusicStyle.bannerRadius
        color: MusicStyle.colLayer1
        Grid {
            id: grid
            x: MusicStyle.gap
            y: MusicStyle.gap
            width: parent.width - MusicStyle.gap * 2
            columns: root.columns
            columnSpacing: MusicStyle.tileGap
            rowSpacing: MusicStyle.tileGap
            Repeater {
                model: root.tracks.slice(0, root.columns * 4)
                MusicTile {
                    required property var modelData
                    required property int index
                    width: (grid.width - (root.columns - 1) * MusicStyle.tileGap) / root.columns
                    item: modelData
                    itemIndex: index
                    list: root.tracks
                    sourceName: root.reason + " " + (root.seed.title || "")
                }
            }
        }
    }
}
