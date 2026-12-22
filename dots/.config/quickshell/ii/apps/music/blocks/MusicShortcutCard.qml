import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell.Widgets
import qs.modules.common.widgets
import qs.music

// Shortcut card (Explorar, Biblioteca): 150 high, r32, pad 18, 48 shape (content at 16%),
// title 20/24 700 + sub 13, 10% ornament at right -40 / bottom -50.
AbstractButton {
    id: root
    property string title: ""
    property string subtitle: ""
    property string symbol: ""
    property string shape: "Sunny"
    property color fill: MusicStyle.colSecondaryContainer
    property color foreground: MusicStyle.colOnSecondaryContainer

    implicitHeight: MusicStyle.shortcutHeight
    padding: MusicStyle.shortcutPad
    hoverEnabled: true
    Accessible.name: title
    HoverHandler { cursorShape: Qt.PointingHandCursor }

    // Rounded clip (a plain Rectangle's clip is its square box): the hover state layer and
    // the corner ornament stay inside the r32 corners. The focus ring sits outside the clip.
    background: Item {
        ClippingRectangle {
            id: surface
            anchors.fill: parent
            radius: MusicStyle.bannerRadius
            color: root.fill
            Rectangle {
                anchors.fill: parent
                color: root.foreground
                opacity: root.down ? 0.12 : root.hovered ? 0.08 : 0
                Behavior on opacity {
                    enabled: MusicStyle.animate
                    NumberAnimation { duration: MusicStyle.motionFast.duration }
                }
            }
            MaterialShape {
                id: orn
                x: parent.width - width - MusicStyle.shortcutOrnamentRight
                y: parent.height - height - MusicStyle.shortcutOrnamentBottom
                implicitSize: MusicStyle.shortcutOrnament
                shape: orn.getShape(root.shape)
                color: root.foreground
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
    contentItem: ColumnLayout {
        spacing: 0
        MusicShapeIcon {
            size: MusicStyle.shortcutShape
            iconSize: MusicStyle.iconMedium
            shape: root.shape
            symbol: root.symbol
            backgroundColor: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.16)
            iconColor: root.foreground
        }
        Item { Layout.fillHeight: true }
        MusicText {
            Layout.fillWidth: true
            text: root.title
            elide: Text.ElideRight
            color: root.foreground
            font.pixelSize: MusicStyle.shortcutTitleSize
            font.weight: MusicStyle.textCardTitleWeight
            lineHeightMode: Text.FixedHeight
            lineHeight: MusicStyle.shortcutTitleLineHeight
        }
        MusicText {
            Layout.fillWidth: true
            visible: text.length > 0
            text: root.subtitle
            elide: Text.ElideRight
            color: root.foreground
            opacity: 0.85
            font.pixelSize: MusicStyle.textSmallSize
        }
    }
}
