import QtQuick
import qs.services
import qs.music

// What travels with the pointer during a drag: the cover, the title (or how many).
Rectangle {
    id: root
    readonly property var first: MusicSelection.dragItems[0] ?? null
    readonly property int count: MusicSelection.dragItems.length
    readonly property point at: parent.mapFromItem(null, MusicSelection.dragPos.x, MusicSelection.dragPos.y)
    visible: MusicSelection.dragging
    x: Math.max(0, Math.min(parent.width - width, at.x + MusicStyle.gap))
    y: Math.max(0, Math.min(parent.height - height, at.y + MusicStyle.gap))
    implicitWidth: row.implicitWidth + MusicStyle.gapLarge + MusicStyle.gapSmall
    implicitHeight: MusicStyle.trackCover + MusicStyle.gapSmall * 2
    radius: height / 2
    color: MusicStyle.colPrimaryContainer
    Row {
        id: row
        x: MusicStyle.gapSmall
        anchors.verticalCenter: parent.verticalCenter
        spacing: MusicStyle.gap
        MusicCover {
            size: MusicStyle.trackCover
            radius: size / 2
            url: root.first?.thumbnail || root.first?.coverUrl || ""
        }
        MusicText {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, MusicStyle.dragGhostText)
            text: root.count > 1 ? Translation.tr("%1 songs").arg(root.count) : root.first?.title || ""
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: MusicStyle.colOnPrimaryContainer
            font.pixelSize: MusicStyle.textLabelSize
            font.weight: MusicStyle.textLabelWeight
        }
    }
}
