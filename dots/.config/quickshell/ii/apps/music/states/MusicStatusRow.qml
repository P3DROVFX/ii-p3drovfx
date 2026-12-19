import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// Status row (§7.3): 60 high, r23, l1, icon 22 + text 14 + action on the right.
Rectangle {
    id: root
    property string symbol: "sync_problem"
    property string text: Translation.tr("Some sections could not be loaded")
    property string actionLabel: Translation.tr("Try again")
    signal retry()

    implicitHeight: MusicStyle.statusRowHeight
    radius: MusicStyle.cardCoverRadius
    color: MusicStyle.colLayer1
    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: MusicStyle.gapLarge + MusicStyle.gapTiny
        anchors.rightMargin: MusicStyle.gapSmall
        spacing: MusicStyle.gap
        MusicIcon {
            symbol: root.symbol
            size: MusicStyle.iconNormal
            color: MusicStyle.colOnSurfaceVariant
        }
        MusicText {
            Layout.fillWidth: true
            text: root.text
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: MusicStyle.colOnSurface
            font.pixelSize: MusicStyle.textBodySize
            font.weight: MusicStyle.textBodyWeight
        }
        MusicButton {
            visible: root.actionLabel.length > 0
            label: root.actionLabel
            kind: "text"
            size: MusicStyle.buttonHeightSmall
            onClicked: root.retry()
        }
    }
}
