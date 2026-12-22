import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// Playback error over the marquee and curtain stages: what failed, retry, skip.
Rectangle {
    id: root
    visible: MusicPlayer.state === "error"
    implicitWidth: 520
    implicitHeight: row.implicitHeight + MusicStyle.gap * 2
    radius: MusicStyle.trackGroupRadius
    color: MusicStyle.colErrorContainer
    RowLayout {
        id: row
        anchors.fill: parent
        anchors.margins: MusicStyle.gap
        anchors.leftMargin: MusicStyle.gapLarge
        spacing: MusicStyle.gap
        MusicIcon {
            symbol: "error"
            size: MusicStyle.iconMedium
            color: MusicStyle.colOnErrorContainer
        }
        MusicText {
            Layout.fillWidth: true
            text: [Translation.tr("Could not play %1").arg(MusicPlayer.current?.title || ""), MusicPlayer.errorReason].filter(Boolean).join(" · ")
            wrapMode: Text.Wrap
            color: MusicStyle.colOnErrorContainer
            font.pixelSize: MusicStyle.textBodySize
            font.weight: Font.DemiBold
        }
        MusicButton {
            kind: "tonal"
            label: Translation.tr("Try again")
            onClicked: MusicPlayer.selectTrack(MusicPlayer.currentIndex)
        }
        MusicButton {
            kind: "text"
            label: Translation.tr("Skip")
            onClicked: MusicPlayer.next()
        }
    }
}
