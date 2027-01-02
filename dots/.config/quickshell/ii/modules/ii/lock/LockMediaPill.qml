pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

// What is playing, and a way to stop it. Transport only.
Rectangle {
    id: root

    property real s: 1
    property bool live: false
    readonly property var player: MprisController.activePlayer

    implicitWidth: 344 * root.s
    implicitHeight: 83 * root.s
    radius: Math.min(Appearance.rounding.full, height / 2)
    color: Appearance.m3colors.m3surfaceContainerHigh

    ClippingRectangle {
        id: cover
        x: 8 * root.s
        anchors.verticalCenter: parent.verticalCenter
        width: 67 * root.s
        height: width
        radius: Math.min(Appearance.rounding.full, MprisController.isPlaying ? 24 * root.s : width / 2)
        color: Appearance.colors.colTertiaryContainer
        Behavior on radius {
            enabled: !Appearance.reducedMotion
            animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
        }
        MaterialSymbol {
            anchors.centerIn: parent
            visible: art.status !== Image.Ready
            text: "music_note"
            fill: 1
            iconSize: 32 * root.s
            color: Appearance.colors.colOnTertiaryContainer
        }
        Image {
            id: art
            anchors.fill: parent
            source: CoverArt.source(MprisController.artUrl)
            sourceSize: Qt.size(Math.round(width * 1.5), Math.round(width * 1.5))
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
        }
    }
    Column {
        anchors {
            left: cover.right
            right: toggle.left
            leftMargin: 16 * root.s
            rightMargin: 12 * root.s
            verticalCenter: parent.verticalCenter
        }
        StyledText {
            width: parent.width
            text: StringUtils.cleanMusicTitle(root.player?.trackTitle ?? "") || root.player?.identity || Translation.tr("Unknown Title")
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: Appearance.colors.colOnSurface
            font.pixelSize: 21.6 * root.s
            font.variableAxes: ({ "wght": 700, "ROND": 100 })
        }
        StyledText {
            width: parent.width
            visible: text !== ""
            text: root.player?.trackArtist ?? ""
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: Appearance.colors.colOnSurfaceVariant
            font.pixelSize: 17.6 * root.s
        }
    }
    LockButton {
        id: toggle
        objectName: "togglePlayback"
        anchors.right: parent.right
        anchors.rightMargin: 9.6 * root.s
        anchors.verticalCenter: parent.verticalCenter
        size: 56 * root.s
        symbolSize: 28 * root.s
        label: MprisController.isPlaying ? Translation.tr("Pause") : Translation.tr("Play")
        symbol: MprisController.isPlaying ? "pause" : "play_arrow"
        on: MprisController.isPlaying
        enabled: MprisController.canTogglePlaying
        color: Appearance.colors.colPrimary
        ink: Appearance.colors.colOnPrimary
        onClicked: if (root.live) MprisController.togglePlaying()
    }
}
