import QtQuick
import qs.music

// The playing position between the player's ticks (it reports twice a second), so the big
// seek surfaces glide instead of stepping. Runs only while `active` and playing.
Item {
    id: root
    property bool active: true
    property real source: MusicPlayer.positionMs       // what it follows, and where that ends (0: unknown)
    property real limit: MusicPlayer.durationMs
    property real ms: 0
    property real base: 0
    property double stamp: 0
    visible: false

    function hardSync(): void {
        const pos = Math.max(0, Number(root.source) || 0);
        root.base = pos;
        root.stamp = Date.now();
        root.ms = pos;
    }

    function sync(): void {
        const pos = Math.max(0, Number(root.source) || 0);
        root.base = pos;
        root.stamp = Date.now();
        // A tick a little behind what is shown is the clock's own drift, not a seek.
        const behind = root.ms - root.base;
        if (!MusicPlayer.isPlaying || behind < 0 || behind > 700) root.ms = root.base;
    }

    Component.onCompleted: root.hardSync()
    onActiveChanged: if (root.active) root.hardSync()
    onSourceChanged: root.sync()
    Connections {
        target: MusicPlayer
        function onIsPlayingChanged() { root.sync(); }
        function onCurrentChanged() { root.hardSync(); }
        function onSeekRequested() { root.hardSync(); }
    }
    Timer {
        interval: 50
        repeat: true
        running: root.active && MusicPlayer.isPlaying && MusicPlayer.windowVisible
        onTriggered: {
            // No report for a while (buffering, a dead worker): stop rather than run ahead.
            const rate = MusicMix.playback.active ? Math.max(0.5, MusicMix.playback.playbackRate) : Math.max(0.5, MusicPlayer.speed);
            const elapsed = Math.min(1500, Math.max(0, Date.now() - root.stamp)) * rate;
            const rawNext = root.base + elapsed;
            const next = root.limit > 0 ? Math.min(root.limit, rawNext) : rawNext;
            if (next > root.ms) root.ms = next;
        }
    }
}
