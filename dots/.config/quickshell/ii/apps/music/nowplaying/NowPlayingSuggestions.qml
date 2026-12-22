import QtQuick
import qs.services
import qs.music

// Recommendations that carry on after the queue, for every Now Playing (NowPlayingMore shows them). They
// load by themselves when the end of the queue is on screen or its last song plays, and more
// follow when few are left, so playback and "next" never run out. Playing one keeps the others in
// place. The songs, the filters and the requests are MusicPlayer's.
Item {
    id: root
    property bool active: false      // the player is on screen
    property bool nearEnd: false     // the queue is showing its end

    readonly property string seed: MusicPlayer.current?.videoId || ""
    readonly property string sourceKind: MusicSources.sourceKindOf(root.seed)
    readonly property bool offline: root.sourceKind.startsWith("jf-") && Boolean(MusicSources.serverById(root.sourceKind)?.offline)
    readonly property bool paused: Boolean(MusicStore.sessionPrivate)
    readonly property bool tailComplete: !MusicPlayer.queueHasMore && MusicPlayer.windowTail.length === 0
    readonly property bool shown: root.seed.length > 0 && MusicPlayer.queue.count > 0 && root.tailComplete
    readonly property bool ours: MusicPlayer.queueRecQueueSerial === MusicPlayer.queueSerial
    readonly property bool loading: root.ours && MusicPlayer.queueRecLoading
    readonly property bool loaded: root.ours && MusicPlayer.queueRecLoaded
    readonly property bool failed: !root.paused && !root.offline && !root.loading && root.ours && MusicPlayer.queueRecError.length > 0
    readonly property bool canRefresh: root.loaded && !root.loading && !root.paused && !root.offline
    readonly property var items: {
        void MusicPlayer.queueVersion;
        return root.shown && !root.offline ? MusicPlayer.loadedRecommendations(MusicStyle.radioLimit * 2) : [];
    }
    // The same songs as rows that stay: only the ones used leave and only new ones are created.
    readonly property ListModel rows: ListModel {}
    readonly property var songs: {
        const map = ({});
        for (const item of MusicPlayer.queueRecRaw) map[String(item.videoId)] = item;
        return map;
    }
    onItemsChanged: {
        const ids = root.items.map(i => String(i.videoId));
        for (let i = root.rows.count - 1; i >= 0; i--)
            if (!ids.includes(root.rows.get(i).videoId)) root.rows.remove(i);
        for (let i = 0; i < ids.length; i++) {
            if (i < root.rows.count && root.rows.get(i).videoId === ids[i]) continue;
            let at = i + 1;
            while (at < root.rows.count && root.rows.get(at).videoId !== ids[i]) at++;
            if (at < root.rows.count) root.rows.move(at, i, 1);
            else root.rows.insert(i, { videoId: ids[i] });
        }
    }
    // Why there are no songs to show, in words.
    readonly property string note: root.paused ? Translation.tr("Suggestions paused in private mode")
        : root.offline ? Translation.tr("Server is offline · suggestions unavailable")
        : root.loading || (root.wanted && !root.loaded) ? Translation.tr("Loading suggestions")
        : root.failed ? MusicPlayer.queueRecError
        : !root.loaded || root.items.length > 0 ? ""
        : MusicPlayer.queueRecRaw.length > 0 ? Translation.tr("All suggestions are already in the queue")
        : Translation.tr("No suggestions available")

    readonly property bool visibleBlock: root.shown && (root.items.length > 0 || root.note.length > 0)

    readonly property bool wanted: root.active && root.shown && !root.paused && !root.offline
        && Boolean(MusicStore.sessionPrivacyReady)
        && (root.nearEnd || MusicPlayer.currentIndex === MusicPlayer.queue.count - 1)
    property int refillAt: 3         // asks for more with this many left
    readonly property bool runningOut: root.loaded && MusicPlayer.queueRecRaw.length > 0 && root.items.length <= root.refillAt
    // "All" and the filters, for the chips; none when there is nothing to choose from.
    readonly property var filters: root.shown && root.ours && !root.paused && !root.offline && MusicPlayer.queueRecFilters.length > 0
        ? [{ id: "", label: Translation.tr("Everything") }].concat(MusicPlayer.queueRecFilters) : []

    function load(force: bool): void {
        if (!force && (!root.wanted || (root.loaded && !root.runningOut))) return;
        MusicPlayer.fetchQueueRecommendations(force, root.seed, root.sourceKind !== "online", root.sourceKind, root.runningOut);
    }
    function play(index: int): void { MusicPlayer.playRecommendation(root.items, index); }

    // A queue that is still filling up looks finished for a moment.
    Timer {
        id: soon
        interval: 250
        onTriggered: root.load(false)
    }
    onWantedChanged: soon.restart()
    onLoadedChanged: soon.restart()
    onRunningOutChanged: soon.restart()
    // Another song may bring recommendations the last one did not.
    onSeedChanged: {
        if (!root.runningOut || root.loading) return;
        MusicPlayer.queueRecExhaustedTried = false;
        soon.restart();
    }
    onOfflineChanged: if (root.offline) MusicPlayer.cancelQueueRecommendationsRequest()
    Component.onCompleted: soon.restart()
}
