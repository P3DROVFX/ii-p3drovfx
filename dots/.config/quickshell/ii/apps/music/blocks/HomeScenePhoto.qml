import QtQuick
import Quickshell.Widgets
import qs.modules.common.functions
import qs.music

// Photo on the right of a band, melting into the band's colour on the left and at the foot.
ClippingRectangle {
    id: root
    property string url: ""
    property color base: MusicStyle.colPrimaryContainer
    color: "transparent"
    Image {
        id: photo
        anchors.right: parent.right
        width: Math.max(parent.width * MusicStyle.tasteHeroArtShare, Math.min(parent.width, MusicStyle.tasteHeroArtMin))
        height: parent.height
        source: MusicStyle.thumb(root.url, 1200)
        sourceSize.width: 1200
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        opacity: status === Image.Ready ? 1 : 0
        Behavior on opacity {
            enabled: MusicStyle.animate
            NumberAnimation { duration: MusicStyle.motion.duration }
        }
    }
    Rectangle {
        anchors.fill: photo
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: root.base }
            GradientStop { position: MusicStyle.tasteHeroFadeMid; color: ColorUtils.transparentize(root.base, 0.35) }
            GradientStop { position: 0.7; color: ColorUtils.transparentize(root.base, 1) }
        }
    }
    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: parent.height * MusicStyle.tasteHeroFootScrim
        gradient: Gradient {
            GradientStop { position: 0; color: ColorUtils.transparentize(root.base, 1) }
            GradientStop { position: 1; color: ColorUtils.transparentize(root.base, 0.15) }
        }
    }
}
