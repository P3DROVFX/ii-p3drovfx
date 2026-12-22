pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common.widgets
import qs.services
import qs.music

// A genre or mood as a colour band: its name in the display face over a big shape, the
// playlists in a strip on the right (below it on narrow windows).
Rectangle {
    id: root
    property var block: ({})
    property string look: "rail"
    property bool narrow: false
    readonly property var items: block?.section?.items || []
    readonly property int tone: (block?.n ?? 0) % 3
    readonly property color ink: [MusicStyle.colOnTertiaryContainer, MusicStyle.colOnPrimaryContainer, MusicStyle.colOnSecondaryContainer][tone]
    readonly property real card: look === "rail" ? MusicStyle.feedGenreCard : MusicStyle.feedGenreCard + MusicStyle.gapHuge * 2
    readonly property real titleWidth: narrow ? width - MusicStyle.feedPad * 2 : Math.max(MusicStyle.feedSideWidth, width * 0.34)
    color: [MusicStyle.colTertiaryContainer, MusicStyle.colPrimaryContainer, MusicStyle.colSecondaryContainer][tone]
    radius: MusicStyle.bannerRadius
    clip: true
    implicitHeight: narrow ? words.height + card + MusicStyle.feedPad * 2 + MusicStyle.gapLarge : card + MusicStyle.feedPad * 2

    MaterialShape {
        id: ornament
        width: MusicStyle.feedGenreShape
        height: width
        implicitSize: width
        x: -width * 0.22
        y: root.height - height * 0.72
        shape: ornament.getShape(MusicStyle.feedShapes[(root.block?.n ?? 0) % MusicStyle.feedShapes.length])
        color: Qt.alpha(root.ink, MusicStyle.ornamentOpacity)
    }
    Column {
        id: words
        x: MusicStyle.feedPad
        y: root.narrow ? MusicStyle.feedPad : (root.height - height) / 2
        width: root.titleWidth - MusicStyle.feedPad
        spacing: MusicStyle.gapTiny
        Row {
            spacing: MusicStyle.gapSmall
            MusicIcon {
                anchors.verticalCenter: parent.verticalCenter
                symbol: root.block?.symbol && root.block.symbol !== "category" ? root.block.symbol : "genres"
                size: MusicStyle.iconSmall
                color: root.ink
            }
            MusicDockCaption {
                anchors.verticalCenter: parent.verticalCenter
                text: Translation.tr("Moods and genres")
                tint: root.ink
            }
        }
        MusicText {
            width: parent.width
            text: root.block?.title || ""
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            maximumLineCount: 2
            elide: Text.ElideRight
            axes: MusicStyle.axesDisplay
            color: root.ink
            // One line when it fits at a good size, else two smaller ones; never mid-word.
            font.pixelSize: {
                const longest = Math.max(1, ...String(text).split(/\s+/).map(w => w.length));
                const full = root.look === "rail" ? MusicStyle.feedGenreTitle * 0.72 : MusicStyle.feedGenreTitle;
                const fits = chars => width / Math.max(1, chars) / MusicStyle.feedDisplayRatio;
                const one = Math.min(full, fits(String(text).length));
                const size = one >= MusicStyle.feedTitleSize ? one : Math.min(full * 0.6, fits(longest));
                return Math.round(Math.max(MusicStyle.feedTitleMin, size));
            }
            lineHeightMode: Text.ProportionalHeight
            lineHeight: MusicStyle.collectionTitleLine
        }
        MusicButton {
            kind: "filled"
            size: MusicStyle.buttonHeightSmall
            label: Translation.tr("Explore")
            onClicked: MusicNav.go("mood", { id: root.block?.params || "", title: root.block?.title || "" })
        }
    }
    HomeStrip {
        id: strip
        x: root.narrow ? MusicStyle.feedPad : root.titleWidth + MusicStyle.feedPad
        y: root.height - height - MusicStyle.feedPad
        width: parent.width - x - MusicStyle.feedPad
        height: root.card
        spacing: MusicStyle.gap
        step: root.card + spacing
        model: root.items
        delegate: HomeCoverCard {
            required property var modelData
            required property int index
            width: root.card
            height: width
            decode: 360
            titleSize: MusicStyle.textBodySize
            showSubtitle: false
            item: modelData
            list: root.items
            itemIndex: index
            sourceName: root.block?.title || ""
        }
    }
    // The strip has no head: its arrows float on the edge they lead to.
    MusicIconButton {
        anchors.verticalCenter: strip.verticalCenter
        anchors.horizontalCenter: strip.left
        visible: strip.overflows && !strip.atXBeginning
        kind: "filled"
        symbol: "chevron_left"
        label: Translation.tr("Previous")
        onClicked: strip.shift(-1)
    }
    MusicIconButton {
        anchors.verticalCenter: strip.verticalCenter
        x: strip.x + strip.width - width / 2
        visible: strip.overflows && !strip.atXEnd
        kind: "filled"
        symbol: "chevron_right"
        label: Translation.tr("Next")
        onClicked: strip.shift(1)
    }
}
