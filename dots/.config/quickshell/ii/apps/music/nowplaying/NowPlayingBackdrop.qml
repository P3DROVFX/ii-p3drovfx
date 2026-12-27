import QtQuick
import qs.music

// The cover filling the page behind the cover Now Playing, fading into `surface` from the
// middle down (Tocando agora — capa). Laid out in page coordinates: `offsetX/Y` is where this
// item sits on the page, so two pieces (behind the header, behind the player) meet seamlessly.
// Between two songs (`turn`) the next cover crosses the page over the last one.
Item {
    id: root
    property NowPlayingTurn turn: null
    property color surface: "black"
    property real pageWidth: width
    property real pageHeight: height
    property real offsetY: 0
    property real offsetX: 0
    clip: true

    readonly property real side: Math.max(pageWidth * MusicStyle.npCoverArtScale, pageHeight * MusicStyle.npCoverArtMinH)
    function tint(a: real): color { return Qt.rgba(root.surface.r, root.surface.g, root.surface.b, a); }

    // The prototype's crop sits the cover left of centre, for a landscape page. Once the page's
    // height sets the size (portrait, the phone layout) that crop would push the cover aside:
    // centre it there. Whichever crop reaches further left wins, so the switch has no jump.
    readonly property real coverX: Math.min(-root.side * MusicStyle.npCoverArtX, (root.pageWidth - root.side) / 2)
    readonly property real coverY: -root.side * MusicStyle.npCoverArtY

    component Art: Image {
        property NowPlayingSong song: null
        readonly property string url: root.turn ? (song?.coverUrl ?? "") : ""
        readonly property bool here: status === Image.Ready
        // It arrives late: it fades in, it does not appear.
        property real shown: here ? 1 : 0
        Behavior on shown {
            enabled: MusicStyle.animate && root.visible
            NumberAnimation { duration: MusicStyle.npPaletteFade }
        }
        // The square of the page the picture is cropped to.
        readonly property real aspect: implicitHeight > 0 ? implicitWidth / implicitHeight : 1
        readonly property real across: root.side * Math.max(1, aspect)
        readonly property real down: root.side * Math.max(1, 1 / aspect)
        readonly property vector4d place: Qt.vector4d(root.coverX - (across - root.side) / 2, root.coverY - (down - root.side) / 2, across, down)
        visible: false
        source: url ? MusicStyle.thumb(url, MusicStyle.tasteHeroPhotoPx) : ""
        sourceSize.width: MusicStyle.tasteHeroPhotoPx
        asynchronous: true
        cache: true
        mipmap: true
    }
    Art { id: one; song: root.turn?.one ?? null }
    Art { id: two; song: root.turn?.two ?? null }
    ShaderEffect {
        id: picture
        readonly property Art from: root.turn?.flipped ? two : one
        readonly property Art to: root.turn?.flipped ? one : two
        anchors.fill: parent
        property var first: from
        property var second: to
        property real front: !root.turn?.turning ? 0 : root.turn.paired ? root.turn.ease(-0.05, 1) : root.turn.ease(0, 1)
        property real way: root.turn?.direction ?? 1
        property real soft: root.turn?.paired ? 46 : root.pageWidth * 0.22
        property real drift: root.pageWidth * 0.09
        property real hasA: from.shown
        property real hasB: to.shown
        property vector2d size: Qt.vector2d(width, height)
        property vector2d at: Qt.vector2d(root.offsetX, root.offsetY)
        property vector2d page: Qt.vector2d(root.pageWidth, root.pageHeight)
        property vector4d artA: from.place
        property vector4d artB: to.place
        fragmentShader: Qt.resolvedUrl("shaders/coverTurn.frag.qsb")
    }
    Rectangle {
        x: -root.offsetX
        y: -root.offsetY
        width: root.pageWidth
        height: root.pageHeight
        gradient: Gradient {
            // A darker top band than the prototype: our header text sits on it, not glass.
            GradientStop { position: 0.0; color: root.tint(MusicStyle.npCoverTopShade) }
            GradientStop { position: 0.16; color: root.tint(0) }
            GradientStop { position: 0.34; color: root.tint(0) }
            GradientStop { position: 0.50; color: root.tint(0.55) }
            GradientStop { position: 0.64; color: root.tint(0.92) }
            GradientStop { position: 0.74; color: root.surface }
        }
    }
}
