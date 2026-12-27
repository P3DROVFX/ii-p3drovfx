// Small icon + caption explaining the scope of a mixer control ("applies to…").
import QtQuick
import QtQuick.Layouts
import qs.music

RowLayout {
    id: root

    property string iconName: "public"
    property string text: ""
    property color tint: MusicStyle.colSubtext

    spacing: 6
    implicitHeight: Math.max(18, lbl.implicitHeight)

    MusicIcon {
        symbol: root.iconName
        size: 15
        color: root.tint
        Layout.alignment: Qt.AlignVCenter
    }

    MusicText {
        id: lbl
        Layout.fillWidth: true
        text: root.text
        font.pixelSize: 12
        font.weight: 500
        color: root.tint
        wrapMode: Text.WordWrap
    }
}
