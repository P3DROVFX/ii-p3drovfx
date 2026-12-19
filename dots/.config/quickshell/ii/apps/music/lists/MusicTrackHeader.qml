import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// Column captions over a MusicTrackRow list (§7.5): 32 high, 12/700 sub uppercase, not clickable.
Item {
    id: root
    property bool numbered: false
    property bool showCover: !numbered
    property bool showAlbum: false
    implicitHeight: MusicStyle.trackHeaderHeight

    component Cap: MusicText {
        color: MusicStyle.colSubtext
        font.pixelSize: MusicStyle.textCaptionSize
        font.weight: MusicStyle.textCaptionWeight
        font.letterSpacing: MusicStyle.textCaptionTracking
        font.capitalization: Font.AllUppercase
        elide: Text.ElideRight
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: MusicStyle.trackRowPadLeft
        anchors.rightMargin: MusicStyle.trackRowPadRight + MusicStyle.iconButtonSmall
        spacing: MusicStyle.gap
        Cap {
            visible: root.numbered
            Layout.preferredWidth: MusicStyle.trackLeadWidth
            horizontalAlignment: Text.AlignRight
            text: "#"
        }
        Item {
            visible: root.showCover
            Layout.preferredWidth: MusicStyle.trackCover
        }
        Cap {
            Layout.fillWidth: true
            Layout.preferredWidth: 0
            Layout.horizontalStretchFactor: 14
            text: Translation.tr("Title")
        }
        Cap {
            visible: root.showAlbum && root.width >= MusicStyle.trackAlbumMinWidth
            Layout.fillWidth: true
            Layout.preferredWidth: 0
            Layout.horizontalStretchFactor: 10
            text: Translation.tr("Album")
        }
        Item {
            visible: MusicStore.caps.like
            Layout.preferredWidth: MusicStyle.iconButtonSmall
        }
        MusicIcon {
            Layout.preferredWidth: MusicStyle.trackDurationWidth
            symbol: "schedule"
            size: MusicStyle.iconSmall
            color: MusicStyle.colSubtext
        }
    }
}
