import QtQuick
import QtQuick.Controls
import qs.modules.common.widgets
import qs.services
import qs.music

// "Nova playlist" tile (§9.8): card size, dashed outline, `add` in a shape, caption below.
AbstractButton {
    id: root
    property real cardWidth: MusicStyle.cardWidth
    width: cardWidth
    implicitHeight: col.implicitHeight
    hoverEnabled: true
    Accessible.name: Translation.tr("New playlist")
    onClicked: MusicStore.openSheet("playlistEdit", {})
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    background: null
    contentItem: Column {
        id: col
        spacing: MusicStyle.gapSmall
        Item {
            width: root.cardWidth
            height: root.cardWidth
            Rectangle {
                anchors.fill: parent
                radius: MusicStyle.cardCoverRadius
                color: root.down ? MusicStyle.colLayer2Active
                    : root.hovered || root.visualFocus ? MusicStyle.colLayer1
                    : Qt.rgba(MusicStyle.colLayer1.r, MusicStyle.colLayer1.g, MusicStyle.colLayer1.b, 0)
                Behavior on color {
                    enabled: MusicStyle.animate
                    ColorAnimation { duration: MusicStyle.motionFast.duration }
                }
            }
            DashedBorder {
                anchors.fill: parent
                radius: MusicStyle.cardCoverRadius
                color: root.hovered || root.visualFocus ? MusicStyle.colPrimary : MusicStyle.colOutline
                borderWidth: MusicStyle.dashedBorderWidth
                dashLength: MusicStyle.dashedDashLength
                gapLength: MusicStyle.dashedGapLength
                Behavior on color {
                    enabled: MusicStyle.animate
                    ColorAnimation { duration: MusicStyle.motionFast.duration }
                }
            }
            MusicShapeIcon {
                anchors.centerIn: parent
                size: MusicStyle.formRowShape * 2
                iconSize: MusicStyle.iconLarge
                shape: "Cookie9Sided"
                symbol: "add"
                backgroundColor: MusicStyle.colSecondaryContainer
                iconColor: MusicStyle.colOnSecondaryContainer
                scale: root.down ? 0.94 : (root.hovered || root.visualFocus ? 1.06 : 1)
                Behavior on scale {
                    enabled: MusicStyle.animate
                    NumberAnimation {
                        duration: MusicStyle.motionFast.duration
                        easing.type: MusicStyle.motionFast.type
                        easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                    }
                }
            }
            MusicFocusRing {
                active: root.visualFocus
                radiusValue: MusicStyle.cardCoverRadius
            }
        }
        Column {
            width: root.cardWidth
            MusicText {
                width: parent.width
                text: Translation.tr("New playlist")
                elide: Text.ElideRight
                color: root.hovered || root.visualFocus ? MusicStyle.colPrimary : MusicStyle.colOnSurface
                Behavior on color {
                    enabled: MusicStyle.animate
                    ColorAnimation { duration: MusicStyle.motionFast.duration }
                }
                font.pixelSize: MusicStyle.textLabelSize
                font.weight: MusicStyle.textLabelWeight
            }
            MusicText {
                width: parent.width
                text: Translation.tr("Created as private")
                elide: Text.ElideRight
                color: MusicStyle.colSubtext
                font.pixelSize: MusicStyle.textSmallSize
            }
        }
    }
}
