pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

// Início, estilo A (§9.1, quadro Main). The service sections in order; each kind gets
// its own block. A vertical ListView of blocks keeps only what is near the viewport alive.
ListView {
    id: root
    objectName: "musicHomeRail"
    readonly property bool narrow: width < MusicStyle.narrowBreakpoint - MusicStyle.railCompactWidth
    readonly property string status: MusicStore.homeStatus

    model: status === "ready" || status === "partial" ? MusicStore.railBlocks : []
    clip: true
    boundsBehavior: MusicStyle.scrollBounce ? Flickable.DragOverBounds : Flickable.StopAtBounds
    spacing: 0
    bottomMargin: MusicPlayer.hasTrack ? MusicStyle.contentBottomRail : MusicStyle.contentBottomNoPlayer
    cacheBuffer: height / 2
    ScrollBar.vertical: ScrollBar {}
    TouchpadScrollHandler {
        id: scrollHandler
        flickable: root
        forceEnabled: true
        bounce: MusicStyle.scrollBounce
    }

    Component.onCompleted: {
        MusicNav.captureViewFn = () => ({ scrollY: root.contentY - root.originY });
        restoreY = MusicNav.current?.view?.scrollY || 0;
    }
    property real restoreY: 0
    onCountChanged: {
        if (count > 0 && restoreY > 0) {
            const y = restoreY;
            restoreY = 0;
            Qt.callLater(() => {
                scrollHandler.stop();
                root.contentY = root.originY + y;
            });
        }
    }

    header: Column {
        width: root.width
        spacing: MusicStyle.gapLarge
        bottomPadding: MusicStyle.gapTiny
        MusicChipRow {
            width: parent.width
            visible: items.length > 1
            items: MusicStore.moods.length ? [{ id: "", label: Translation.tr("All") }].concat(MusicStore.moods.map(m => ({ id: m.id, label: m.label }))) : []
            selectedId: MusicStore.homeFilter
            showClear: true
            onSelected: itemId => {
                scrollHandler.stop();
                root.positionViewAtBeginning();
                MusicStore.reload(itemId);
            }
            onCleared: MusicStore.reload("")
        }
        MusicSkeleton {
            width: parent.width
            height: visible ? root.height : 0
            visible: root.status === "loading" || root.status === "idle"
        }
        MusicStatusRow {
            width: parent.width
            visible: root.status === "partial"
            onRetry: MusicStore.reload(MusicStore.homeFilter)
        }
    }

    MusicEmptyState {
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.height * 0.3
        visible: ["error", "expired", "empty"].includes(root.status)
        kind: root.status === "empty" ? "empty" : root.status
        text: root.status === "empty" ? Translation.tr("The service sent no sections for this filter") : ""
        actionLabel: root.status === "empty" ? Translation.tr("Try again") : kind === "expired" ? Translation.tr("Reconnect") : Translation.tr("Try again")
        onAction: root.status === "expired" ? MusicStore.backend.signIn() : MusicStore.reload(MusicStore.homeFilter)
    }

    delegate: Loader {
        id: block
        required property var modelData
        required property int index
        width: root.width
        sourceComponent: {
            switch (modelData.kind) {
            case "quick": return quickBlock;
            case "moods": return moodsBlock;
            case "episodes": return episodesBlock;
            case "recap": return recapBlock;
            default:
                switch (root.shelfVariants[index]) {
                case "tiles": return tilesBlock;
                case "spotlight": return spotlightBlock;
                default: return shelfBlock;
                }
            }
        }
        onLoaded: item.block = Qt.binding(() => block.modelData)
    }

    // Consecutive shelves never share a treatment: a dense grid of tiles, the card shelf,
    // then a spotlight band with bigger covers, in turn. Video shelves keep 16:9 cards.
    readonly property var shelfVariants: {
        const cycle = ["tiles", "cards", "spotlight"];
        const out = [];
        let n = 0;
        for (const b of (root.model || [])) {
            if (b.kind !== "shelf") {
                out.push("");
                continue;
            }
            const items = b.section?.items || [];
            const video = items.length > 0 && items.every(i => i.type === "video");
            out.push(video ? "cards" : cycle[n % cycle.length]);
            n++;
        }
        return out;
    }

    Component {
        id: tilesBlock
        Column {
            id: tiles
            property var block
            readonly property var items: tiles.block?.section?.items || []
            readonly property int columns: Math.max(2, Math.min(MusicStyle.tileMaxColumns,
                Math.floor((width + MusicStyle.tileGap) / (MusicStyle.tileMinWidth + MusicStyle.tileGap))))
            property bool expanded: false
            readonly property int shown: Math.min(items.length, columns * (expanded ? MusicStyle.tileRowsOpen : MusicStyle.tileRows))
            spacing: MusicStyle.sectionHeadGap
            topPadding: MusicStyle.sectionTop - MusicStyle.gapLarge
            MusicSectionHead {
                width: parent.width
                title: tiles.block?.section?.title || ""
                MusicButton {
                    visible: tiles.items.length > tiles.columns * MusicStyle.tileRows
                    kind: "text"
                    label: tiles.expanded ? Translation.tr("Show less") : Translation.tr("Show more")
                    onClicked: tiles.expanded = !tiles.expanded
                }
            }
            Grid {
                width: parent.width
                columns: tiles.columns
                columnSpacing: MusicStyle.tileGap
                rowSpacing: MusicStyle.tileGap
                readonly property real cell: (width - (columns - 1) * columnSpacing) / columns
                move: Transition {
                    enabled: MusicStyle.animate
                    NumberAnimation {
                        properties: "x,y"
                        duration: MusicStyle.motion.duration
                        easing.type: MusicStyle.motion.type
                        easing.bezierCurve: MusicStyle.motion.bezierCurve
                    }
                }
                Repeater {
                    model: tiles.items.slice(0, tiles.shown)
                    MusicTile {
                        required property var modelData
                        required property int index
                        width: parent.cell
                        item: modelData
                        itemIndex: index
                        list: tiles.items
                        sourceName: tiles.block?.section?.title || ""
                    }
                }
            }
        }
    }

    Component {
        id: spotlightBlock
        Item {
            id: spot
            property var block
            implicitHeight: band.height + MusicStyle.sectionTop - MusicStyle.gapLarge
            Rectangle {
                id: band
                y: MusicStyle.sectionTop - MusicStyle.gapLarge
                width: parent.width
                height: spotShelf.implicitHeight + MusicStyle.spotlightPad * 2
                radius: MusicStyle.radiusHuge
                color: MusicStyle.colLayer1
                MusicShelf {
                    id: spotShelf
                    x: MusicStyle.spotlightPad
                    y: MusicStyle.spotlightPad
                    width: parent.width - MusicStyle.spotlightPad * 2
                    topPadding: 0
                    section: spot.block?.section ?? ({})
                    cardOverride: MusicStyle.cardWidthLarge
                    display: true
                }
            }
        }
    }

    Component {
        id: shelfBlock
        MusicShelf {
            property var block
            section: block?.section ?? ({})
        }
    }

    Component {
        id: quickBlock
        Column {
            id: quick
            property var block
            readonly property var items: (block?.section?.items || []).slice(0, columns * MusicStyle.quickGridMaxRows)
            readonly property int columns: root.narrow ? 1 : 3
            spacing: MusicStyle.sectionHeadGap
            topPadding: MusicStyle.sectionTop - MusicStyle.gapLarge
            MusicSectionHead {
                width: parent.width
                title: quick.block?.section?.title || Translation.tr("Quick picks")
                subtitle: Translation.tr("Each song starts a radio")
                MusicButton {
                    symbol: "play_arrow"
                    fillIcon: true
                    label: Translation.tr("Play all")
                    kind: "tonal"
                    size: MusicStyle.buttonHeightSmall
                    onClicked: MusicPlayer.playCollection(quick.block.section.items, 0, quick.block.section.title)
                }
            }
            GridLayout {
                width: parent.width
                columns: quick.columns
                columnSpacing: MusicStyle.quickGridGap
                rowSpacing: MusicStyle.quickGridGap
                Repeater {
                    model: quick.items
                    MusicQuickRow {
                        required property var modelData
                        required property int index
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        item: modelData
                        itemIndex: index
                        list: quick.block.section.items
                        sourceName: quick.block.section.title || ""
                    }
                }
            }
        }
    }

    Component {
        id: moodsBlock
        Column {
            id: moods
            property var block
            readonly property var items: MusicStore.moods.slice(0, MusicStyle.moodTilesMax)
            spacing: MusicStyle.sectionHeadGap
            topPadding: MusicStyle.sectionTop - MusicStyle.gapLarge
            MusicSectionHead {
                width: parent.width
                title: Translation.tr("Moods and genres")
                MusicButton {
                    label: Translation.tr("See all")
                    kind: "text"
                    size: MusicStyle.buttonHeightSmall
                    onClicked: MusicNav.go("explore")
                }
            }
            GridLayout {
                width: parent.width
                columns: root.narrow ? 2 : 3
                columnSpacing: MusicStyle.gap
                rowSpacing: MusicStyle.gap
                Repeater {
                    model: moods.items
                    MusicMoodTile {
                        required property var modelData
                        required property int index
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        label: modelData.label
                        symbol: modelData.symbol
                        colorIndex: index
                        onClicked: {
                            root.positionViewAtBeginning();
                            MusicStore.reload(modelData.id);
                        }
                    }
                }
            }
        }
    }

    Component {
        id: episodesBlock
        Column {
            id: episodes
            property var block
            readonly property int columns: root.narrow ? 1 : 2
            spacing: MusicStyle.sectionHeadGap
            topPadding: MusicStyle.sectionTop - MusicStyle.gapLarge
            MusicSectionHead {
                width: parent.width
                title: episodes.block?.section?.title || ""
                subtitle: Translation.tr("Podcasts")
            }
            GridLayout {
                width: parent.width
                columns: episodes.columns
                columnSpacing: MusicStyle.gap
                rowSpacing: MusicStyle.gap
                Repeater {
                    model: (episodes.block?.section?.items || []).slice(0, episodes.columns * 2)
                    MusicEpisodeCard {
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        item: modelData
                        caption: episodes.block.section.title || ""
                    }
                }
            }
        }
    }

    Component {
        id: recapBlock
        Item {
            property var block
            implicitHeight: banner.implicitHeight + MusicStyle.sectionTop
            MusicBanner {
                id: banner
                anchors.bottom: parent.bottom
                width: parent.width
                caption: Translation.tr("Recap")
                title: Translation.tr("Your year in music is here")
                body: Translation.tr("The songs, artists and playlists that marked your year.")
                MusicButton {
                    symbol: "auto_awesome"
                    label: Translation.tr("Open Recap")
                    kind: "onpc"
                    onClicked: MusicNav.go("recap")
                }
            }
        }
    }
}
