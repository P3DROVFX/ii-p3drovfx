import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell.Widgets
import qs.modules.common.widgets
import qs.music

// Mood/genre tile (§7.3): 84 high, colour cycles sc/tc/pc/hst by index, 10% ornament.
AbstractButton {
    id: root
    property string label: ""
    property string symbol: "category"
    property int colorIndex: 0

    readonly property var palette: [
        [MusicStyle.colSecondaryContainer, MusicStyle.colOnSecondaryContainer, MusicStyle.colSecondaryContainerHover],
        [MusicStyle.colTertiaryContainer, MusicStyle.colOnTertiaryContainer, MusicStyle.colTertiaryContainerHover],
        [MusicStyle.colPrimaryContainer, MusicStyle.colOnPrimaryContainer, MusicStyle.colPrimaryContainerHover],
        [MusicStyle.colSurfaceHighest, MusicStyle.colOnSurface, MusicStyle.colSurfaceHighestHover]
    ][colorIndex % 4]

    implicitHeight: MusicStyle.moodTileHeight
    leftPadding: MusicStyle.moodTilePadX
    rightPadding: MusicStyle.moodTilePadX
    hoverEnabled: true
    Accessible.name: label
    HoverHandler { cursorShape: Qt.PointingHandCursor }

    // Rounded clip for the ornament (a Rectangle's clip is square); focus ring outside it.
    background: Item {
        ClippingRectangle {
        id: surface
        anchors.fill: parent
        radius: MusicStyle.cardCoverRadius
        color: root.hovered || root.visualFocus ? root.palette[2] : root.palette[0]
        Behavior on color {
            enabled: MusicStyle.animate
            ColorAnimation { duration: MusicStyle.motionFast.duration }
        }
        MaterialShape {
            id: ornament
            x: parent.width - width - MusicStyle.moodOrnamentRight
            y: MusicStyle.moodOrnamentTop
            implicitSize: MusicStyle.moodOrnament
            shape: ornament.getShape(MusicStyle.moodShapes[root.colorIndex % MusicStyle.moodShapes.length])
            color: root.palette[1]
            opacity: root.hovered || root.visualFocus ? Math.min(1, MusicStyle.ornamentOpacity * 1.4) : MusicStyle.ornamentOpacity
            scale: root.down ? 0.96 : (root.hovered || root.visualFocus ? 1.06 : 1)
            Behavior on opacity {
                enabled: MusicStyle.animate
                NumberAnimation { duration: MusicStyle.motionFast.duration }
            }
            Behavior on scale {
                enabled: MusicStyle.animate
                NumberAnimation {
                    duration: MusicStyle.motion.duration
                    easing.type: MusicStyle.motion.type
                    easing.bezierCurve: MusicStyle.motion.bezierCurve
                }
            }
        }
        }
        MusicFocusRing {
            active: root.visualFocus
            radiusValue: surface.radius
        }
    }

    contentItem: RowLayout {
        spacing: MusicStyle.moodTileGap
        MusicIcon {
            symbol: root.symbol
            size: MusicStyle.iconLarge
            color: root.palette[1]
        }
        MusicText {
            Layout.fillWidth: true
            text: root.label
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: root.palette[1]
            font.pixelSize: MusicStyle.moodTileTextSize
            font.weight: MusicStyle.textSectionWeight
        }
    }
}
