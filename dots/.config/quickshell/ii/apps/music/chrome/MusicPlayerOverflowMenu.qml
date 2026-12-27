pragma ComponentBehavior: Bound
import QtQuick
import qs.services
import qs.music

// Secondary actions helper shared by MusicPlayerBar, MusicPlayerBarCompact and MusicDock*.
// Opens the app's unified M3E MusicMenu via MusicStore.openActions so narrow/compact players
// stay uncluttered while preserving full playback, volume, queue and source controls.
QtObject {
    id: root

    property var track: MusicPlayer.current
    property bool showSource: true
    property bool showQueue: false
    property bool showExpand: true
    property bool showPrev: false
    property bool showNext: false
    property bool showLike: true
    property bool showModes: true
    property bool showVolume: true
    property bool showStop: true
    property bool showDownload: true

    signal expandRequested()

    readonly property string playingId: String(root.track?.videoId || root.track?.id || "")
    readonly property string playingSourceKind: root.playingId.length > 0
        ? MusicSources.sourceKindOf(root.playingId)
        : MusicSources.current
    readonly property bool sourceDiffers: root.playingId.length > 0
        && root.playingSourceKind !== MusicSources.current
    readonly property string playingSourceLabel: ("playingSourceLabel" in MusicNav && MusicNav.playingSourceLabel)
        ? String(MusicNav.playingSourceLabel)
        : ""
    readonly property bool canLike: !!root.track
        && root.playingSourceKind === MusicSources.current
        && MusicSources.canRemoteMutate(root.playingSourceKind)
        && (root.playingSourceKind !== "online" || !!MusicStore.caps?.like)
    readonly property bool canDownload: root.showDownload && MusicDownloads.canDownloadTrack(root.track)
    readonly property bool isLiked: root.track ? MusicStore.likeState(root.track) === "yes" : false
    readonly property bool shuffled: !!MusicPlayer.shuffled
    readonly property string repeatMode: MusicPlayer.repeatMode || "off"

    function openQueue(): void {
        MusicStore.openQueuePanel();
    }

    function openSource(): void {
        if (typeof MusicNav.openPlayingSource === "function")
            MusicNav.openPlayingSource(root.track);
    }

    function popupFrom(target: Item): void {
        const gNav = [];
        if (root.showSource && root.sourceDiffers && root.playingSourceLabel.length > 0) {
            gNav.push({
                icon: "open_in_new",
                label: Translation.tr("Open in %1").arg(root.playingSourceLabel),
                run: () => root.openSource()
            });
        }
        if (root.showQueue) {
            gNav.push({
                icon: "queue_music",
                label: Translation.tr("Open queue"),
                run: () => root.openQueue()
            });
        }
        if (root.showExpand) {
            gNav.push({
                icon: "open_in_full",
                label: Translation.tr("Open Now playing"),
                run: () => root.expandRequested()
            });
        }

        const gTrack = [];
        if (root.showPrev) {
            gTrack.push({
                icon: "skip_previous",
                label: Translation.tr("Previous"),
                disabled: !MusicPlayer.canPrevious,
                run: () => MusicPlayer.previous()
            });
        }
        if (root.showNext) {
            gTrack.push({
                icon: "skip_next",
                label: Translation.tr("Next"),
                disabled: !MusicPlayer.canNext,
                run: () => MusicPlayer.next()
            });
        }
        if (root.showLike && root.canLike) {
            gTrack.push({
                icon: root.isLiked ? "heart_minus" : "favorite",
                label: root.isLiked ? Translation.tr("Remove like") : Translation.tr("Like"),
                run: () => MusicStore.toggleLike(root.track)
            });
        }
        if (root.canDownload) {
            gTrack.push({
                icon: "download",
                label: Translation.tr("Download song"),
                badge: MusicDownloads.isDownloading ? Translation.tr("Queue") : "",
                run: () => MusicDownloads.requestDownload(root.track)
            });
        }
        if (MusicDownloads.isDownloading) {
            gTrack.push({
                icon: "cancel",
                label: Translation.tr("Cancel download"),
                danger: true,
                run: () => MusicDownloads.cancel()
            });
        }
        if (root.showModes) {
            gTrack.push({
                icon: "shuffle",
                label: root.shuffled
                    ? Translation.tr("Shuffle on · restore original order")
                    : Translation.tr("Shuffle queue"),
                disabled: MusicPlayer.queue.count <= 1,
                checked: root.shuffled,
                run: () => MusicPlayer.toggleShuffle()
            });
            gTrack.push({
                icon: root.repeatMode === "one" ? "repeat_one" : "repeat",
                label: root.repeatMode === "one" ? Translation.tr("Repeat: One song")
                    : root.repeatMode === "all" ? Translation.tr("Repeat: Queue")
                    : Translation.tr("Repeat: Off"),
                checked: root.repeatMode !== "off",
                run: () => MusicPlayer.cycleRepeat()
            });
        }

        const gAudio = [];
        if (root.showVolume) {
            gAudio.push({
                icon: MusicPlayer.muted ? "volume_up" : "volume_off",
                label: MusicPlayer.muted ? Translation.tr("Unmute") : Translation.tr("Mute"),
                shortcut: "M",
                run: () => MusicPlayer.toggleMute()
            });
            gAudio.push({
                icon: "volume_down",
                label: Translation.tr("Volume down"),
                run: () => MusicPlayer.adjustVolume(-0.1)
            });
            gAudio.push({
                icon: "volume_up",
                label: Translation.tr("Volume up"),
                run: () => MusicPlayer.adjustVolume(0.1)
            });
        }

        const gStop = [];
        if (root.showStop) {
            gStop.push({
                icon: "stop",
                label: Translation.tr("Stop"),
                run: () => MusicPlayer.clear()
            });
        }

        const groups = [gNav, gTrack, gAudio, gStop].filter(g => g.length > 0);
        if (groups.length > 0)
            MusicStore.openActions(groups, target || null);
    }
}
