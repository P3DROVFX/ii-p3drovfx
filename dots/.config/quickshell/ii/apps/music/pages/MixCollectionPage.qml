pragma ComponentBehavior: Bound
import QtQuick
import qs.services
import qs.music
import "../MusicMixLogic.js" as MixLogic

// Source and YouTube collections, and the folders of the library, use the same ordered rows,
// drag targets and editor.
MusicPage {
    id: root
    property string title
    property bool own: false
    property bool sourceCollection: false
    property bool showRemove: false
    property bool removePending: false
    property var duplicates: ({})
    property real listWidth: width
    property var raw: []
    property var tracks: []
    property string sort: initialView.sort || "order"
    signal playFromIndex(int idx)
    signal removeRequested(var track)
    property bool album: false
    readonly property string collectionId: args.id || ""
    property string mixPlaylistId: !root.album ? (root.collectionId || "") : ""
    readonly property bool mixEnabled: root.mixPlaylistId.length > 0 && MusicMix.isMixEnabled(root.mixPlaylistId)
    readonly property var progress: root.mixPlaylistId.length > 0 ? MusicMix.analysis.progressOf(root.mixPlaylistId) : null
    readonly property bool isAnalyzing: {
        void MusicMix.analysis.progressVersion;
        return Boolean(root.progress && root.progress.active && root.progress.total > 0);
    }
    // On-demand single popover state (never created per row delegate)
    property string popoverKind: ""       // "" | "bpm" | "transition"
    property Item popoverAnchor: null
    property var popoverTrack: null
    property var popoverFrom: null
    property var popoverTo: null
    property string popoverTrKey: ""
    property bool mixWantedUnavailable: false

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
        root.mixWantedUnavailable = false;
        root.beginSwitch();
        MusicMix.toggleMix(root.mixPlaylistId, root.raw);
    }

    function mixerBecameReady() {
        root.mixWantedUnavailable = false;
        root.beginSwitch();
        MusicMix.setMixEnabled(root.mixPlaylistId, true, root.raw);
    }

    // Later: another folder changes both, and one would arrive with the songs of the other.
    function loadMix() {
        if (root.mixPlaylistId) MusicMix.ensurePlaylistLoaded(root.mixPlaylistId, root.raw);
    }
    onMixPlaylistIdChanged: Qt.callLater(root.loadMix)
    onRawChanged: if (root.raw.length > 0) Qt.callLater(root.loadMix)

    spacing: root.mixEnabled ? MusicStyle.mixGroupGap : MusicStyle.listRowGap

    delegate: root.mixRow
    readonly property Component mixRow: Column {
        id: rowWrap
        readonly property var modelData: root.rowData[index] ?? ({})
        readonly property var nextTrack: (index + 1 < root.raw.length) ? root.tracks[index + 1] : null
        readonly property var mixAnalysis: {
            void MusicMix.analysis.analysisVersion;
            return (root.mixEnabled && modelData?.videoId) ? MusicMix.analysis.analysisOf(modelData.videoId) : null;
        }
        readonly property string trKey: String(modelData?.videoId || "") + "->" + String(nextTrack?.videoId || "")
        required property int index
        width: root.listWidth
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
            showCover: !root.album
            showAlbum: !root.album
            mixMode: root.mixEnabled
            showDragHandle: root.mixEnabled && root.raw.length === root.tracks.length && root.raw.length > 1
            mixBpm: MixLogic.formatBpm(rowWrap.mixAnalysis?.bpm)
            mixCamelot: rowWrap.mixAnalysis?.camelot || ""
            badge: root.sourceCollection
                ? (rowWrap.modelData?.localCopy ? Translation.tr("Local") : String(rowWrap.modelData?.format || "").toUpperCase())
                : root.sort === "order" && root.duplicates[rowWrap.index] ? Translation.tr("Duplicated") : ""
            menuContext: root.own ? "playlistOwn" : "track"
            menuExtra: root.own ? { ownPlaylistId: root.collectionId, ownPlaylistTitle: root.title } : null
            onActivated: root.playFromIndex(rowWrap.index)
            onBpmClicked: (trackItem, anchor) => root.openBpmPopover(trackItem, anchor)
            held: root.dragFrom === rowWrap.index
            onReorderDragged: dy => root.dragRow(rowWrap.index, dy)
            onReorderDropped: root.dropRow()
            removable: root.showRemove
            removeEnabled: !root.removePending
            onRemoveRequested: root.removeRequested(rowWrap.modelData)
            onMoveRequested: (fromIdx, toIdx) => MusicMix.moveTrack(root.mixPlaylistId, root.raw, fromIdx, toIdx)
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

    // On-demand single popover (shared for BPM card and Transition choice card)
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
}
