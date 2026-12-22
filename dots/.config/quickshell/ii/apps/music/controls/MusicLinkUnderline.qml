import QtQuick
import qs.music

// Lightweight animated underline for clickable artist, album, source, and playlist names.
// Expands horizontally from the left edge with color/opacity transitions, clamped to the
// actual text width, with no layout shift and no heavy offscreen effects.
Item {
    id: root

    property bool active: false
    property color color: MusicStyle.colPrimary
    property real activeOpacity: 1.0
    property real thickness: 1
    property real lineWidth: parent
        ? Math.min(parent.width, parent.contentWidth !== undefined ? parent.contentWidth : parent.width)
        : 0

    readonly property real targetScale: root.active ? 1 : 0
    readonly property real targetOpacity: root.active ? root.activeOpacity : 0

    width: Math.max(0, root.lineWidth)
    height: root.thickness
    enabled: false
    visible: root.active || opacity > 0.001

    opacity: root.targetOpacity
    Behavior on opacity {
        enabled: MusicStyle.animate
        NumberAnimation {
            duration: MusicStyle.motionFast.duration
            easing.type: MusicStyle.motionFast.type
            easing.bezierCurve: MusicStyle.motionFast.bezierCurve
        }
    }

    Rectangle {
        id: line
        anchors.fill: parent
        color: root.color
        transform: Scale {
            id: lineScale
            origin.x: 0
            origin.y: 0
            xScale: root.targetScale
            Behavior on xScale {
                enabled: MusicStyle.animate
                NumberAnimation {
                    duration: MusicStyle.motionFast.duration
                    easing.type: MusicStyle.motionFast.type
                    easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                }
            }
        }
        Behavior on color {
            enabled: MusicStyle.animate
            ColorAnimation {
                duration: MusicStyle.motionFast.duration
                easing.type: MusicStyle.motionFast.type
                easing.bezierCurve: MusicStyle.motionFast.bezierCurve
            }
        }
    }
}
