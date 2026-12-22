pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

// Início B — fonte Servidor (matching prototype PNG & HomeDockPage blocks).
// Offline banner stays visible while content remains legible and playback actions disable individually.
ListView {
    id: root
    objectName: "musicSourceHomeServer"
    readonly property bool wide: width >= 1000
    readonly property bool narrow: width < 760
    readonly property string srcId: MusicSources.current
    readonly property bool canRemoteMutate: MusicSources.canRemoteMutate(root.srcId)
    readonly property var rawTracks: {
        void MusicCatalogIndex.catalogVersion;
        return MusicCatalogIndex.tracks();
    }
    readonly property var albums: {
        void MusicCatalogIndex.catalogVersion;
        return MusicCatalogIndex.albums();
    }
    readonly property var artists: {
        void MusicCatalogIndex.catalogVersion;
        return MusicCatalogIndex.artists();
    }
    readonly property var genres: {
        void MusicCatalogIndex.catalogVersion;
        return MusicCatalogIndex.genres();
    }
    readonly property var playlists: {
        void MusicCatalogIndex.catalogVersion;
        void MusicCatalogIndex.playlistsVersion;
        return MusicCatalogIndex.playlists();
    }
    readonly property var historyTracks: {
        void MusicCatalogIndex.catalogVersion;
        void MusicCatalogIndex.historyVersion;
        return MusicCatalogIndex.history();
    }
    readonly property var likedTracks: rawTracks.filter(t => {
        const st = MusicStore.likeState(t);
        return st === "yes" || (st === "unknown" && t.liked);
    })
    readonly property var mostPlayed: {
        void MusicCatalogIndex.catalogVersion;
        void MusicCatalogIndex.playCountVersion;
        return MusicCatalogIndex.mostPlayed(MusicStyle.dockChartRows);
    }
    readonly property var quickTracks: rawTracks.slice(0, 8)
    readonly property var featuredLiked: likedTracks[0] || rawTracks[0] || ({})
    readonly property string topArtist: artists[0]?.title || ""
    readonly property string heroArtist: {
        if (selectedHeroChip === "favorites") return Translation.tr("Favorites");
        if (selectedHeroChip === "shuffle") return Translation.tr("Shuffle");
        if (selectedHeroChip.startsWith("genre:")) return selectedHeroChip.slice(6);
        return topArtist || MusicSources.name;
    }
    readonly property var heroPool: {
        if (selectedHeroChip === "favorites" && likedTracks.length > 0) return likedTracks;
        if (selectedHeroChip.startsWith("genre:")) {
            const g = selectedHeroChip.slice(6).toLowerCase();
            const hits = rawTracks.filter(t => String(t.genre || "").toLowerCase() === g);
            if (hits.length > 0) return hits;
        }
        return rawTracks;
    }
    property string selectedHeroChip: "mix"

    readonly property var heroChips: {
        const out = [{ id: "mix", label: root.topArtist ? Translation.tr("Mix %1").arg(root.topArtist) : Translation.tr("Mix") }];
        if (root.genres.length > 0)
            out.push({ id: "genre:" + root.genres[0].title, label: Translation.tr("Mix %1").arg(root.genres[0].title) });
        out.push({ id: "shuffle", label: Translation.tr("Shuffle") });
        if (root.likedTracks.length > 0)
            out.push({ id: "favorites", label: Translation.tr("Favorites") });
        return out;
    }

    readonly property var playableRawTracks: root.rawTracks.filter(t => MusicSources.isTrackPlayable(t))
    readonly property var playableHeroPool: root.heroPool.filter(t => MusicSources.isTrackPlayable(t))
    readonly property var playableQuickTracks: root.quickTracks.filter(t => MusicSources.isTrackPlayable(t))

    function playListAt(list, index, title) {
        const items = list || [];
        const item = index >= 0 && index < items.length ? items[index] : null;
        if (!item || !MusicSources.isTrackPlayable(item)) {
            MusicStore.toast(
                item?.available === false
                    ? Translation.tr("This song is not available")
                    : Translation.tr("Unavailable while offline"),
                "cloud_off", "info", "", null
            );
            return;
        }
        const playable = [];
        let rel = 0;
        for (let i = 0; i < items.length; i++) {
            if (!MusicSources.isTrackPlayable(items[i])) continue;
            if (i === index) rel = playable.length;
            playable.push(items[i]);
        }
        if (playable.length > 0)
            MusicPlayer.playCollection(playable, rel, title);
    }

    function playInstantMix(seedTrack) {
        if (!root.canRemoteMutate) return;
        if (seedTrack?.videoId && MusicSources.sourceKindOf(seedTrack.videoId) !== "local") {
            MusicStore.startRadio(seedTrack);
            return;
        }
        const pool = root.playableHeroPool.length > 0 ? root.playableHeroPool : root.playableRawTracks;
        if (pool.length > 0)
            MusicPlayer.playShuffled(pool, Translation.tr("Mix %1").arg(root.heroArtist));
    }

    readonly property var sectionsModel: {
        if (rawTracks.length === 0) return [];
        const out = ["hero", "row2"];
        if (historyTracks.length > 0) out.push("again");
        out.push("row4");
        out.push("row5");
        if (playlists.length > 0) out.push("playlists");
        return out;
    }

    model: sectionsModel
    clip: true
    boundsBehavior: MusicStyle.scrollBounce ? Flickable.DragOverBounds : Flickable.StopAtBounds
    spacing: 20
    bottomMargin: MusicStore.homeStyle === "dock" ? MusicStore.dockReserve
        : MusicPlayer.hasTrack ? MusicStyle.contentBottomRail : MusicStyle.contentBottomNoPlayer
    cacheBuffer: height / 2
    ScrollBar.vertical: MusicScrollBar {}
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
        spacing: MusicStyle.gap
        bottomPadding: MusicStyle.gapSmall

        SourceStateBanner {
            width: parent.width
        }

        MusicSkeleton {
            width: parent.width
            height: visible ? root.height * 0.7 : 0
            visible: MusicSources.loading && root.rawTracks.length === 0
        }
    }

    MusicEmptyState {
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.max(40, root.height * 0.25)
        visible: !MusicSources.loading && root.rawTracks.length === 0 && !MusicSources.currentOffline
        kind: "empty"
        symbol: "dns"
        title: Translation.tr("No music on this server yet")
        text: Translation.tr("Check your server libraries or refresh to load your catalog.")
        actionLabel: Translation.tr("Try again")
        onAction: MusicSources.refresh()
    }

    delegate: Loader {
        id: block
        required property string modelData
        width: root.width
        sourceComponent: {
            switch (modelData) {
            case "hero": return heroBlock;
            case "row2": return row2Block;
            case "again": return againBlock;
            case "row4": return row4Block;
            case "row5": return row5Block;
            case "playlists": return playlistsBlock;
            default: return null;
            }
        }
    }

    // ── Hero: 2-line Mix\nArtist + circular play + 3-cover mosaic ───────────
    Component {
        id: heroBlock
        Item {
            id: hero
            readonly property bool showMosaic: root.wide && root.heroPool.length >= 2
            readonly property var t0: root.heroPool[0] || ({})
            readonly property var t1: root.heroPool[1] || t0
            readonly property var t2: root.heroPool[2] || t1
            readonly property int remaining: Math.max(0, root.heroPool.length - 3)
            implicitHeight: showMosaic ? 320 : Math.max(200, heroLeft.implicitHeight + MusicStyle.gapLarge)

            RowLayout {
                anchors.fill: parent
                spacing: MusicStyle.gapLarge

                ColumnLayout {
                    id: heroLeft
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 0

                    MusicDockCaption {
                        Layout.fillWidth: true
                        text: Translation.tr("Instant mix from server")
                        font.pixelSize: MusicStyle.heroCaptionSize
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: MusicStyle.gapTiny
                        spacing: root.narrow ? MusicStyle.gap : MusicStyle.heroDockPlayGap

                        MusicText {
                            Layout.fillWidth: true
                            Layout.preferredHeight: root.narrow ? -1 : MusicStyle.heroHomeDockLineHeight * 2
                            Layout.maximumHeight: root.narrow ? -1 : MusicStyle.heroHomeDockLineHeight * 2
                            text: Translation.tr("Mix") + "\n" + root.heroArtist
                            textFormat: Text.PlainText
                            wrapMode: Text.WordWrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                            verticalAlignment: Text.AlignVCenter
                            fontSizeMode: Text.Fit
                            minimumPixelSize: root.narrow ? 40 : MusicStyle.heroNarrowSize
                            axes: MusicStyle.axesHero
                            color: MusicStyle.colOnSecondaryContainer
                            font.pixelSize: root.narrow ? 56 : hero.showMosaic ? 116 : MusicStyle.heroHomeDockSize
                            font.letterSpacing: root.narrow ? -2 : MusicStyle.heroHomeDockTracking
                            lineHeightMode: Text.ProportionalHeight
                            lineHeight: 0.86
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            TapHandler {
                                onTapped: root.playInstantMix(hero.t0)
                            }
                        }

                        MusicIconButton {
                            Layout.alignment: Qt.AlignVCenter
                            symbol: "play_arrow"
                            label: Translation.tr("Play")
                            kind: "filled"
                            fillIcon: true
                            isEnabled: root.playableHeroPool.length > 0
                            size: root.narrow ? 64 : MusicStyle.iconButtonHero
                            iconPx: root.narrow ? 32 : MusicStyle.iconHero
                            onClicked: {
                                if (root.playableHeroPool.length === 0) return;
                                if (root.selectedHeroChip === "shuffle")
                                    MusicPlayer.playShuffled(root.playableHeroPool, root.heroArtist);
                                else
                                    MusicPlayer.playCollection(root.playableHeroPool, 0, Translation.tr("Mix %1").arg(root.heroArtist));
                            }
                        }
                    }

                    MusicText {
                        Layout.fillWidth: true
                        Layout.topMargin: MusicStyle.gapSmall
                        visible: root.artists.length > 0
                        text: Translation.tr("Based on %1 and more from your collection")
                            .arg(root.artists.slice(0, 3).map(a => a.title).join(", "))
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: MusicStyle.colSubtext
                        font.pixelSize: root.narrow ? MusicStyle.textBodySize : MusicStyle.heroDockArtistsSize
                    }

                    MusicChipRow {
                        Layout.fillWidth: true
                        Layout.topMargin: MusicStyle.gapLarge
                        items: root.heroChips
                        selectedId: root.selectedHeroChip
                        onSelected: id => {
                            if (id === "shuffle" && root.playableRawTracks.length > 0)
                                MusicPlayer.playShuffled(root.playableRawTracks, MusicSources.name);
                            root.selectedHeroChip = id;
                        }
                    }
                }

                // Right 3-cover mosaic (large left + 2 stacked right)
                RowLayout {
                    visible: hero.showMosaic
                    Layout.preferredWidth: Math.min(540, Math.round(root.width * 0.44))
                    Layout.fillHeight: true
                    spacing: MusicStyle.gap

                    // Main large cover
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1.25
                        Layout.fillHeight: true
                        radius: MusicStyle.bannerRadius
                        color: MusicStyle.colLayer1
                        clip: true

                        MusicCover {
                            anchors.fill: parent
                            size: Math.max(width, height)
                            radius: MusicStyle.bannerRadius
                            url: hero.t0?.thumbnail || ""
                        }
                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            height: parent.height * 0.48
                            radius: MusicStyle.bannerRadius
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: "transparent" }
                                GradientStop { position: 1.0; color: "#c0000000" }
                            }
                        }
                        ColumnLayout {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.margins: MusicStyle.gapLarge
                            spacing: 4
                            MusicDockCaption {
                                text: Translation.tr("Starts with")
                                tint: "#e0ffffff"
                            }
                            MusicText {
                                Layout.fillWidth: true
                                text: hero.t0?.title || ""
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                color: "#ffffff"
                                font.pixelSize: 28
                                font.weight: 800
                            }
                            Rectangle {
                                visible: !!(hero.t0?.artist)
                                color: "#ffffff"
                                radius: height / 2
                                implicitHeight: 24
                                implicitWidth: artistPill.implicitWidth + 20
                                MusicText {
                                    id: artistPill
                                    anchors.centerIn: parent
                                    text: hero.t0?.artist || ""
                                    textFormat: Text.PlainText
                                    color: MusicStyle.colPrimary
                                    font.pixelSize: MusicStyle.textSmallSize
                                    font.weight: 700
                                }
                            }
                        }
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        TapHandler {
                            onTapped: root.playListAt(root.heroPool, 0, Translation.tr("Mix %1").arg(root.heroArtist))
                        }
                    }

                    // 2 stacked smaller covers
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        Layout.fillHeight: true
                        spacing: MusicStyle.gap

                        Repeater {
                            model: [
                                { cap: Translation.tr("Up next"), track: hero.t1, idx: 1 },
                                { cap: hero.remaining > 0 ? Translation.tr("And %1 more").arg(hero.remaining) : Translation.tr("More"), track: hero.t2, idx: 2 }
                            ]
                            Rectangle {
                                id: sideTile
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: MusicStyle.bannerRadius
                                color: MusicStyle.colLayer1
                                clip: true

                                MusicCover {
                                    anchors.fill: parent
                                    size: Math.max(width, height)
                                    radius: MusicStyle.bannerRadius
                                    url: sideTile.modelData.track?.thumbnail || ""
                                }
                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    height: parent.height * 0.6
                                    radius: MusicStyle.bannerRadius
                                    gradient: Gradient {
                                        GradientStop { position: 0.0; color: "transparent" }
                                        GradientStop { position: 1.0; color: "#c0000000" }
                                    }
                                }
                                ColumnLayout {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    anchors.margins: MusicStyle.gap
                                    spacing: 1
                                    MusicDockCaption {
                                        text: sideTile.modelData.cap
                                        tint: "#d8ffffff"
                                    }
                                    MusicText {
                                        Layout.fillWidth: true
                                        text: sideTile.modelData.track?.title || ""
                                        textFormat: Text.PlainText
                                        elide: Text.ElideRight
                                        color: "#ffffff"
                                        font.pixelSize: MusicStyle.textCardTitleSize
                                        font.weight: 800
                                    }
                                    MusicText {
                                        Layout.fillWidth: true
                                        visible: !!(sideTile.modelData.track?.artist)
                                        text: sideTile.modelData.track?.artist || ""
                                        textFormat: Text.PlainText
                                        elide: Text.ElideRight
                                        color: "#e6ffffff"
                                        font.pixelSize: MusicStyle.textSmallSize
                                    }
                                }
                                HoverHandler { cursorShape: Qt.PointingHandCursor }
                                TapHandler {
                                    onTapped: root.playListAt(root.heroPool, sideTile.modelData.idx, Translation.tr("Mix %1").arg(root.heroArtist))
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ── Row 2: New on server · Genres (colored shapes!) · Server stats ───────
    Component {
        id: row2Block
        GridLayout {
            id: row2
            columns: root.narrow ? 1 : 3
            columnSpacing: MusicStyle.gap
            rowSpacing: MusicStyle.gap

            // Card 1: Latest album
            Rectangle {
                visible: root.albums.length > 0
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.preferredHeight: MusicStyle.dockRow2Height
                radius: MusicStyle.bannerRadius
                color: MusicStyle.colTertiaryContainer
                RowLayout {
                    anchors.fill: parent
                    anchors.margins: (MusicStyle.dockRow2Height - MusicStyle.dockReleaseCover) / 2
                    spacing: MusicStyle.gap
                    MusicCover {
                        size: MusicStyle.dockReleaseCover
                        radius: MusicStyle.cardCoverRadius
                        url: root.albums[0]?.thumbnail || ""
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: MusicNav.openAlbum(root.albums[0].title, root.albums[0].id)
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        MusicDockCaption {
                            Layout.fillWidth: true
                            text: Translation.tr("New on server")
                            tint: MusicStyle.colOnTertiaryContainer
                        }
                        MusicText {
                            Layout.fillWidth: true
                            text: root.albums[0]?.title || ""
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: MusicStyle.colOnTertiaryContainer
                            font.pixelSize: MusicStyle.textCardTitleSize
                            font.weight: MusicStyle.textCardTitleWeight
                        }
                        MusicText {
                            Layout.fillWidth: true
                            text: root.albums[0]?.artist || ""
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: MusicStyle.colOnTertiaryContainer
                            font.pixelSize: MusicStyle.textSmallSize
                            opacity: 0.8
                        }
                        MusicButton {
                            readonly property var playableAlbumTracks: (root.albums[0]?.tracks || []).filter(t => MusicSources.isTrackPlayable(t))
                            Layout.topMargin: MusicStyle.gapSmall
                            symbol: "play_arrow"
                            fillIcon: true
                            isEnabled: playableAlbumTracks.length > 0
                            label: Translation.tr("Listen")
                            kind: "ontc"
                            size: MusicStyle.buttonHeightSmall
                            onClicked: {
                                const alb = root.albums[0];
                                if (alb && playableAlbumTracks.length > 0)
                                    MusicPlayer.playCollection(playableAlbumTracks, 0, alb.title);
                            }
                        }
                    }
                }
            }

            // Card 2: Genres (colored Material shapes row, matching HomeDockPage)
            MusicDockCard {
                visible: root.genres.length > 0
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
                            text: Translation.tr("Genres")
                            elide: Text.ElideRight
                            color: MusicStyle.colOnSurface
                            font.pixelSize: MusicStyle.dockCardTitleSize
                            font.weight: MusicStyle.textSectionWeight
                        }
                        MusicIconButton {
                            symbol: "arrow_forward"
                            label: Translation.tr("Explore")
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
                            model: root.genres.slice(0, MusicStyle.dockMoodCount)
                            AbstractButton {
                                id: genreTile
                                required property var modelData
                                required property int index
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                hoverEnabled: true
                                Accessible.name: modelData.title
                                onClicked: MusicNav.go("mood", { id: modelData.title, title: modelData.title, sourceGenre: true })
                                HoverHandler { cursorShape: Qt.PointingHandCursor }
                                background: null
                                contentItem: ColumnLayout {
                                    spacing: MusicStyle.gapTiny
                                    MusicShapeIcon {
                                        Layout.alignment: Qt.AlignHCenter
                                        size: Math.min(64, MusicStyle.dockMoodShape)
                                        iconSize: MusicStyle.iconMedium
                                        shape: MusicStyle.moodShapes[genreTile.index % MusicStyle.moodShapes.length]
                                        symbol: MusicStore.moodIcon(genreTile.modelData.title)
                                        backgroundColor: [
                                            MusicStyle.colSecondaryContainer,
                                            MusicStyle.colTertiaryContainer,
                                            MusicStyle.colPrimaryContainer,
                                            MusicStyle.colSurfaceHighest
                                        ][genreTile.index % 4]
                                        iconColor: [
                                            MusicStyle.colOnSecondaryContainer,
                                            MusicStyle.colOnTertiaryContainer,
                                            MusicStyle.colOnPrimaryContainer,
                                            MusicStyle.colOnSurface
                                        ][genreTile.index % 4]
                                        scale: genreTile.hovered ? 1.06 : 1
                                        Behavior on scale {
                                            enabled: MusicStyle.animate
                                            NumberAnimation { duration: MusicStyle.motionFast.duration }
                                        }
                                    }
                                    MusicText {
                                        Layout.fillWidth: true
                                        text: genreTile.modelData.title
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

            // Card 3: Server stats
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.preferredHeight: MusicStyle.dockRow2Height
                radius: MusicStyle.bannerRadius
                color: MusicStyle.colPrimary
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: MusicStyle.gapLarge + MusicStyle.gapTiny
                    spacing: MusicStyle.gapTiny
                    MusicDockCaption {
                        Layout.fillWidth: true
                        text: MusicSources.name
                        tint: MusicStyle.colOnPrimary
                        opacity: 0.85
                    }
                    MusicText {
                        Layout.fillWidth: true
                        text: Translation.tr("%1 songs, %2 albums").arg(root.rawTracks.length).arg(root.albums.length)
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        color: MusicStyle.colOnPrimary
                        font.pixelSize: MusicStyle.textCardTitleLargeSize
                        font.weight: MusicStyle.textCardTitleWeight
                    }
                    Item { Layout.fillHeight: true }
                    MusicButton {
                        kind: "onpc"
                        symbol: "library_music"
                        size: MusicStyle.buttonHeightSmall
                        label: Translation.tr("Open library")
                        onClicked: MusicNav.go("library")
                    }
                }
            }
        }
    }

    // ── Continue listening (matching HomeDockPage againBlock) ───────────────
    Component {
        id: againBlock
        MusicDockHistory {
            title: Translation.tr("Continue listening")
            subtitle: Translation.tr("From any device connected to %1").arg(MusicSources.name)
            items: root.historyTracks
            narrow: root.narrow
            onItemActivated: (item, index) => root.playListAt(root.historyTracks, index, Translation.tr("Continue listening"))
        }
    }

    // ── Row 4: Large VERTICAL Favorite card + 8 Quick rows ──────────────────
    Component {
        id: row4Block
        MusicDockRow4 {
            narrow: root.narrow
            featureCaption: root.likedTracks.length > 0 ? Translation.tr("Favorite on server") : Translation.tr("Start here")
            feature: root.featuredLiked
            featureSubtitle: [root.featuredLiked?.artist, root.featuredLiked?.album].filter(Boolean).join(" · ")
            secondaryLabel: Translation.tr("Start radio")
            secondarySymbol: "radio"
            listTitle: Translation.tr("Quick picks")
            listSubtitle: Translation.tr("Each song starts an instant mix")
            tracks: root.quickTracks
            onFeatureActivated: {
                const idx = Math.max(0, root.rawTracks.findIndex(t => t.videoId === root.featuredLiked?.videoId));
                root.playListAt(root.rawTracks, idx, MusicSources.name);
            }
            onFeaturePlayed: {
                const idx = Math.max(0, root.rawTracks.findIndex(t => t.videoId === root.featuredLiked?.videoId));
                root.playListAt(root.rawTracks, idx, MusicSources.name);
            }
            onSecondaryActivated: root.playInstantMix(root.featuredLiked)
            onPlayAllActivated: {
                if (root.playableQuickTracks.length === 0) return;
                MusicPlayer.playCollection(root.playableQuickTracks, 0, Translation.tr("Quick picks"));
            }
            onTrackActivated: (item, index) => {
                if (root.canRemoteMutate && MusicSources.isTrackPlayable(item)) MusicPlayer.playRadio(item, Translation.tr("Quick picks"));
                else root.playListAt(root.quickTracks, index, Translation.tr("Quick picks"));
            }
        }
    }

    // ── Row 5: Recently added + Most played (matching HomeDockPage row5Block) ─
    Component {
        id: row5Block
        MusicDockRow5 {
            narrow: root.narrow
            leftCaption: Translation.tr("Recently added")
            leftTitle: Translation.tr("New on server")
            leftActionLabel: Translation.tr("See all")
            leftItems: root.albums.slice(0, root.narrow ? 2 : MusicStyle.dockReleasesCount)
            rightCaption: Translation.tr("Most played") + " · " + MusicSources.name
            rightTitle: Translation.tr("Your most played")
            rightItems: root.mostPlayed
            showPlayCount: true
            onLeftAction: MusicNav.go("library", { tab: "albums" })
            onLeftItemActivated: (item, index) => MusicNav.openAlbum(item.title, item.id)
            onRightItemActivated: (item, index) => root.playListAt(root.mostPlayed, index, Translation.tr("Most played"))
        }
    }

    // ── Playlists on server ─────────────────────────────────────────────────
    Component {
        id: playlistsBlock
        MusicShelf {
            topPadding: 0
            section: ({
                title: Translation.tr("Playlists on server"),
                items: root.playlists
            })
            subtitle: Translation.tr("Shared across every app connected to %1").arg(MusicSources.name)
            moreLabel: Translation.tr("See more")
            onMore: MusicNav.go("library", { tab: "playlists" })
        }
    }
}
