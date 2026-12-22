import QtQuick
import QtQuick.Controls
import qs.music

// Genre tile (§9.7): 64 high, r23, l2, 16/650 text, no icon.
AbstractButton {
    id: root
    property string label: ""
    implicitHeight: MusicStyle.genreTileHeight
    hoverEnabled: true
    Accessible.name: label
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    background: Rectangle {
        radius: MusicStyle.trackGroupRadius
        color: root.down ? MusicStyle.colSurfaceHighest
            : root.hovered || root.visualFocus ? MusicStyle.colSurfaceHigh : MusicStyle.colLayer2
        Behavior on color {
            enabled: MusicStyle.animate
            ColorAnimation { duration: MusicStyle.motionFast.duration }
        }
        MusicFocusRing {
            active: root.visualFocus
            radiusValue: parent.radius
        }
    }
    contentItem: MusicText {
        leftPadding: MusicStyle.gapLarge
        rightPadding: MusicStyle.gapLarge
        verticalAlignment: Text.AlignVCenter
        text: root.label
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: root.hovered || root.visualFocus ? MusicStyle.colPrimary : MusicStyle.colOnSurface
        Behavior on color {
            enabled: MusicStyle.animate
            ColorAnimation { duration: MusicStyle.motionFast.duration }
        }
        font.pixelSize: MusicStyle.genreTileTextSize
        font.weight: MusicStyle.textSectionWeight
    }
}
