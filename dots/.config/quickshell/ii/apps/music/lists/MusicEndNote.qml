import QtQuick
import QtQuick.Layouts
import qs.music

// End of a list (§7.3): 13 sub centered with an 18 icon, margin 20.
Item {
    id: root
    property string text: ""
    property string symbol: "check_circle"
    implicitHeight: row.implicitHeight + MusicStyle.endNoteMargin * 2
    RowLayout {
        id: row
        anchors.centerIn: parent
        spacing: MusicStyle.gapSmall
        MusicIcon {
            symbol: root.symbol
            size: MusicStyle.endNoteIcon
            color: MusicStyle.colSubtext
        }
        MusicText {
            text: root.text
            textFormat: Text.PlainText
            color: MusicStyle.colSubtext
            font.pixelSize: MusicStyle.textSmallSize
            font.weight: MusicStyle.textSmallWeight
        }
    }
}
