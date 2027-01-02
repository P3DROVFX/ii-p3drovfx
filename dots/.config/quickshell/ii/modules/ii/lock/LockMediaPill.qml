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
    // The last song stays written while the pill leaves.
    property string title: ""
    property string artist: ""
    readonly property string nowTitle: StringUtils.cleanMusicTitle(root.player?.trackTitle ?? "") || (root.player?.identity ?? "")
    readonly property string nowArtist: root.player?.trackArtist ?? ""
    onNowTitleChanged: root.write()
    onNowArtistChanged: root.write()
    Component.onCompleted: root.write()
    function write() {
        if (root.nowTitle === "")
            return;
        root.title = root.nowTitle;
        root.artist = root.nowArtist;
    }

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
        radius: Math.min(Appearance.rounding.full, width / 2)
        color: Appearance.colors.colTertiaryContainer
        scale: MprisController.isPlaying ? 1 : 0.86
        Behavior on scale {
            enabled: !Appearance.reducedMotion
            animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
        }
        MaterialSymbol {
            anchors.centerIn: parent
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
            opacity: status === Image.Ready ? 1 : 0
            scale: status === Image.Ready ? 1 : 1.25
            Behavior on opacity {
                animation: Appearance.animation.elementMoveSlow.numberAnimation.createObject(this)
            }
            Behavior on scale {
                enabled: !Appearance.reducedMotion
                animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this)
            }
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
        AnimatedStyledText {
            width: parent.width
            animateChange: !Appearance.reducedMotion
            text: root.title || Translation.tr("Unknown Title")
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: Appearance.colors.colOnSurface
            font.pixelSize: 21.6 * root.s
            font.variableAxes: ({ "wght": 700, "ROND": 100 })
        }
        AnimatedStyledText {
            width: parent.width
            visible: text !== ""
            animateChange: !Appearance.reducedMotion
            text: root.artist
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
        enabled: MprisController.canTogglePlaying
        color: Appearance.colors.colPrimary
        ink: Appearance.colors.colOnPrimary
        onClicked: if (root.live) MprisController.togglePlaying()
    }
}
