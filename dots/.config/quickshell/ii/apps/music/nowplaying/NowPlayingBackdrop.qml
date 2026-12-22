import QtQuick
import qs.music

// The cover filling the page behind the cover Now Playing, fading into `surface` from the
// middle down (Tocando agora — capa). Laid out in page coordinates: `offsetX/Y` is where this
// item sits on the page, so two pieces (behind the header, behind the player) meet seamlessly.
Item {
    id: root
    property string coverUrl: ""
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

    Image {
        x: root.coverX - root.offsetX
        y: -root.side * MusicStyle.npCoverArtY - root.offsetY
        width: root.side
        height: root.side
        source: root.coverUrl ? MusicStyle.thumb(root.coverUrl, MusicStyle.tasteHeroPhotoPx) : ""
        sourceSize.width: MusicStyle.tasteHeroPhotoPx
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: true
        opacity: status === Image.Ready ? 1 : 0
        Behavior on opacity {
            enabled: MusicStyle.animate
            NumberAnimation { duration: MusicStyle.npPaletteFade }
        }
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
