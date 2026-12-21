pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

// Início, estilo B (§9.2, quadro HomeExpressiva). Same service sections as style A,
// mapped by MusicStore.dockBlocks into expressive blocks. Unmatched sections fall
// back to style A shelves, so nothing is dropped.
ListView {
    id: root
    objectName: "musicHomeDock"
    readonly property bool wide: width >= MusicStyle.wideBreakpoint - MusicStyle.windowPadding * 2
    readonly property bool narrow: width < MusicStyle.narrowBreakpoint - MusicStyle.windowPadding * 2
    // Held on the skeleton until the user's taste is in, so the page builds once.
    readonly property string status: MusicStore.homeHeld && ["ready", "partial"].includes(MusicStore.homeStatus) ? "loading" : MusicStore.homeStatus

    model: status === "ready" || status === "partial" ? MusicStore.dockBlocks : []
    clip: true
    boundsBehavior: MusicStyle.scrollBounce ? Flickable.DragOverBounds : Flickable.StopAtBounds
    spacing: MusicStyle.gap
    bottomMargin: MusicStore.dockReserve
    cacheBuffer: height / 2
    ScrollBar.vertical: ScrollBar {}
    TouchpadScrollHandler {
        id: scrollHandler
        flickable: root
        forceEnabled: true
        bounce: MusicStyle.scrollBounce
    }

    property real restoreY: 0
    Component.onCompleted: {
        MusicNav.captureViewFn = () => ({ scrollY: root.contentY - root.originY });
        restoreY = MusicNav.current?.view?.scrollY || 0;
    }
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
        kind: root.status
        actionLabel: kind === "expired" ? Translation.tr("Reconnect") : Translation.tr("Try again")
        onAction: root.status === "expired" ? MusicStore.backend.signIn() : MusicStore.reload(MusicStore.homeFilter)
    }

    delegate: Loader {
        id: block
        required property var modelData
        width: root.width
        sourceComponent: {
            switch (modelData.kind) {
            case "hero": return tasteHeroBlock;
            case "heroFeed": return heroBlock;
            case "yours": return yoursBlock;
            case "divider": return discoverBlock;
            case "row2": return row2Block;
            case "again": return againBlock;
            case "row4": return row4Block;
            case "row5": return row5Block;
            case "episodes": return episodesBlock;
            default: return shelfBlock;
            }
        }
        onLoaded: item.block = Qt.binding(() => block.modelData)
    }

    // ── Hero from the user's taste ──────────────────────────────────────────
    Component {
        id: tasteHeroBlock
        MusicTasteHero {
            property var block
            narrow: root.narrow
        }
    }

    // ── Liked songs + your playlists ────────────────────────────────────────
    Component {
        id: yoursBlock
        Item {
            property var block
            implicitHeight: yours.implicitHeight + MusicStyle.sectionTop - MusicStyle.gap
            MusicYoursRow {
                id: yours
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                narrow: root.narrow
            }
        }
    }

    // ── Discover: the generic feed after the user's own blocks ──────────────
    Component {
        id: discoverBlock
        Item {
            property var block
            implicitHeight: discoverCol.implicitHeight + MusicStyle.sectionTop
            ColumnLayout {
                id: discoverCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                spacing: 0
                MusicDockCaption {
                    Layout.fillWidth: true
                    text: Translation.tr("Discover")
                }
                MusicText {
                    Layout.fillWidth: true
                    text: Translation.tr("New, trending and beyond your usual")
                    axes: MusicStyle.axesDisplay
                    color: MusicStyle.colOnSurface
                    font.pixelSize: MusicStyle.spotlightTitleSize
                    wrapMode: Text.Wrap
                }
            }
        }
    }

    // ── Hero (feed, when there is no taste yet) ─────────────────────────────
    Component {
        id: heroBlock
        Item {
            id: hero
            property var block
            readonly property var items: block?.section?.items || []
            property int selected: 0
            readonly property var featured: items[Math.min(selected, items.length - 1)] || ({})
            readonly property bool collage: root.wide && items.length >= 2
            implicitHeight: MusicStyle.heroDockHeight

            ColumnLayout {
                anchors.left: parent.left
                anchors.right: hero.collage ? collageBox.left : parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 0

                MusicDockCaption {
                    Layout.fillWidth: true
                    text: hero.block?.section?.title || Translation.tr("Made for you")
                    font.pixelSize: MusicStyle.heroCaptionSize
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: MusicStyle.heroDockPlayGap
                    MusicText {
                        id: heroTitle
                        Layout.fillWidth: true
                        Layout.preferredHeight: MusicStyle.heroHomeDockLineHeight * 2
                        Layout.maximumHeight: MusicStyle.heroHomeDockLineHeight * 2
                        // Long service names shrink (whole words, up to 2 lines) instead of eliding mid-word.
                        text: hero.featured.title || ""
                        textFormat: Text.PlainText
                        wrapMode: Text.WordWrap
                        elide: Text.ElideRight
                        verticalAlignment: Text.AlignVCenter
                        fontSizeMode: Text.Fit
                        minimumPixelSize: MusicStyle.heroNarrowSize
                        axes: MusicStyle.axesHero
                        color: MusicStyle.colOnSecondaryContainer
                        font.pixelSize: hero.collage ? MusicStyle.heroHomeDockSize : MusicStyle.heroDetailSize
                        font.letterSpacing: MusicStyle.heroHomeDockTracking
                        lineHeightMode: Text.ProportionalHeight
                        lineHeight: 0.86
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        TapHandler {
                            onTapped: MusicStore.activate(hero.featured, hero.items, hero.selected, hero.block?.section?.title || "")
                        }
                    }
                    MusicIconButton {
                        Layout.alignment: Qt.AlignVCenter
                        symbol: "play_arrow"
                        label: Translation.tr("Play")
                        kind: "filled"
                        fillIcon: true
                        size: MusicStyle.iconButtonHero
                        iconPx: MusicStyle.iconHero
                        onClicked: MusicStore.playContainer(hero.featured, hero.block.section.title)
                    }
                }
                MusicArtistLinks {
                    Layout.fillWidth: true
                    Layout.topMargin: MusicStyle.gapSmall
                    visible: hasLinks || fallbackText.length > 0
                    artists: hero.featured?.type !== "artist" ? MusicNav.artistsOf(hero.featured) : []
                    fallbackText: MusicStore.subtitle(hero.featured)
                    color: MusicStyle.colSubtext
                    hoverColor: MusicStyle.colPrimary
                    pixelSize: MusicStyle.heroDockArtistsSize
                    weight: MusicStyle.textBodyWeight
                    lineHeightMode: Text.FixedHeight
                    lineHeight: MusicStyle.heroDockArtistsLineHeight
                }
                MusicChipRow {
                    Layout.fillWidth: true
                    Layout.topMargin: MusicStyle.gapLarge
                    visible: hero.items.length > 1
                    items: hero.items.slice(0, MusicStyle.heroDockChips).map((it, i) => ({ id: String(i), label: it.title || "" }))
                    selectedId: String(hero.selected)
                    onSelected: itemId => hero.selected = Number(itemId)
                }
            }

            // Decorative collage (Accessible.ignored): five covers with fixed shapes.
            Item {
                id: collageBox
                visible: hero.collage
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: MusicStyle.heroDockCollage
                Accessible.ignored: true
                readonly property var pick: i => hero.items[(hero.selected + i) % hero.items.length]?.thumbnail || ""
                Repeater {
                    model: MusicStyle.heroDockCollageItems
                    MusicCover {
                        required property var modelData
                        required property int index
                        x: modelData.x
                        y: modelData.y
                        width: modelData.w
                        height: modelData.h
                        size: modelData.w
                        radius: modelData.radius
                        rotation: modelData.rotation
                        shape: modelData.shape
                        url: collageBox.pick(index)
                    }
                }
            }
        }
    }

    // ── Linha 2: novo álbum · momentos · recap ──────────────────────────────
    Component {
        id: row2Block
        GridLayout {
            id: row2
            property var block
            readonly property var release: block?.section?.items?.[0] ?? null
            columns: root.narrow ? 1 : (MusicStore.caps.recap ? 3 : 2)
            columnSpacing: MusicStyle.gap
            rowSpacing: MusicStyle.gap

            Rectangle {
                visible: !!row2.release
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.preferredHeight: MusicStyle.dockRow2Height
                radius: MusicStyle.bannerRadius
                color: MusicStyle.colTertiaryContainer
                RowLayout {
                    anchors.fill: parent
                    anchors.margins: (MusicStyle.dockRow2Height - MusicStyle.dockReleaseCover) / 2
                    spacing: MusicStyle.gapLarge
                    MusicCover {
                        size: MusicStyle.dockReleaseCover
                        radius: MusicStyle.cardCoverRadius
                        url: row2.release?.thumbnail || ""
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: MusicStore.activate(row2.release, [row2.release], 0, "")
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        MusicDockCaption {
                            Layout.fillWidth: true
                            text: row2.release?.type === "album" ? Translation.tr("New album") : (row2.block?.section?.title || "")
                            tint: MusicStyle.colOnTertiaryContainer
                        }
                        MusicText {
                            Layout.fillWidth: true
                            text: row2.release?.title || ""
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: MusicStyle.colOnTertiaryContainer
                            font.pixelSize: MusicStyle.textCardTitleSize
                            font.weight: MusicStyle.textCardTitleWeight
                            lineHeightMode: Text.FixedHeight
                            lineHeight: MusicStyle.textCardTitleLineHeight
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            TapHandler {
                                onTapped: MusicStore.activate(row2.release, [row2.release], 0, "")
                            }
                        }
                        MusicArtistLinks {
                            Layout.fillWidth: true
                            visible: hasLinks || fallbackText.length > 0
                            artists: row2.release?.type !== "artist" ? MusicNav.artistsOf(row2.release) : []
                            prefixText: row2.release?.type === "album" ? Translation.tr("Album") + " · "
                                : row2.release?.type === "playlist" ? Translation.tr("Playlist") + " · " : ""
                            fallbackText: MusicStore.cardSubtitle(row2.release)
                            color: MusicStyle.colOnTertiaryContainer
                            hoverColor: MusicStyle.colOnTertiaryContainer
                            pixelSize: MusicStyle.textBodySize
                            weight: MusicStyle.textBodyWeight
                            lineHeightMode: Text.FixedHeight
                            lineHeight: MusicStyle.textBodyLineHeight
                        }
                        RowLayout {
                            Layout.topMargin: MusicStyle.gap
                            spacing: MusicStyle.gapSmall
                            MusicButton {
                                symbol: "play_arrow"
                                fillIcon: true
                                label: Translation.tr("Listen")
                                kind: "ontc"
                                onClicked: MusicStore.playContainer(row2.release, "")
                            }
                            MusicIconButton {
                                visible: MusicStore.caps.saveAlbum && row2.release?.type === "album" && !!row2.release?.browseId
                                symbol: MusicStore.saved[row2.release?.browseId] === "yes" ? "library_add_check" : "library_add"
                                busy: MusicStore.saved[row2.release?.browseId] === "pending"
                                label: MusicStore.saved[row2.release?.browseId] === "yes" ? Translation.tr("Saved") : Translation.tr("Save to library")
                                kind: "ontc-soft"
                                onClicked: MusicStore.toggleSaved(row2.release.browseId)
                            }
                        }
                    }
                }
            }

            MusicDockCard {
                visible: MusicStore.moods.length > 0
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.preferredHeight: MusicStyle.dockRow2Height
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: MusicStyle.gapLarge + MusicStyle.gapTiny
                    spacing: MusicStyle.gapSmall
                    RowLayout {
                        Layout.fillWidth: true
                        MusicText {
                            Layout.fillWidth: true
                            text: Translation.tr("Moods and genres")
                            elide: Text.ElideRight
                            color: MusicStyle.colOnSurface
                            font.pixelSize: MusicStyle.dockCardTitleSize
                            font.weight: MusicStyle.textSectionWeight
                        }
                        MusicIconButton {
                            symbol: "arrow_forward"
                            label: Translation.tr("See all")
                            kind: "layer"
                            size: MusicStyle.dockArrow
                            iconPx: MusicStyle.iconSmall
                            onClicked: MusicNav.go("explore")
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: MusicStyle.gapSmall
                        Repeater {
                            model: MusicStore.moods.slice(0, MusicStyle.dockMoodCount)
                            AbstractButton {
                                id: mood
                                required property var modelData
                                required property int index
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                hoverEnabled: true
                                Accessible.name: modelData.label
                                onClicked: MusicStore.reload(modelData.id)
                                HoverHandler { cursorShape: Qt.PointingHandCursor }
                                background: null
                                contentItem: ColumnLayout {
                                    spacing: MusicStyle.gapTiny
                                    MusicShapeIcon {
                                        Layout.alignment: Qt.AlignHCenter
                                        size: MusicStyle.dockMoodShape
                                        iconSize: MusicStyle.iconLarge
                                        shape: MusicStyle.moodShapes[mood.index % MusicStyle.moodShapes.length]
                                        symbol: mood.modelData.symbol
                                        backgroundColor: [MusicStyle.colSecondaryContainer, MusicStyle.colTertiaryContainer, MusicStyle.colPrimaryContainer, MusicStyle.colSurfaceHighest][mood.index % 4]
                                        iconColor: [MusicStyle.colOnSecondaryContainer, MusicStyle.colOnTertiaryContainer, MusicStyle.colOnPrimaryContainer, MusicStyle.colOnSurface][mood.index % 4]
                                        scale: mood.hovered ? 1.06 : 1
                                        Behavior on scale {
                                            enabled: MusicStyle.animate
                                            NumberAnimation { duration: MusicStyle.motionFast.duration }
                                        }
                                    }
                                    MusicText {
                                        Layout.fillWidth: true
                                        text: mood.modelData.label
                                        horizontalAlignment: Text.AlignHCenter
                                        elide: Text.ElideRight
                                        color: MusicStyle.colOnSurface
                                        font.pixelSize: MusicStyle.textSmallSize
                                        font.weight: MusicStyle.textLabelWeight
                                    }
                                }
                            }
                        }
                    }
                }
            }

            MusicBanner {
                visible: MusicStore.caps.recap
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.preferredHeight: MusicStyle.dockRow2Height
                caption: Translation.tr("Recap")
                title: Translation.tr("Your year in music is here")
                titleSize: MusicStyle.textCardTitleLargeSize
                MusicButton {
                    symbol: "auto_awesome"
                    label: Translation.tr("Open Recap")
                    kind: "onpc"
                    onClicked: MusicNav.go("recap")
                }
            }
        }
    }

    // ── Ouvir novamente ─────────────────────────────────────────────────────
    Component {
        id: againBlock
        MusicDockHistory {
            property var block
            title: block?.section?.title || ""
            subtitle: Translation.tr("From your recent history")
            items: block?.section?.items || []
            narrow: root.narrow
            linkArtists: true
            onItemActivated: (item, index) => MusicStore.activate(item, block.section.items, index, block.section.title)
        }
    }

    // ── Linha 4: comece por aqui + seleção rápida ───────────────────────────
    Component {
        id: row4Block
        MusicDockRow4 {
            property var block
            readonly property var items: block?.section?.items || []
            narrow: root.narrow
            linkArtists: true
            featureCaption: Translation.tr("Start here")
            feature: items[0] || null
            listTitle: block?.section?.title || ""
            listSubtitle: Translation.tr("Each song starts a radio")
            tracks: items.slice(1, 1 + MusicStyle.dockQuickRows)
            onFeatureActivated: MusicStore.activate(items[0] || null, items, 0, block?.section?.title || "")
            onFeaturePlayed: MusicPlayer.playCollection(items, 0, block.section.title)
            onPlayAllActivated: MusicPlayer.playCollection(items, 0, block.section.title)
            onTrackActivated: (item, index) => MusicPlayer.playCollection(items, index + 1, block.section.title)
        }
    }

    // ── Linha 5: lançamentos + rankings ─────────────────────────────────────
    Component {
        id: row5Block
        MusicDockRow5 {
            property var block
            readonly property var releases: (block?.section?.items || []).slice(1, 1 + MusicStyle.dockReleasesCount)
            readonly property var chart: (block?.chart?.items || []).slice(0, MusicStyle.dockChartRows)
            narrow: root.narrow
            linkArtists: true
            leftCaption: Translation.tr("New releases")
            leftTitle: block?.section?.title || ""
            leftActionLabel: Translation.tr("See releases")
            leftItems: releases
            rightCaption: Translation.tr("Charts")
            rightTitle: block?.chart?.title || ""
            rightItems: chart
            onLeftAction: MusicNav.go("explore")
            onLeftItemActivated: (item, index) => MusicStore.activate(item, releases, index, "")
            onRightItemActivated: (item, index) => MusicPlayer.playCollection(block.chart.items, index, block.chart.title)
        }
    }

    // ── Episódios ───────────────────────────────────────────────────────────
    Component {
        id: episodesBlock
        Column {
            id: episodes
            property var block
            readonly property int columns: root.narrow ? 1 : MusicStyle.dockEpisodes
            spacing: MusicStyle.sectionHeadGap
            topPadding: MusicStyle.sectionTop - MusicStyle.gap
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
                    model: (episodes.block?.section?.items || []).slice(0, episodes.columns)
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
        id: shelfBlock
        MusicShelf {
            property var block
            section: block?.section ?? ({})
        }
    }
}
