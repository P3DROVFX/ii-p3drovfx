import QtQuick
import qs.music

// What one of the two songs shows on the page: its cover, its name. Between songs it leaves one
// side while the next one comes in from the other, and in a mix the two stand side by side at
// `pairX`, `pairY`. At both ends it is exactly at home, so nothing moves when they change places.
Item {
    id: root
    required property NowPlayingTurn turn
    required property NowPlayingSong song
    property real homeX: 0
    property real homeY: 0
    property real travel: 120          // px it comes from and goes to
    property real shrink: 0            // how much smaller it is out there
    // `travel` is as long as what moves: the two pass by like one strip, both in plain sight.
    // Shorter, they would be read through each other: one is gone when the other arrives.
    property bool strip: true
    // In a mix: 1 takes the place beside the other song, 0 changes in one quick pass.
    property real side: 1
    property real pairX: homeX
    property real pairY: homeY
    property real pairScale: 1
    property real sway: 0              // the song that takes over grows by this, the other shrinks
    readonly property bool coming: root.song !== root.turn.from
    readonly property bool live: root.turn.same(root.song.track, root.turn.np.cur)     // the one playing
    readonly property real beside: root.turn.paired ? root.side : 0

    readonly property real there: root.coming ? 1 - root.turn.ease(0.72, 0.96) : root.turn.ease(0.02, 0.26)
    readonly property real out: root.coming ? 1 - root.turn.step(0.04, 1) : root.turn.step(0, 0.9)
    readonly property real far: root.coming ? 1 - root.turn.ease(0.1, 0.34) : root.turn.ease(0.6, 0.8)
    readonly property int way: root.coming ? root.turn.direction : -root.turn.direction
    function mix(a: real, b: real, t: real): real { return a + (b - a) * t; }

    x: root.mix(root.homeX + root.way * root.travel * root.out,
        root.mix(root.homeX, root.pairX, root.there) + (root.coming ? 1 : -1) * Math.min(root.travel * 0.7, 320) * root.far, root.beside)
    y: root.mix(root.homeY, root.mix(root.homeY, root.pairY, root.there), root.beside)
    scale: root.mix(1 - root.shrink * root.out,
        root.mix(1, root.pairScale * (1 + root.sway * (root.coming ? 1 : -1) * (root.turn.ease(0.25, 0.75) - 0.5) * 2), root.there), root.beside)
    opacity: !root.turn.turning ? (root.coming ? 0 : 1)
        : root.mix(root.strip ? (root.coming ? root.turn.step(0.12, 0.72) : 1 - root.turn.step(0.22, 0.84))
            : (root.coming ? root.turn.step(0.22, 0.8) : 1 - root.turn.step(0.06, 0.54)), 1 - root.far, root.beside)
    visible: opacity > 0
    enabled: !root.turn.turning
    z: root.coming ? 1 : 0
}
