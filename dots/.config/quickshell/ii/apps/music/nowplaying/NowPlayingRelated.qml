pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import qs.modules.common.widgets
import qs.services
import qs.music

// Related tab (§9.18): refreshes when the track changes and scrolls back to the top.
// Always picks backend by the playing track ID (local:... / jf-...:...), never MusicSources.current.
ListView {
    id: root
    // Optional colour scheme (MusicStyle names); the cover Now Playing passes its palette.
    property var scheme: null
    readonly property string videoId: MusicPlayer.current?.videoId || ""
    readonly property string playingSourceKind: MusicSources.sourceKindOf(videoId)
    readonly property bool isLocalTrack: playingSourceKind === "local"
    readonly property bool isServerTrack: playingSourceKind !== "online" && playingSourceKind !== "local"
    readonly property bool isSourceTrack: isLocalTrack || isServerTrack

    property int sourceSerial: 0
    property bool sourceLoading: false
    property string sourceError: ""
    property var sourceItems: []

    readonly property var currentItems: root.isSourceTrack ? root.sourceItems : (query.ok ? query.items : [])

    function loadSourceRelated(): void {
        const id = ++root.sourceSerial;
        root.sourceItems = [];
        root.sourceError = "";
        if (!root.isSourceTrack || !root.videoId) {
            root.sourceLoading = false;
            return;
        }
        root.sourceLoading = true;
        MusicSources.request({ op: "sourceRelated", videoId: root.videoId }, res => {
            if (id !== root.sourceSerial) return;
            root.sourceLoading = false;
            if (!res || !res.ok) {
                root.sourceError = String(res?.error || Translation.tr("Could not load related songs"));
                return;
            }
            const tracks = res.data?.tracks;
            root.sourceItems = tracks ? Array.from(tracks) : [];
            scrollHandler.stop();
            root.positionViewAtBeginning();
        });
    }

    onVideoIdChanged: {
        if (root.isSourceTrack) {
            loadSourceRelated();
        } else {
            root.sourceSerial++;
            root.sourceLoading = false;
            root.sourceError = "";
            root.sourceItems = [];
        }
    }
    Component.onCompleted: {
        if (root.isSourceTrack) loadSourceRelated();
    }

    clip: true
    spacing: MusicStyle.listRowGap
    boundsBehavior: MusicStyle.scrollBounce ? Flickable.DragOverBounds : Flickable.StopAtBounds
    reuseItems: true
    ScrollBar.vertical: ScrollBar {}
    TouchpadScrollHandler {
        id: scrollHandler
        flickable: root
        forceEnabled: true
        bounce: MusicStyle.scrollBounce
    }
    MusicQuery {
        id: query
        params: (!root.isSourceTrack && root.videoId) ? { op: "related", videoId: root.videoId, limit: MusicStyle.radioLimit } : null
        onItemsChanged: if (!root.isSourceTrack) {
            scrollHandler.stop();
            root.positionViewAtBeginning();
        }
    }
    model: root.currentItems
    delegate: MusicTrackRow {
        selectable: false
        scheme: root.scheme
        required property var modelData
        required property int index
        width: root.width
        item: modelData
        itemIndex: index
        count: root.currentItems.length
        showLike: false
        onActivated: MusicPlayer.playCollection(root.currentItems, index, Translation.tr("Related"))
    }
    header: Item {
        width: root.width
        implicitHeight: root.isSourceTrack ? sourceState.implicitHeight : onlineState.implicitHeight
        MusicQueryState {
            id: onlineState
            width: parent.width
            visible: !root.isSourceTrack
            query: query
            skeletonCount: 6
            emptySymbol: "explore"
            emptyTitle: Translation.tr("No related songs")
        }
        Item {
            id: sourceState
            width: parent.width
            visible: root.isSourceTrack
            implicitHeight: sourceSkeleton.visible ? sourceSkeleton.implicitHeight
                : sourceEmpty.visible ? sourceEmpty.implicitHeight : 0
            MusicSkeleton {
                id: sourceSkeleton
                width: parent.width
                visible: root.isSourceTrack && root.sourceLoading
                shown: visible
                variant: "rows"
                count: 6
            }
            MusicEmptyState {
                id: sourceEmpty
                width: parent.width
                visible: root.isSourceTrack && !root.sourceLoading && root.sourceItems.length === 0
                symbol: root.sourceError ? "error" : "explore"
                title: root.sourceError ? root.sourceError
                    : root.isLocalTrack ? Translation.tr("No songs from the same artist or album")
                    : Translation.tr("No similar items on the server")
                actionLabel: root.sourceError ? Translation.tr("Try again") : ""
                onAction: root.loadSourceRelated()
            }
        }
    }
}
