// Big title of a page with Mix on. The line box is tighter than the font's own, so the
// text is centred on lines of the height the layout asks for.
import QtQuick
import qs.music

Item {
    id: root

    property string text: ""
    property real pixelSize: 96
    readonly property real lineBox: Math.round(root.pixelSize * 0.875)

    implicitHeight: Math.max(1, label.lineCount) * root.lineBox

    MusicText {
        id: label
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        text: root.text
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        maximumLineCount: 2
        elide: Text.ElideRight
        axes: MusicStyle.axesMixEditorTitle
        color: MusicStyle.colOnSecondaryContainer
        font.pixelSize: root.pixelSize
        font.letterSpacing: -root.pixelSize / 32
        lineHeightMode: Text.FixedHeight
        lineHeight: root.lineBox
    }
}
