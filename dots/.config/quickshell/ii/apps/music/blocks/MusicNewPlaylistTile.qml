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
                color: root.hovered ? MusicStyle.colLayer1 : "transparent"
            }
            DashedBorder {
                anchors.fill: parent
                radius: MusicStyle.cardCoverRadius
                color: MusicStyle.colOutline
                borderWidth: MusicStyle.dashedBorderWidth
                dashLength: MusicStyle.dashedDashLength
                gapLength: MusicStyle.dashedGapLength
            }
            MusicShapeIcon {
                anchors.centerIn: parent
                size: MusicStyle.formRowShape * 2
                iconSize: MusicStyle.iconLarge
                shape: "Cookie9Sided"
                symbol: "add"
                backgroundColor: MusicStyle.colSecondaryContainer
                iconColor: MusicStyle.colOnSecondaryContainer
            }
        }
        Column {
            width: root.cardWidth
            MusicText {
                width: parent.width
                text: Translation.tr("New playlist")
                elide: Text.ElideRight
                color: MusicStyle.colOnSurface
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
