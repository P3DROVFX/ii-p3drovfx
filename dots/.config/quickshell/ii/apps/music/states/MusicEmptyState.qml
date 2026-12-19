import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// Empty / error / expired state (§10.5): 96 shape + 40 icon, title 20/650, text 14 sub, action.
ColumnLayout {
    id: root
    property string kind: "empty" // empty | error | expired | signin
    property string title: kind === "error" ? Translation.tr("Could not load")
        : kind === "expired" ? Translation.tr("Your session expired")
        : kind === "signin" ? Translation.tr("Sign in to see your music")
        : Translation.tr("Nothing here yet")
    property string text: ""
    property string symbol: ""
    property string actionLabel: kind === "error" ? Translation.tr("Try again")
        : kind === "expired" ? Translation.tr("Reconnect")
        : kind === "signin" ? Translation.tr("Sign in") : ""
    signal action()

    spacing: MusicStyle.gap
    MusicShapeIcon {
        Layout.alignment: Qt.AlignHCenter
        Layout.bottomMargin: MusicStyle.gapSmall
        size: MusicStyle.emptyShape
        iconSize: MusicStyle.emptyIcon
        shape: root.kind === "error" ? "Cookie9Sided" : root.kind === "expired" ? "Cookie12Sided" : "Flower"
        symbol: root.symbol || (root.kind === "error" ? "error" : root.kind === "expired" ? "lock_clock" : root.kind === "signin" ? "person" : "music_note")
        backgroundColor: root.kind === "error" ? MusicStyle.colErrorContainer : root.kind === "expired" ? MusicStyle.colTertiaryContainer : MusicStyle.colSecondaryContainer
        iconColor: root.kind === "error" ? MusicStyle.colOnErrorContainer : root.kind === "expired" ? MusicStyle.colOnTertiaryContainer : MusicStyle.colOnSecondaryContainer
    }
    MusicText {
        Layout.alignment: Qt.AlignHCenter
        text: root.title
        textFormat: Text.PlainText
        color: MusicStyle.colOnSurface
        font.pixelSize: MusicStyle.emptyTitleSize
        font.weight: MusicStyle.textSectionWeight
    }
    MusicText {
        Layout.alignment: Qt.AlignHCenter
        Layout.maximumWidth: MusicStyle.toastWidth
        visible: text.length > 0
        text: root.text
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        horizontalAlignment: Text.AlignHCenter
        color: MusicStyle.colSubtext
        font.pixelSize: MusicStyle.textBodySize
        font.weight: MusicStyle.textBodyWeight
    }
    MusicButton {
        Layout.alignment: Qt.AlignHCenter
        Layout.topMargin: MusicStyle.gapSmall
        visible: root.actionLabel.length > 0
        label: root.actionLabel
        kind: root.kind === "error" ? "tonal" : "filled"
        size: MusicStyle.buttonHeightSmall
        onClicked: root.action()
    }
}
