import QtQuick
import QtQuick.Layouts
import qs.music

// Pane (§7.3): l1, r32, padding 20, title 20/650 + description 13 sub, content below.
Rectangle {
    id: root
    property string title: ""
    property string description: ""
    default property alias content: body.data
    radius: MusicStyle.paneRadius
    color: MusicStyle.colLayer1
    implicitHeight: col.implicitHeight + MusicStyle.panePad * 2
    ColumnLayout {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: MusicStyle.panePad
        spacing: MusicStyle.gap
        ColumnLayout {
            Layout.fillWidth: true
            spacing: MusicStyle.gapTiny
            visible: root.title.length > 0
            MusicText {
                Layout.fillWidth: true
                text: root.title
                elide: Text.ElideRight
                color: MusicStyle.colOnSurface
                font.pixelSize: MusicStyle.paneTitleSize
                font.weight: MusicStyle.textSectionWeight
            }
            MusicText {
                Layout.fillWidth: true
                visible: text.length > 0
                text: root.description
                wrapMode: Text.Wrap
                color: MusicStyle.colSubtext
                font.pixelSize: MusicStyle.textSmallSize
            }
        }
        ColumnLayout {
            id: body
            Layout.fillWidth: true
            spacing: MusicStyle.rowGap
        }
    }
}
