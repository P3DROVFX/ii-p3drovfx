import QtQuick
import qs.modules.common.widgets
import qs.music

Rectangle {
    id: root

    property string text: ""
    property string variant: "search" // "search" | "table"

    readonly property bool isTable: root.variant === "table"

    implicitHeight: root.isTable ? MusicStyle.keycapTableHeight : MusicStyle.keycapSearchHeight
    implicitWidth: Math.max(
        root.isTable ? MusicStyle.keycapTableHeight : 0,
        labelText.implicitWidth + MusicStyle.keycapPadX * 2
    )
    radius: root.isTable ? MusicStyle.radiusTiny : MusicStyle.pill(implicitHeight)
    color: root.isTable ? MusicStyle.colSurfaceHighest : MusicStyle.colLayer2

    MusicText {
        id: labelText
        anchors.centerIn: parent
        text: root.text
        font.family: MusicStyle.fontMain
        font.pixelSize: root.isTable ? MusicStyle.textSmallSize : MusicStyle.textCaptionSize
        font.weight: Font.Bold
        color: root.isTable ? MusicStyle.colOnSurface : MusicStyle.colSubtext
    }
}
