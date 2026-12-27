pragma ComponentBehavior: Bound
import QtQuick
import qs.music

// The relief page going from one song to the next (NowPlayingTurn), with the ink of both covers.
NowPlayingTurn {
    id: root
    first: ReliefSong { parent: root }
    second: ReliefSong { parent: root }

    // The ink of the new cover over the page, and the pair of colours of everything above it.
    // Few steps: every button follows them.
    readonly property real spread: root.turning ? (root.paired ? root.ease(-0.1, 0.92) : root.ease(-0.1, 1)) : 0
    readonly property real tone: Math.round(root.spread * 32) / 32
    readonly property color base: root.blend(root.from.base, root.to.base)
    readonly property color ink: root.blend(root.from.ink, root.to.ink)
    function blend(a: color, b: color): color {
        const t = root.tone;
        return t <= 0 ? a : Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, 1);
    }
}
