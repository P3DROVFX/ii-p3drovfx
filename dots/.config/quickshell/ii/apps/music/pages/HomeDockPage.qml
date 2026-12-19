pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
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
    readonly property string status: MusicStore.homeStatus

    model: status === "ready" || status === "partial" ? MusicStore.dockBlocks : []
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    spacing: MusicStyle.gap
    bottomMargin: MusicStyle.contentBottomDock
    cacheBuffer: height / 2
    ScrollBar.vertical: ScrollBar {}

    property real restoreY: 0
    Component.onCompleted: {
        MusicNav.captureViewFn = () => ({ scrollY: root.contentY - root.originY });
        restoreY = MusicNav.current?.view?.scrollY || 0;
    }
    onCountChanged: {
        if (count > 0 && restoreY > 0) {
            const y = restoreY;
            restoreY = 0;
            Qt.callLater(() => root.contentY = root.originY + y);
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
            case "hero": return heroBlock;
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

    // Shared caption: 12-13/700, tracking, uppercase.
    component Caption: MusicText {
        property color tint: MusicStyle.colPrimary
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: tint
        font.pixelSize: MusicStyle.textCaptionSize
        font.weight: MusicStyle.textCaptionWeight
        font.letterSpacing: MusicStyle.heroCaptionTracking
        font.capitalization: Font.AllUppercase
    }

    component Card: Rectangle {
        radius: MusicStyle.bannerRadius
        color: MusicStyle.colLayer1
    }

    // ── Hero ────────────────────────────────────────────────────────────────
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

                Caption {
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
                MusicText {
                    Layout.fillWidth: true
                    Layout.topMargin: MusicStyle.gapSmall
                    visible: text.length > 0
                    text: MusicStore.subtitle(hero.featured)
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: MusicStyle.colSubtext
                    font.pixelSize: MusicStyle.heroDockArtistsSize
                    font.weight: MusicStyle.textBodyWeight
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
                        Caption {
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
                        }
                        MusicText {
                            Layout.fillWidth: true
                            text: MusicStore.cardSubtitle(row2.release)
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: MusicStyle.colOnTertiaryContainer
                            font.pixelSize: MusicStyle.textBodySize
                            font.weight: MusicStyle.textBodyWeight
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
                                visible: MusicStore.caps.saveAlbum
                                symbol: "library_add"
                                label: Translation.tr("Save to library")
                                kind: "ontc-soft"
                            }
                        }
                    }
                }
            }

            Card {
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
        RowLayout {
            id: again
            property var block
            readonly property int fit: Math.max(1, Math.min(MusicStyle.dockAgainMax, Math.floor((width - (root.narrow ? 0 : MusicStyle.dockAgainTitleWidth)) / MusicStyle.dockAgainStep)))
            spacing: 0
            ColumnLayout {
                visible: !root.narrow
                Layout.fillWidth: false
                Layout.preferredWidth: MusicStyle.dockAgainTitleWidth
                Layout.alignment: Qt.AlignTop
                Layout.topMargin: MusicStyle.gapHuge
                spacing: MusicStyle.gapTiny
                MusicText {
                    Layout.fillWidth: true
                    text: again.block?.section?.title || ""
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    color: MusicStyle.colOnSurface
                    font.pixelSize: MusicStyle.textSectionSize
                    font.weight: MusicStyle.textSectionWeight
                    lineHeightMode: Text.FixedHeight
                    lineHeight: MusicStyle.textSectionLineHeight
                }
                MusicText {
                    Layout.fillWidth: true
                    text: Translation.tr("From your recent history")
                    wrapMode: Text.Wrap
                    color: MusicStyle.colSubtext
                    font.pixelSize: MusicStyle.textSmallSize
                    font.weight: MusicStyle.textSmallWeight
                }
            }
            Repeater {
                model: (again.block?.section?.items || []).slice(0, again.fit)
                AbstractButton {
                    id: tile
                    required property var modelData
                    required property int index
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    hoverEnabled: true
                    Accessible.name: modelData.title || ""
                    onClicked: MusicStore.activate(modelData, again.block.section.items, index, again.block.section.title)
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    background: null
                    contentItem: ColumnLayout {
                        spacing: MusicStyle.gapTiny
                        MusicCover {
                            Layout.alignment: Qt.AlignHCenter
                            size: MusicStyle.dockAgainCover
                            shape: MusicStyle.dockAgainShapes[tile.index % MusicStyle.dockAgainShapes.length]
                            url: tile.modelData.thumbnail || ""
                            scale: tile.hovered ? 1.05 : 1
                            Behavior on scale {
                                enabled: MusicStyle.animate
                                NumberAnimation { duration: MusicStyle.motionFast.duration }
                            }
                        }
                        MusicText {
                            Layout.fillWidth: true
                            Layout.topMargin: MusicStyle.gapTiny
                            text: tile.modelData.title || ""
                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideRight
                            color: MusicStyle.colOnSurface
                            font.pixelSize: MusicStyle.dockAgainTitleSize
                            font.weight: MusicStyle.textLabelWeight
                        }
                        MusicText {
                            Layout.fillWidth: true
                            text: MusicStore.subtitle(tile.modelData)
                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideRight
                            color: MusicStyle.colSubtext
                            font.pixelSize: MusicStyle.dockAgainSubSize
                            font.weight: MusicStyle.textSmallWeight
                        }
                    }
                }
            }
        }
    }

    // ── Linha 4: comece por aqui + seleção rápida ───────────────────────────
    Component {
        id: row4Block
        GridLayout {
            id: row4
            property var block
            readonly property var items: block?.section?.items || []
            readonly property var feature: items[0] || null
            readonly property var rest: items.slice(1, 1 + MusicStyle.dockQuickRows)
            columns: root.narrow ? 1 : 2
            columnSpacing: MusicStyle.gap
            rowSpacing: MusicStyle.gap

            Card {
                Layout.preferredWidth: root.narrow ? -1 : MusicStyle.dockFeatureWidth
                Layout.fillWidth: root.narrow
                Layout.fillHeight: true
                implicitHeight: featureCol.implicitHeight + MusicStyle.dockCardPad * 2
                ColumnLayout {
                    id: featureCol
                    anchors.fill: parent
                    anchors.margins: MusicStyle.dockCardPad
                    spacing: MusicStyle.gapTiny
                    Caption {
                        Layout.fillWidth: true
                        text: Translation.tr("Start here")
                    }
                    MusicCover {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.topMargin: MusicStyle.gap
                        Layout.bottomMargin: MusicStyle.gap
                        size: MusicStyle.dockFeatureCover
                        shape: "Sunny"
                        url: row4.feature?.thumbnail || ""
                    }
                    Item { Layout.fillHeight: true }
                    MusicText {
                        Layout.fillWidth: true
                        text: row4.feature?.title || ""
                        elide: Text.ElideRight
                        color: MusicStyle.colOnSurface
                        font.pixelSize: MusicStyle.textCardTitleLargeSize
                        font.weight: MusicStyle.textCardTitleLargeWeight
                        lineHeightMode: Text.FixedHeight
                        lineHeight: MusicStyle.textCardTitleLargeLineHeight
                    }
                    MusicText {
                        Layout.fillWidth: true
                        text: MusicStore.subtitle(row4.feature)
                        elide: Text.ElideRight
                        color: MusicStyle.colSubtext
                        font.pixelSize: MusicStyle.textBodySize
                        font.weight: MusicStyle.textBodyWeight
                    }
                    RowLayout {
                        Layout.topMargin: MusicStyle.gapLarge
                        spacing: MusicStyle.gapSmall
                        MusicButton {
                            symbol: "play_arrow"
                            fillIcon: true
                            label: Translation.tr("Play")
                            onClicked: MusicPlayer.playCollection(row4.items, 0, row4.block.section.title)
                        }
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                spacing: MusicStyle.rowGap
                MusicSectionHead {
                    Layout.fillWidth: true
                    Layout.bottomMargin: MusicStyle.gap - MusicStyle.rowGap
                    title: row4.block?.section?.title || ""
                    subtitle: Translation.tr("Each song starts a radio")
                    MusicButton {
                        symbol: "play_arrow"
                        fillIcon: true
                        label: Translation.tr("Play all")
                        kind: "tonal"
                        size: MusicStyle.buttonHeightSmall
                        onClicked: MusicPlayer.playCollection(row4.items, 0, row4.block.section.title)
                    }
                }
                Repeater {
                    model: row4.rest
                    MusicTrackRow {
                        required property var modelData
                        required property int index
                        Layout.fillWidth: true
                        item: modelData
                        itemIndex: index
                        count: row4.rest.length
                        onActivated: MusicPlayer.playCollection(row4.items, index + 1, row4.block.section.title)
                    }
                }
            }
        }
    }

    // ── Linha 5: lançamentos + rankings ─────────────────────────────────────
    Component {
        id: row5Block
        GridLayout {
            id: row5
            property var block
            readonly property var releases: (block?.section?.items || []).slice(1, 1 + MusicStyle.dockReleasesCount)
            readonly property var chart: (block?.chart?.items || []).slice(0, MusicStyle.dockChartRows)
            columns: root.narrow ? 1 : 2
            columnSpacing: MusicStyle.gap
            rowSpacing: MusicStyle.gap

            Rectangle {
                visible: row5.releases.length > 0
                Layout.fillWidth: true
                Layout.fillHeight: true
                implicitHeight: relCol.implicitHeight + MusicStyle.dockCardPad * 2
                radius: MusicStyle.bannerRadius
                color: MusicStyle.colSecondaryContainer
                ColumnLayout {
                    id: relCol
                    anchors.fill: parent
                    anchors.margins: MusicStyle.dockCardPad
                    spacing: MusicStyle.gapLarge
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: MusicStyle.gap
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            Caption {
                                Layout.fillWidth: true
                                text: Translation.tr("New releases")
                                tint: MusicStyle.colOnSecondaryContainer
                            }
                            MusicText {
                                Layout.fillWidth: true
                                text: row5.block?.section?.title || ""
                                elide: Text.ElideRight
                                color: MusicStyle.colOnSecondaryContainer
                                font.pixelSize: MusicStyle.dockReleasesTitleSize
                                font.weight: MusicStyle.dockReleasesTitleWeight
                                lineHeightMode: Text.FixedHeight
                                lineHeight: MusicStyle.dockReleasesTitleLineHeight
                            }
                        }
                        MusicButton {
                            symbol: "arrow_forward"
                            label: Translation.tr("See releases")
                            kind: "high"
                            onClicked: MusicNav.go("explore")
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: MusicStyle.gapLarge
                        Repeater {
                            model: row5.releases
                            AbstractButton {
                                id: rel
                                required property var modelData
                                required property int index
                                Layout.fillWidth: true
                                Layout.preferredWidth: 1
                                Layout.maximumWidth: MusicStyle.dockReleaseCover
                                hoverEnabled: true
                                Accessible.name: modelData.title || ""
                                onClicked: MusicStore.activate(modelData, row5.releases, index, "")
                                HoverHandler { cursorShape: Qt.PointingHandCursor }
                                background: null
                                contentItem: ColumnLayout {
                                    spacing: MusicStyle.gapTiny
                                    MusicCover {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: width
                                        size: MusicStyle.dockReleaseCover
                                        radius: MusicStyle.cardCoverRadius
                                        shape: MusicStyle.dockReleaseShapes[rel.index % MusicStyle.dockReleaseShapes.length]
                                        url: rel.modelData.thumbnail || ""
                                    }
                                    MusicText {
                                        Layout.fillWidth: true
                                        Layout.topMargin: MusicStyle.gapTiny
                                        text: rel.modelData.title || ""
                                        elide: Text.ElideRight
                                        color: MusicStyle.colOnSecondaryContainer
                                        font.pixelSize: MusicStyle.textLabelSize
                                        font.weight: MusicStyle.textLabelWeight
                                    }
                                    MusicText {
                                        Layout.fillWidth: true
                                        text: MusicStore.cardSubtitle(rel.modelData)
                                        elide: Text.ElideRight
                                        color: MusicStyle.colOnSecondaryContainer
                                        opacity: 0.8
                                        font.pixelSize: MusicStyle.textSmallSize
                                        font.weight: MusicStyle.textSmallWeight
                                    }
                                }
                            }
                        }
                    }
                    Item { Layout.fillHeight: true }
                }
            }

            Rectangle {
                visible: row5.chart.length > 0
                Layout.preferredWidth: root.narrow ? -1 : MusicStyle.dockChartWidth
                Layout.fillWidth: root.narrow || row5.releases.length === 0
                Layout.fillHeight: true
                implicitHeight: chartCol.implicitHeight + MusicStyle.dockCardPad * 2
                radius: MusicStyle.bannerRadius
                color: MusicStyle.colTertiaryContainer
                ColumnLayout {
                    id: chartCol
                    anchors.fill: parent
                    anchors.margins: MusicStyle.dockCardPad
                    spacing: MusicStyle.gapSmall
                    RowLayout {
                        Layout.fillWidth: true
                        Caption {
                            Layout.fillWidth: true
                            text: Translation.tr("Charts")
                            tint: MusicStyle.colOnTertiaryContainer
                        }
                    }
                    MusicText {
                        Layout.fillWidth: true
                        Layout.bottomMargin: MusicStyle.gapTiny
                        text: row5.block?.chart?.title || ""
                        elide: Text.ElideRight
                        color: MusicStyle.colOnTertiaryContainer
                        font.pixelSize: MusicStyle.textCardTitleLargeSize
                        font.weight: MusicStyle.textCardTitleWeight
                    }
                    Repeater {
                        model: row5.chart
                        AbstractButton {
                            id: rank
                            required property var modelData
                            required property int index
                            Layout.fillWidth: true
                            implicitHeight: MusicStyle.dockChartCover + MusicStyle.gap
                            hoverEnabled: true
                            Accessible.name: modelData.title || ""
                            onClicked: MusicPlayer.playCollection(row5.block.chart.items, index, row5.block.chart.title)
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            background: Rectangle {
                                radius: MusicStyle.radiusSmall
                                color: rank.hovered ? MusicStyle.colOnTertiaryContainerSoft : "transparent"
                            }
                            contentItem: RowLayout {
                                spacing: MusicStyle.gap
                                MusicText {
                                    Layout.preferredWidth: MusicStyle.dockChartRankSize
                                    text: rank.index + 1
                                    horizontalAlignment: Text.AlignHCenter
                                    color: MusicStyle.colOnTertiaryContainer
                                    font.pixelSize: MusicStyle.dockChartRankSize
                                    font.weight: Font.ExtraBold
                                    font.features: MusicStyle.tabular
                                }
                                MusicCover {
                                    size: MusicStyle.dockChartCover
                                    radius: MusicStyle.radiusCoverSmall
                                    url: rank.modelData.thumbnail || ""
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 0
                                    MusicText {
                                        Layout.fillWidth: true
                                        text: rank.modelData.title || ""
                                        elide: Text.ElideRight
                                        color: MusicStyle.colOnTertiaryContainer
                                        font.pixelSize: MusicStyle.textLabelSize
                                        font.weight: MusicStyle.textLabelWeight
                                    }
                                    MusicText {
                                        Layout.fillWidth: true
                                        text: MusicStore.subtitle(rank.modelData)
                                        elide: Text.ElideRight
                                        color: MusicStyle.colOnTertiaryContainer
                                        opacity: 0.8
                                        font.pixelSize: MusicStyle.textSmallSize
                                        font.weight: MusicStyle.textSmallWeight
                                    }
                                }
                            }
                        }
                    }
                }
            }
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
