import QtQuick
import QtQuick.Layouts
import qs.music

// Section title 24/28 650 + optional subtitle 13 sub, trailing slot for actions (§7.3).
RowLayout {
    id: root
    property string title: ""
    property string subtitle: ""
    property int titleSize: MusicStyle.textSectionSize
    property var titleAxes: null
    property string avatar: ""
    default property alias trailing: trail.data

    spacing: MusicStyle.sectionHeadGap

    MusicCover {
        visible: root.avatar.length > 0
        size: MusicStyle.tileCover
        radius: size / 2
        url: root.avatar
        fallbackSymbol: "person"
    }
    ColumnLayout {
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignBottom
        spacing: 0
        MusicText {
            Layout.fillWidth: true
            text: root.title
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: MusicStyle.colOnSurface
            axes: root.titleAxes
            font.pixelSize: root.titleSize
            font.weight: MusicStyle.textSectionWeight
            lineHeightMode: Text.FixedHeight
            lineHeight: Math.max(MusicStyle.textSectionLineHeight, Math.round(root.titleSize * 1.15))
        }
        MusicText {
            Layout.fillWidth: true
            visible: text.length > 0
            text: root.subtitle
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: MusicStyle.colSubtext
            font.pixelSize: MusicStyle.sectionSubSize
            font.weight: MusicStyle.textSmallWeight
        }
    }
    RowLayout {
        id: trail
        Layout.alignment: Qt.AlignVCenter
        Layout.fillWidth: false
        spacing: MusicStyle.gapTiny
    }
}
