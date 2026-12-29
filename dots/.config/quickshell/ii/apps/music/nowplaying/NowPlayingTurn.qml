pragma ComponentBehavior: Bound
import QtQuick
import qs.services
import qs.music
import "../MusicQueueLogic.js" as QueueLogic

// The Now Playing going from one song to the next. `p` runs from 0 (only `from`) to 1 (only
// `to`); the page places the covers and the titles by it, and then the two songs change places
// without anything moving. In a mix it follows the engine, with both songs side by side in the
// middle (`paired`); any other change of song is one quick pass.
Item {
    id: root
    required property var np
    required property bool shown
    required property NowPlayingSong first
    required property NowPlayingSong second
    property bool flipped: false
    readonly property NowPlayingSong from: flipped ? second : first
    readonly property NowPlayingSong to: flipped ? first : second
    readonly property NowPlayingSong one: first            // the same two, always in this order
    readonly property NowPlayingSong two: second
    property real p: 0
    property bool turning: false
    property bool paired: false
    property int direction: 1              // -1: back to a previous song, all of it mirrored
    property real aim: 1
    property int lastIndex: -1
    readonly property int quick: 1100      // ms
    readonly property int least: 2600      // ms, the fastest a whole mix goes by
    readonly property bool mixing: MusicMix.playback.active && MusicMix.playback.inTransition
    signal ticked()
    signal arrived()

    function curve(at: real, start: real, end: real): real {
        const x = Math.max(0, Math.min(1, (at - start) / (end - start)));
        return x * x * x * (x * (x * 6 - 15) + 10);
    }
    function ease(start: real, end: real): real { return root.curve(root.p, start, end); }

    // What has room for one song only (a line of text beside a list) changes in one quick pass
    // in a mix too, around its middle: half faded for the length of a mix would be no text at all.
    property real quickPass: 0
    readonly property real pass: root.paired ? root.quickPass : root.p
    function step(start: real, end: real): real { return root.curve(root.pass, start, end); }
    // The song that gives the page its colours.
    readonly property NowPlayingSong lead: root.turning && root.pass > (root.paired ? 0 : -1) ? root.to : root.from

    // ── Where each song is ──────────────────────────────────────────────────
    // The one playing follows the player; the one that leaves stays where it stopped, and the
    // one a mix brings in runs with the transition.
    property real playedMs: MusicPlayer.positionMs
    readonly property bool toPlays: root.turning && !root.same(root.from.track, root.np.cur) && root.same(root.to.track, root.np.cur)
    function place(): void {
        const live = root.toPlays ? root.to : root.from;
        if (!root.turning || root.toPlays || root.same(root.from.track, root.np.cur)) {
            live.ms = root.playedMs;
            live.durationMs = MusicPlayer.durationMs;
        }
        if (root.turning && !root.toPlays) {
            // The engine lets go a moment before the song changes: it stays where it was.
            if (root.mixing) root.to.ms = MusicMix.playback.incomingPositionMs;
        }
    }
    onPlayedMsChanged: root.place()
    onToPlaysChanged: root.place()
    Connections {
        target: MusicPlayer
        function onDurationMsChanged() { root.place(); }
    }
    // One bar for both songs: its marker travels from one place to the other.
    readonly property real ratio: {
        if (!root.turning) return root.from.ratio;
        const t = root.paired ? root.ease(0.74, 1) : root.ease(0, 0.9);
        return root.from.ratio + (root.to.ratio - root.from.ratio) * t;
    }

    function same(a: var, b: var): bool {
        if (!a || !b) return !a && !b;
        return a.uid && b.uid ? a.uid === b.uid : String(a.videoId || "") === String(b.videoId || "");
    }
    function row(videoId: string): var {
        if (!videoId) return null;
        const q = MusicPlayer.queue;
        // Forward from the current one: the same song may be in the queue twice.
        for (let n = 1; n <= q.count; n++) {
            const track = q.get((MusicPlayer.currentIndex + n + q.count) % q.count);
            if (track && track.videoId === videoId) return QueueLogic.copyRow(track);
        }
        return null;
    }
    function begin(track: var, paired: bool): void {
        root.to.load(track, false);
        root.to.ms = 0;
        root.quickPass = 0;
        root.direction = !paired && MusicPlayer.currentIndex >= 0 && MusicPlayer.currentIndex < root.lastIndex ? -1 : 1;
        root.paired = paired;
        root.p = 0;
        root.aim = paired ? 0 : 1;
        root.turning = true;
    }
    function settle(): void {
        const done = root.p >= 0.5;
        root.turning = false;
        if (done) root.flipped = !root.flipped;
        root.p = 0;
        root.quickPass = 0;
        root.paired = false;
        root.place();
        root.arrived();
        root.sync();
    }
    // Where the page should be going, from what plays and what the engine mixes.
    function sync(): void {
        const cur = root.np.cur;
        if (!root.turning) {
            if (cur && root.from.track && !root.same(root.from.track, cur)) {
                if (!root.shown || !MusicStyle.animate) root.from.load(cur, false);
                else root.begin(cur, false);
            } else {
                root.from.load(cur, root.from.track !== null);
                const next = root.mixing ? root.row(MusicMix.playback.activeToId) : null;
                if (next && root.shown) root.begin(next, true);
                else if (root.shown && root.np.nextTrack) root.to.load(root.np.nextTrack, false);
            }
            if (!root.turning || !root.paired) root.lastIndex = MusicPlayer.currentIndex;
            if (!root.turning) return;
        }
        if (root.same(root.to.track, cur)) {
            root.to.load(cur, true);
            root.aim = 1;
        } else if (root.paired && root.mixing && root.same(root.from.track, cur)) {
            root.aim = Math.max(0, Math.min(1, MusicMix.playback.transitionProgress));
        } else if (root.same(root.from.track, cur)) {
            // The engine lets go a moment before the song changes.
            if (root.aim > 0.5) letGo.start();
            else root.aim = 0;
        } else if (root.p < 0.4) {
            root.to.load(cur, false);
            root.aim = 1;
        } else {
            root.aim = 1;              // finish this one, then go to the third song
        }
        if (root.aim === 1 || root.mixing) letGo.stop();
    }
    Timer {
        id: letGo
        interval: 1500
        onTriggered: if (root.turning && !root.mixing && root.same(root.from.track, root.np.cur)) root.aim = 0
    }
    // Opened or hidden: nobody follows it, so straight to where it should be.
    function jump(): void {
        root.turning = false;
        root.p = 0;
        root.from.load(root.np.cur, false);
        root.sync();
        if (root.turning) root.p = root.aim;
        root.quickPass = root.p >= 0.5 ? 1 : 0;
        root.place();
        root.ticked();
    }
    Component.onCompleted: {
        root.lastIndex = MusicPlayer.currentIndex;
        root.jump();
    }
    onShownChanged: root.jump()
    Connections {
        target: root.np
        function onCurChanged() { root.sync(); }
        function onNextTrackChanged() { root.sync(); }
    }
    Connections {
        target: MusicMix.playback
        function onInTransitionChanged() { root.sync(); }
        function onActiveToIdChanged() { root.sync(); }
        function onTransitionProgressChanged() { if (root.turning && root.paired) root.sync(); }
    }

    property bool driven: false            // the page calls advance() with its own drawing
    property real last: 0
    onTurningChanged: root.last = Date.now()
    function advance(): void {
        const now = Date.now(), dt = Math.min(100, now - root.last);
        root.last = now;
        if (!MusicStyle.animate) root.p = root.aim;
        const most = dt / (root.paired ? root.least : root.quick), away = root.aim - root.p;
        // The engine tells its place a few times a second: glide there instead of stepping.
        const step = root.paired && root.aim < 1 ? away * (1 - Math.exp(-dt / 160)) : away;
        root.p = Math.max(0, Math.min(1, root.p + Math.max(-most, Math.min(most, step))));
        if (root.paired) root.quickPass = Math.max(0, Math.min(1, root.quickPass + (root.p >= 0.5 ? dt : -dt) / 900));
        if ((root.aim === 1 && root.p >= 0.9999) || (root.aim === 0 && root.p <= 0.0001 && !root.mixing)) root.settle();
    }
    Timer {
        interval: 16
        repeat: true
        running: root.turning && root.shown && !root.driven
        onTriggered: {
            root.advance();
            root.ticked();
        }
    }
}
