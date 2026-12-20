import QtQuick
import qs.modules.common.functions
import qs.music

// The track's cover filling a dock surface and fading into the surface colour (B, C):
// solid from the text side up to `solidAt`, half at `halfAt`, clear from `clearAt`.
Item {
    id: root
    property string url: ""
    property color base: MusicStyle.colFloatingPrimaryContainer
    property bool vertical: false   // true: fades upward from the bottom (B); false: from the left (C)
    property real solidAt: 0.34
    property real halfAt: 0.58
    property real clearAt: 0.82

    Image {
        anchors.fill: parent
        source: root.url ? MusicStyle.thumb(root.url, Math.max(root.width, root.height)) : ""
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: true
        sourceSize.width: Math.max(root.width, root.height)
        opacity: status === Image.Ready ? 1 : 0
        Behavior on opacity {
            enabled: MusicStyle.animate
            NumberAnimation { duration: MusicStyle.motion.duration }
        }
    }
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            orientation: root.vertical ? Gradient.Vertical : Gradient.Horizontal
            // Stops ascend in both cases; vertical runs top→bottom, so it starts clear.
            GradientStop { position: root.vertical ? 1 - root.clearAt : root.solidAt; color: root.vertical ? ColorUtils.transparentize(root.base, 1) : root.base }
            GradientStop { position: root.vertical ? 1 - root.halfAt : root.halfAt; color: ColorUtils.transparentize(root.base, 0.45) }
            GradientStop { position: root.vertical ? 1 - root.solidAt : root.clearAt; color: root.vertical ? root.base : ColorUtils.transparentize(root.base, 1) }
        }
    }
}
