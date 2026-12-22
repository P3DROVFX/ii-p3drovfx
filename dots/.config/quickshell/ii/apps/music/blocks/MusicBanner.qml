import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs.modules.common.widgets
import qs.music

// Banner (§7.3): r32, colours by prop, caption + title + body + action, 10% ornament clipped
// to the rounded corners (ClippingRectangle: a Rectangle's clip is its square box).
ClippingRectangle {
    id: root
    property string caption: ""
    property string title: ""
    property string body: ""
    property color background: MusicStyle.colPrimaryContainer
    property color foreground: MusicStyle.colOnPrimaryContainer
    property string ornamentShape: "SoftBurst"
    property int titleSize: MusicStyle.textCardTitleSize
    default property alias actions: actionRow.data

    radius: MusicStyle.bannerRadius
    color: background
    implicitHeight: column.implicitHeight + MusicStyle.bannerPadY * 2

    MaterialShape {
        id: ornament
        x: parent.width - width - MusicStyle.bannerOrnamentRight
        y: MusicStyle.bannerOrnamentTop
        implicitSize: MusicStyle.bannerOrnament
        shape: ornament.getShape(root.ornamentShape)
        color: root.foreground
        opacity: MusicStyle.ornamentOpacity
    }

    ColumnLayout {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: MusicStyle.bannerPadX
        anchors.rightMargin: MusicStyle.bannerPadX
        spacing: MusicStyle.gapTiny
        MusicText {
            visible: text.length > 0
            text: root.caption.toUpperCase()
            textFormat: Text.PlainText
            color: root.foreground
            font.pixelSize: MusicStyle.textCaptionSize
            font.weight: MusicStyle.textCaptionWeight
            font.letterSpacing: MusicStyle.textCaptionTracking
        }
        MusicText {
            Layout.fillWidth: true
            text: root.title
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            color: root.foreground
            font.pixelSize: root.titleSize
            font.weight: MusicStyle.textCardTitleWeight
        }
        MusicText {
            Layout.fillWidth: true
            visible: text.length > 0
            text: root.body
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            color: root.foreground
            font.pixelSize: MusicStyle.textBodySize
            font.weight: MusicStyle.textBodyWeight
        }
        RowLayout {
            id: actionRow
            Layout.topMargin: MusicStyle.gapSmall
            spacing: MusicStyle.gapSmall
        }
    }
}
