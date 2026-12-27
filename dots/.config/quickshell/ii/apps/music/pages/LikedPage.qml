pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music
import "SourceHelpers.js" as SH
import "ListLogic.js" as ListLogic
import "../MusicMixLogic.js" as MixLogic

// 08 Músicas curtidas (§9.9): automatic playlist, numbered, paged.
// With Mix ON, matches MixCurtidas prototype (full-width hero + Set rhythm + MixToolbar + MixTransitionRow).
MusicPage {
    id: root
    pager: query
    property string sort: initialView.sort || "order"
    property string filter: initialView.filter || ""
    readonly property bool arranged: !root.mixEnabled && (sort !== "order" || filter.trim().length > 0)
    viewExtras: ({ sort: sort, filter: filter })
    MusicLoadAll {
        id: loadAll
        query: query
        active: root.arranged || (root.mixEnabled && MusicSources.online && root.all.length < MusicMix.savedOrderSize(root.mixPlaylistId))
    }
    readonly property var sourceTracks: MusicSources.online ? [] : SH.normalizeTracks(MusicSources.tracks, MusicSources.current).filter(t => {
        const st = MusicStore.likeState(t);
        return st === "yes" || (st === "unknown" && t.liked);
    })
    readonly property var all: MusicSources.online ? query.items.filter(t => MusicStore.likeState(t) !== "no") : sourceTracks
    readonly property string mixPlaylistId: "LM"
    property bool mixWantedUnavailable: false
    readonly property bool mixEnabled: MusicMix.isMixEnabled(root.mixPlaylistId)
    readonly property var progress: root.mixPlaylistId.length > 0 ? MusicMix.analysis.progressOf(root.mixPlaylistId) : null
    readonly property bool isAnalyzing: {
        void MusicMix.analysis.progressVersion;
        return Boolean(root.progress && root.progress.active && root.progress.total > 0);
    }
    readonly property bool mixWideHero: root.width >= 900

    // On-demand single popover state
    property string popoverKind: ""       // "" | "bpm" | "transition"
    property Item popoverAnchor: null
    property var popoverTrack: null
    property var popoverFrom: null
    property var popoverTo: null
    property string popoverTrKey: ""

    property bool popoverOpen: false
    onPopoverKindChanged: root.popoverOpen = root.popoverKind.length > 0

    function openBpmPopover(trackItem, anchor) {
        root.popoverTrack = trackItem;
        root.popoverAnchor = anchor;
        root.popoverTrKey = "";
        root.popoverKind = "bpm";
        root.popoverOpen = true;
    }
    function openTransitionPopover(fromT, toT, anchor) {
        root.popoverFrom = fromT;
        root.popoverTo = toT;
        root.popoverAnchor = anchor;
        root.popoverTrKey = String(fromT?.videoId || "") + "->" + String(toT?.videoId || "");
        root.popoverKind = "transition";
        root.popoverOpen = true;
    }
    function closePopover() {
        root.popoverOpen = false;
        root.popoverTrKey = "";
    }
    function toggleMixState() {
        if (!root.mixEnabled && !MusicMix.available) {
            root.mixWantedUnavailable = true;
            MusicMix.notifyUnavailable();
            return;
        }
        root.beginSwitch();
        MusicMix.toggleMix(root.mixPlaylistId, root.playableTracks);
    }

    function mixerBecameReady() {
        root.mixWantedUnavailable = false;
        root.beginSwitch();
        MusicMix.setMixEnabled(root.mixPlaylistId, true, root.playableTracks);
    }

    onAllChanged: if (root.all.length > 0) MusicMix.ensurePlaylistLoaded(root.mixPlaylistId, root.all)
    Component.onCompleted: MusicMix.ensurePlaylistLoaded(root.mixPlaylistId, root.all)

    readonly property var tracks: {
        void MusicMix.stateVersion;
        if (arranged) return ListLogic.apply(all, sort, filter, t => MusicStats.playsOf(t.videoId));
        return root.mixEnabled ? MusicMix.orderedTracks(root.mixPlaylistId, all) : all;
    }
    readonly property var playableTracks: root.tracks.filter(t => MusicSources.isTrackPlayable(t))
    function playFromPlayableIndex(playIdx: int): void {
        if (playIdx < 0) return;
        if (root.mixEnabled)
            MusicPlayer.playMixedCollection(root.mixPlaylistId, root.playableTracks, playIdx, Translation.tr("Liked songs"), "liked", root.playContinuation());
        else
            MusicPlayer.playCollection(root.playableTracks, playIdx, Translation.tr("Liked songs"), "liked", "LM", root.playContinuation());
    }
    function playableIndexFor(trackIndex) {
        if (trackIndex < 0 || trackIndex >= root.tracks.length) return -1;
        if (!MusicSources.isTrackPlayable(root.tracks[trackIndex])) return -1;
        let rel = 0;
        for (let i = 0; i < trackIndex; i++) {
            if (MusicSources.isTrackPlayable(root.tracks[i])) rel++;
        }
        return rel;
    }
    readonly property string metaLine: {
        const parts = [Translation.tr("You")];
        if (root.all.length > 0) parts.push(MusicStyle.plural(root.all.length, "%1 song", "%1 songs"));
        const totalSec = Math.round(root.all.reduce((s, t) => s + (Number(t?.duration) || 0), 0));
        if (totalSec > 0) parts.push(MusicStyle.longDuration(totalSec));
        return parts.join(" · ");
    }

    MusicQuery {
        id: query
        params: MusicSources.online && MusicStore.signedIn ? { op: "page", section: "liked" } : null
    }
    function playContinuation() {
        return MusicSources.online && !root.arranged ? { query: query, filter: t => MusicStore.likeState(t) !== "no" } : null;
    }
    listRows: (!MusicSources.online || query.ok) ? root.tracks : []
    spacing: root.mixEnabled ? MusicStyle.mixGroupGap : MusicStyle.listRowGap

    delegate: Column {
        id: rowWrap
        readonly property var modelData: root.rowData[index] ?? ({})
        readonly property var nextTrack: (index + 1 < root.tracks.length) ? root.tracks[index + 1] : null
        readonly property var mixAnalysis: {
            void MusicMix.analysis.analysisVersion;
            return (root.mixEnabled && modelData?.videoId) ? MusicMix.analysis.analysisOf(modelData.videoId) : null;
        }
        readonly property string trKey: String(modelData?.videoId || "") + "->" + String(nextTrack?.videoId || "")
        required property int index
        width: root.width
        spacing: root.mixEnabled ? MusicStyle.mixGroupGap : 0
        z: root.dragFrom === rowWrap.index ? 2 : 0
        // Reordering: the held row follows the pointer and the others open its place.
        property real slide: root.dragFrom < 0 || root.dragFrom === rowWrap.index ? 0
            : rowWrap.index > root.dragFrom && rowWrap.index <= root.dragTo ? -MusicStyle.mixRowPitch
            : rowWrap.index < root.dragFrom && rowWrap.index >= root.dragTo ? MusicStyle.mixRowPitch : 0
        Behavior on slide {
            enabled: MusicStyle.animate && root.dragging
            NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic }
        }
        transform: Translate { y: root.rowShift + rowWrap.slide + (root.dragFrom === rowWrap.index ? root.dragY : 0) }

        MusicTrackRow {
            width: parent.width
            item: rowWrap.modelData
            itemIndex: rowWrap.index
            count: root.tracks.length
            numbered: true
            showCover: true
            showAlbum: true
            mixMode: root.mixEnabled
            showDragHandle: root.mixEnabled && !root.arranged && root.tracks.length > 1
            mixBpm: MixLogic.formatBpm(rowWrap.mixAnalysis?.bpm)
            mixCamelot: rowWrap.mixAnalysis?.camelot || ""
            badge: MusicStore.likeState(rowWrap.modelData) === "pending" ? Translation.tr("Removing") : ""
            onActivated: root.playFromPlayableIndex(root.playableIndexFor(rowWrap.index))
            onBpmClicked: (trackItem, anchor) => root.openBpmPopover(trackItem, anchor)
            held: root.dragFrom === rowWrap.index
            onReorderDragged: dy => root.dragRow(rowWrap.index, dy)
            onReorderDropped: root.dropRow()
            onMoveRequested: (fromIdx, toIdx) => MusicMix.moveTrack(root.mixPlaylistId, root.all, fromIdx, toIdx)
        }

        Loader {
            width: parent.width
            active: root.mixEnabled && rowWrap.nextTrack !== null
            visible: active
            height: active ? 40 : 0
            opacity: root.switchProgress
            sourceComponent: MixTransitionRow {
                playlistId: root.mixPlaylistId
                fromTrack: rowWrap.modelData
                toTrack: rowWrap.nextTrack
                activePopover: root.popoverKind === "transition" && root.popoverTrKey === rowWrap.trKey
                onClicked: anchor => {
                    if (root.popoverKind === "transition" && root.popoverTrKey === rowWrap.trKey)
                        root.closePopover();
                    else
                        root.openTransitionPopover(rowWrap.modelData, rowWrap.nextTrack, anchor);
                }
            }
        }
    }

    // On-demand single popover
    Loader {
        parent: root
        anchors.fill: parent
        z: 950
        active: root.popoverKind.length > 0
        sourceComponent: MixPopover {
            opened: root.popoverOpen
            anchorItem: root.popoverAnchor
            alignRight: root.popoverKind === "transition"
            alignCenter: root.popoverKind === "bpm"
            offsetX: -40
            bottomInset: root.bottomMargin
            cardWidth: root.popoverKind === "transition" ? 380 : 320
            cardRadius: root.popoverKind === "transition" ? 32 : 28
            cardPadding: 16
            onClosed: root.closePopover()
            onExited: root.popoverKind = ""

            Loader {
                width: parent.width
                active: root.popoverKind === "bpm"
                visible: active
                sourceComponent: MixBpmCard {
                    readonly property var meta: {
                        void MusicMix.analysis.analysisVersion;
                        return root.popoverTrack?.videoId ? MusicMix.analysis.analysisOf(root.popoverTrack.videoId) : null;
                    }
                    track: root.popoverTrack
                    bpm: Number(meta?.bpm || 120)
                    camelot: String(meta?.camelot || "")
                    onCloseRequested: root.closePopover()
                }
            }

            Loader {
                width: parent.width
                active: root.popoverKind === "transition"
                visible: active
                sourceComponent: MixTransitionPopover {
                    playlistId: root.mixPlaylistId
                    fromTrack: root.popoverFrom
                    toTrack: root.popoverTo
                    onCloseRequested: root.closePopover()
                }
            }
        }
    }

    header: Column {
        width: root.width
        opacity: root.switchProgress
        spacing: root.mixEnabled ? 14 : 0

        SourceStateBanner {
            width: parent.width
        }

        // ── MIX ON: Prototype full-width hero + Set rhythm card ──────────────
        GridLayout {
            visible: root.mixEnabled
            width: parent.width
            columns: root.mixWideHero ? 2 : 1
            columnSpacing: 16
            rowSpacing: 16

            ColumnLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 8
                Layout.alignment: Qt.AlignVCenter
                Layout.topMargin: root.playableTracks.length < 2 || !root.mixWideHero ? 24 : 0
                spacing: 0

                MusicText {
                    text: Translation.tr("LIKED · MIX ON")
                    font.pixelSize: 13
                    font.weight: 700
                    font.letterSpacing: 1.6
                    lineHeightMode: Text.FixedHeight
                    lineHeight: 18
                    color: MusicStyle.colPrimary
                }

                MixHeroTitle {
                    Layout.fillWidth: true
                    Layout.topMargin: 6
                    text: Translation.tr("Liked")
                    pixelSize: root.width >= 980 ? 96 : (root.width >= 600 ? 64 : 42)
                }

                MusicText {
                    Layout.fillWidth: true
                    Layout.topMargin: 14
                    text: root.metaLine
                    font.pixelSize: 17
                    font.weight: 500
                    color: MusicStyle.colSubtext
                }

                Flow {
                    Layout.fillWidth: true
                    Layout.topMargin: 22
                    spacing: 8

                    RippleButton {
                        visible: root.tracks.length > 0
                        enabled: root.playableTracks.length > 0
                        height: 52
                        implicitWidth: Math.max(163, playRow.implicitWidth + 44)
                        buttonRadius: 26
                        colBackground: MusicStyle.colPrimary
                        colBackgroundHover: MusicStyle.colPrimaryHover
                        colRipple: MusicStyle.colPrimaryActive
                        Accessible.name: Translation.tr("Play")
                        onClicked: root.playFromPlayableIndex(0)
                        contentItem: Item {
                            anchors.fill: parent
                            RowLayout {
                                id: playRow
                                anchors.centerIn: parent
                                spacing: 8
                                MusicIcon {
                                    symbol: "play_arrow"
                                    filled: true
                                    size: 24
                                    color: MusicStyle.colOnPrimary
                                }
                                MusicText {
                                    text: Translation.tr("Play")
                                    font.pixelSize: 16
                                    font.weight: 650
                                    color: MusicStyle.colOnPrimary
                                }
                            }
                        }
                    }

                    MixPlaylistPill {
                        checked: root.mixEnabled
                        onToggled: root.toggleMixState()
                    }

                    MusicIconButton {
                        visible: root.tracks.length > 1 && MusicStore.caps.shuffle
                        isEnabled: root.playableTracks.length > 1
                        kind: "tonal"
                        size: 52
                        iconPx: 24
                        symbol: "shuffle"
                        label: Translation.tr("Shuffle")
                        onClicked: MusicPlayer.playShuffled(root.playableTracks, Translation.tr("Liked songs"), "liked", "LM", root.playContinuation())
                    }

                    MusicIconButton {
                        id: likedMoreBtn
                        kind: "tonal"
                        size: 52
                        iconPx: 24
                        symbol: "more_vert"
                        label: Translation.tr("More options")
                        onClicked: MusicStore.openActions([[
                            { icon: "queue_music", label: Translation.tr("Add to queue"), run: () => MusicPlayer.enqueueMany(root.playableTracks, false) }
                        ]], likedMoreBtn)
                    }
                }
            }

            MixSetRhythm {
                visible: root.playableTracks.length >= 2   // One song has no rhythm to show.
                Layout.fillWidth: !root.mixWideHero
                Layout.preferredWidth: root.mixWideHero ? 410 : -1
                Layout.preferredHeight: root.mixWideHero ? 276 : 210
                Layout.alignment: Qt.AlignTop
                playlistId: root.mixPlaylistId
                tracks: root.tracks
                onTrackClicked: idx => root.positionViewAtIndex(idx, ListView.Beginning)
            }
        }

        // ── MIX OFF: existing LikedPage hero ─────────────────────────────────
        MusicHero {
            visible: !root.mixEnabled
            width: parent.width
            spec: MusicStyle.heroSpec.liked
            caption: MusicSources.online ? Translation.tr("Automatic playlist")
                : MusicSources.local ? Translation.tr("Saved in this app")
                : Translation.tr("Favorites on server")
            title: Translation.tr("Liked songs")
            meta: MusicSources.online
                ? Translation.tr("Everything you liked on this account. The total only appears when the service reports it.")
                : MusicSources.local
                ? Translation.tr("Songs from your local library that you liked.")
                : Translation.tr("Your favorites synced with %1.").arg(MusicSources.name)
            side: Item {
                implicitHeight: MusicStyle.heroSpec.liked.min
                MusicCover {
                    x: MusicStyle.gapHuge
                    size: MusicStyle.likedCollageBig
                    shape: "Cookie12Sided"
                    url: root.tracks[0]?.thumbnail || ""
                }
                MusicCover {
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    size: MusicStyle.likedCollageSmall
                    radius: MusicStyle.pill(MusicStyle.likedCollageSmall)
                    url: root.tracks[1]?.thumbnail || ""
                }
                MusicShapeIcon {
                    anchors.centerIn: parent
                    anchors.horizontalCenterOffset: MusicStyle.gapHuge
                    size: MusicStyle.likedCollageShape
                    shape: "Sunny"
                    symbol: "favorite"
                    backgroundColor: MusicStyle.colPrimaryContainer
                    iconColor: MusicStyle.colOnPrimaryContainer
                }
            }
            MusicButton {
                visible: root.tracks.length > 0
                isEnabled: root.playableTracks.length > 0
                kind: "filled"
                size: MusicStyle.heroActionSize
                symbol: "play_arrow"
                label: Translation.tr("Play")
                onClicked: root.playFromPlayableIndex(0)
            }
            MixPlaylistPill {
                visible: MusicMix.enabled && root.all.length > 1
                checked: root.mixEnabled
                onToggled: root.toggleMixState()
            }
            MusicIconButton {
                visible: root.tracks.length > 1 && MusicStore.caps.shuffle
                isEnabled: root.playableTracks.length > 1
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "shuffle"
                label: Translation.tr("Shuffle")
                onClicked: MusicPlayer.playShuffled(root.playableTracks, Translation.tr("Liked songs"), "liked", "LM", root.playContinuation())
            }
            MusicButton {
                visible: root.tracks.length > 0
                isEnabled: root.playableTracks.length > 0
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "queue_music"
                label: Translation.tr("Add to queue")
                onClicked: MusicPlayer.enqueueMany(root.playableTracks, false)
            }
        }

        MusicText {
            visible: MusicMix.enabled && !root.mixEnabled && root.all.length > 1
            width: parent.width
            text: Translation.tr("Turn Mix on so songs blend on the beat, without pauses.")
            wrapMode: Text.WordWrap
            color: MusicStyle.colSubtext
            font.pixelSize: 13
            font.weight: 450
            bottomPadding: MusicStyle.gapSmall
        }

        MixStatusBanners {
            id: mixBanners
            width: parent.width
            visible: root.mixEnabled || root.mixWantedUnavailable
            playlistId: root.mixPlaylistId
            tracks: root.playableTracks
            own: false
            mixWanted: root.mixEnabled || root.mixWantedUnavailable
            showDepsCard: !MusicMix.available && (root.mixEnabled || root.mixWantedUnavailable)
            showNeed2: root.mixEnabled && MusicMix.available && root.playableTracks.length < 2
            onMixerReady: root.mixerBecameReady()
        }

        MixToolbar {
            width: parent.width
            visible: root.mixEnabled && MusicMix.available && root.playableTracks.length >= 2 && !root.isAnalyzing && !mixBanners.analysisShown
            playlistId: root.mixPlaylistId
            playlistTitle: Translation.tr("Liked songs")
            tracks: root.playableTracks
            compact: root.width < 680
        }

        MusicListTools {
            width: parent.width
            visible: MusicMix.enabled && !root.mixEnabled && root.all.length > 1
            sort: root.sort
            filter: root.filter
            loadingAll: loadAll.working
            onSortPicked: id => root.sort = id
            onFilterPicked: text => root.filter = text
        }
        Item { width: 1; height: root.mixEnabled ? 4 : MusicStyle.gapSmall; visible: root.all.length > 1 }
        MusicEmptyState {
            width: parent.width
            visible: root.all.length > 0 && root.tracks.length === 0 && !loadAll.working
            kind: "empty"
            symbol: "search_off"
            title: Translation.tr("No song matches the filter")
        }
        MusicQueryState {
            width: parent.width
            visible: MusicSources.online
            query: query
            signInRequired: true
            emptySymbol: "favorite"
            emptyTitle: Translation.tr("No liked songs yet")
        }
        MusicEmptyState {
            width: parent.width
            visible: !MusicSources.online && !MusicSources.loading && root.all.length === 0
            kind: "empty"
            symbol: "favorite"
            title: Translation.tr("No liked songs yet")
        }
    }
    footer: MusicListFooter {
        width: root.width
        query: query
        endText: Translation.tr("End of your liked songs")
    }
}
