import QtQuick
import qs.modules.common.widgets
import qs.music

Rectangle {
    id: root

    property string text: ""
    property string variant: "default" // "default" | "explicit" | "error"

    readonly property bool isExplicit: root.variant === "explicit"
    readonly property bool isError: root.variant === "error"

    implicitHeight: root.isExplicit ? MusicStyle.badgeExplicitSize : MusicStyle.badgeHeight
    implicitWidth: root.isExplicit
        ? MusicStyle.badgeExplicitSize
        : (badgeLabel.implicitWidth + MusicStyle.badgePadX * 2)
    radius: root.isExplicit ? MusicStyle.badgeExplicitRadius : MusicStyle.pill(implicitHeight)
    color: root.isExplicit
        ? MusicStyle.colSurfaceHighest
        : (root.isError ? MusicStyle.colErrorContainer : MusicStyle.colTertiaryContainer)

    MusicText {
        id: badgeLabel
        anchors.centerIn: parent
        text: root.isExplicit ? "E" : root.text
        font.family: MusicStyle.fontMain
        font.pixelSize: MusicStyle.badgeTextSize
        font.weight: root.isExplicit ? Font.ExtraBold : Font.Bold
        color: root.isExplicit
            ? MusicStyle.colOnSurface
            : (root.isError ? MusicStyle.colError : MusicStyle.colOnTertiaryContainer)
    }
}
