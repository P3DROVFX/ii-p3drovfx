import QtQuick

// One song of the Now Playing. The page keeps two, the one playing and the one coming, and they
// take turns (NowPlayingTurn). `load(track, seen)`: `seen` when it is on screen already.
Item {
    id: root
    property var track: null
    property real ms: 0
    property real durationMs: 0
    readonly property string coverUrl: String(root.track?.coverUrl || root.track?.thumbnail || "")
    readonly property real ratio: root.durationMs > 0 ? Math.max(0, Math.min(1, root.ms / root.durationMs)) : 0
    function load(track: var, seen: bool): void {
        root.track = track;
        const ms = Number(track?.durationMs || Number(track?.duration || 0) * 1000) || 0;
        if (ms > 0) root.durationMs = ms;
    }
}
