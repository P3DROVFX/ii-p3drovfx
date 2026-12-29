pragma ComponentBehavior: Bound
import QtQuick
import qs.music

// The curtain: the cover cut into bars hanging from the top, one for each stretch of the
// song. Played bars are in colour, the ones to come are grey, and the one playing is a solid
// longer bar with the time. While the song plays the bars are its spectrum, one group of
// frequencies each (`bands`, from MusicSpectrum). Drag along them to seek.
Item {
    id: root
    property real ratio: 0
    property NowPlayingTurn turn: null
    // Where the next song is mixed in, 0…1; -1 when it is not.
    property real mixStart: -1
    property real mixEnd: -1
    property string timeText: ""
    property string totalText: ""
    property var bands: []
    property bool listening: false     // follow `bands`; otherwise the bars rest
    property bool dragging: false
    signal scrubbed(real ratio)
    signal released()
    signal canceled()

    readonly property int gap: width < 700 ? 5 : 8
    readonly property int count: Math.max(5, Math.min(26, Math.round(width / 80)))
    readonly property real wide: width < 1000 ? Math.min(96, width * 0.2) : 104
    readonly property real slim: Math.max(6, (width - wide - gap * (count - 1)) / (count - 1))
    readonly property int current: Math.max(0, Math.min(count - 1, Math.floor(ratio * count)))

    // Bar lengths at rest, as shares of the height; repeated when there are more bars.
    readonly property var lengths: [0.65, 0.75, 0.70, 0.889, 0.971, 0.929, 0.796, 0.718, 0.864, 0.768, 0.95, 0.85, 0.736, 0.893, 0.786, 0.679]
    readonly property real longest: 0.975
    // The shortest bar still shows its slice of the cover and holds the total time.
    readonly property real shortest: Math.max(0.3, Math.min(0.8, 132 / Math.max(1, height)))

    // 0 at rest, 1 following the sound.
    property real live: root.listening ? 1 : 0
    Behavior on live { NumberAnimation { duration: 450; easing.type: Easing.InOutCubic } }
    // Each bar takes its equal share of the bands, from low at the left to high at the right.
    readonly property var levels: {
        const n = root.bands.length, out = [];
        for (let i = 0; i < root.count; i++) {
            const from = i * n / root.count, to = (i + 1) * n / root.count;
            let sum = 0;
            for (let b = Math.floor(from); b < to; b++)
                sum += (root.bands[b] || 0) * (Math.min(to, b + 1) - Math.max(from, b));
            out.push(n > 0 ? Math.min(1, sum / (to - from)) : 0);
        }
        return out;
    }

    // The covers of the two songs. Each fills the curtain, a little above its middle.
    readonly property real side: Math.max(width, height * 1.786)
    component Art: Image {
        property NowPlayingSong song: null
        readonly property string url: song?.coverUrl ?? ""
        readonly property bool here: status === Image.Ready || (status === Image.Loading && implicitWidth > 0)
        property real shown: here ? 1 : 0
        Behavior on shown { enabled: MusicStyle.animate; NumberAnimation { duration: 300 } }
        readonly property real aspect: implicitHeight > 0 ? implicitWidth / implicitHeight : 1
        readonly property real artW: root.side * Math.max(1, aspect)
        readonly property real artH: root.side * Math.max(1, 1 / aspect)
        readonly property real artX: (root.width - artW) / 2
        readonly property real artY: (root.height - artH) * 0.41
        visible: false
        source: url ? MusicStyle.thumb(url, 1200) : ""
        asynchronous: true
        retainWhileLoading: true
        mipmap: true
    }
    Art { id: one; song: root.turn?.one ?? null }
    Art { id: two; song: root.turn?.two ?? null }
    readonly property Art cover: root.turn?.flipped ? two : one
    readonly property Art nextCover: root.turn?.flipped ? one : two
    // The next cover comes down the bars one after the other, from the side it comes from.
    function fallOf(at: real): real {
        const t = root.turn;
        if (!t || !t.turning) return 0;
        const late = (t.direction > 0 ? 1 - at : at) * (t.paired ? 0.74 : 0.5);
        return t.paired ? t.ease(late, late + 0.26) : t.ease(late, late + 0.5);
    }

    Repeater {
        model: root.count
        ShaderEffect {
            id: bar
            required property int index
            readonly property bool isCurrent: index === root.current
            readonly property real level: root.levels[index] ?? 0
            readonly property real rest: root.lengths[index % root.lengths.length]
            readonly property real played: root.shortest + (root.longest - root.shortest) * level
            // The current bar moves too, but little: its time has to stay readable.
            readonly property real hanging: rest + (played - rest) * root.live
            readonly property real marking: 0.993 - 0.1 * (1 - level) * root.live
            x: index <= root.current ? index * (root.slim + root.gap)
                : (index - 1) * (root.slim + root.gap) + root.wide + root.gap
            width: isCurrent ? root.wide : root.slim
            height: root.height
            fragmentShader: Qt.resolvedUrl("shaders/curtainBar.frag.qsb")

            property var source: root.cover
            property var next: root.nextCover
            readonly property real centre: (x + width / 2) / Math.max(1, root.width)
            property real fall: root.fallOf(Math.max(0, Math.min(1, centre)))
            property real hasNext: root.nextCover.shown
            property vector2d size: Qt.vector2d(width, height)
            property real len: root.height * (hanging + (marking - hanging) * solid)
            property real radius: isCurrent ? 40 : width / 2
            property real faded: index > root.current ? 1 : 0
            property real solid: isCurrent ? 1 : 0
            property real hasArt: root.cover.shown
            property real px: 1 / (Screen.devicePixelRatio || 1)
            function crop(a: Art): vector4d { return Qt.vector4d((x - a.artX) / a.artW, -a.artY / a.artH, width / a.artW, height / a.artH); }
            property vector4d art: crop(root.cover)
            property vector4d nextArt: crop(root.nextCover)
            property color tint: MusicStyle.colSecondaryContainer
            property color accent: MusicStyle.colPrimary

            Behavior on x { enabled: MusicStyle.animate; NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
            Behavior on width { enabled: MusicStyle.animate; NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
            Behavior on faded { enabled: MusicStyle.animate; NumberAnimation { duration: 260 } }
            Behavior on solid { enabled: MusicStyle.animate; NumberAnimation { duration: 200 } }

            // The mix hangs below its bars.
            Rectangle {
                readonly property bool on: root.mixStart >= 0 && (bar.index + 1) / root.count > root.mixStart && bar.index / root.count < root.mixEnd
                x: (parent.width - width) / 2
                y: bar.len + 7
                width: Math.max(4, parent.width * 0.55)
                height: 6
                radius: 3
                color: MusicStyle.colTertiary
                opacity: on ? 1 : 0
                visible: opacity > 0
                Behavior on opacity { enabled: MusicStyle.animate; NumberAnimation { duration: 260 } }
            }
            MusicText {
                visible: opacity > 0
                opacity: bar.solid
                x: (bar.width - width) / 2
                y: bar.len - 34 - height
                text: bar.isCurrent ? root.timeText : ""
                axes: MusicStyle.axesTable[6]
                color: MusicStyle.colOnPrimary
                font.pixelSize: text.length > 5 ? 20 : text.length > 4 ? 26 : 30
                font.features: MusicStyle.tabular
            }
            MusicText {
                visible: bar.index === root.count - 1 && !bar.isCurrent
                x: (bar.width - width) / 2
                // Still while the bar moves: it waits where the shortest bar ends.
                y: root.height * (bar.rest + (root.shortest - bar.rest) * root.live) - 28 - height
                text: root.totalText
                color: MusicStyle.colOnSecondaryContainer
                font.pixelSize: text.length > 5 ? 13 : 16
                font.weight: Font.ExtraBold
                font.features: MusicStyle.tabular
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        preventStealing: true
        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.PointingHandCursor
        function at(mouse): real { return Math.max(0, Math.min(1, mouse.x / width)); }
        onPressed: mouse => root.scrubbed(at(mouse))
        onPositionChanged: mouse => { if (pressed) root.scrubbed(at(mouse)); }
        onReleased: root.released()
        onCanceled: root.canceled()
    }
}
