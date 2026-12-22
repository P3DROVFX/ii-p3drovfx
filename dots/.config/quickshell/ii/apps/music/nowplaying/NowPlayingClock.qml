import QtQuick
import qs.music

// The playing position between the player's ticks (it reports twice a second), so the big
// seek surfaces glide instead of stepping. Runs only while `active` and playing.
Item {
    id: root
    property bool active: true
    property real ms: MusicPlayer.positionMs
    property real base: 0
    property real stamp: 0
    visible: false

    function sync(): void {
        root.base = MusicPlayer.positionMs;
        root.stamp = Date.now();
        // A tick a little behind what is shown is the clock's own drift, not a seek.
        const behind = root.ms - root.base;
        if (!MusicPlayer.isPlaying || behind < 0 || behind > 700) root.ms = root.base;
    }
    Component.onCompleted: root.sync()
    onActiveChanged: root.sync()
    Connections {
        target: MusicPlayer
        function onPositionMsChanged() { root.sync(); }
        function onIsPlayingChanged() { root.sync(); }
        function onSeekRequested() { root.ms = MusicPlayer.positionMs; root.sync(); }
    }
    Timer {
        interval: 50
        repeat: true
        running: root.active && MusicPlayer.isPlaying && MusicPlayer.windowVisible
        onTriggered: {
            // No report for a while (buffering, a dead worker): stop rather than run ahead.
            const next = Math.min(MusicPlayer.durationMs, root.base + Math.min(1500, Date.now() - root.stamp));
            if (next > root.ms) root.ms = next;
        }
    }
}
