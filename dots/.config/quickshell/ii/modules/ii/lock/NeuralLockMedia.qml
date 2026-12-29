pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.common.quickToggles.androidStyle.neural

// Transport only: no player picker, app launch, seeking or notification actions.
NeuralLockTile {
    id: root
    required property bool canControl
    light: Appearance.colors.colTertiary
    readonly property var player: MprisController.activePlayer
    readonly property bool compact: width < 380
    readonly property int controlSize: compact ? 36 : width >= 490 ? 50 : 42
    readonly property real progress: {
        if (!visible || !player || MprisController.trackLengthOf(player) <= 0)
            return -1;
        // The session clock already ticks each second on the lock.
        if (canControl && MprisController.isPlaying)
            void DateTime.clock.date;
        return MprisController.trackProgressOf(player);
    }

    RowLayout {
        anchors.fill: parent
        anchors.margins: root.compact ? 11 : 15
        spacing: root.compact ? 8 : 12
        NeuralRecord {
            Layout.preferredWidth: Math.min(parent.height * 1.2, root.width * 0.22)
            Layout.fillHeight: true
            imageSource: root.player ? CoverArt.source(MprisController.artUrl) : ""
            lifted: root.lifted
            progress: root.progress
        }
        ColumnLayout {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            spacing: 3
            TileLabel {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: StringUtils.cleanMusicTitle(root.player?.trackTitle ?? "") || root.player?.identity || Translation.tr("Unknown Title")
                color: Appearance.colors.colOnSurface
                weight: 760
                font.pixelSize: root.compact ? Appearance.font.pixelSize.small : root.width >= 490 ? Appearance.font.pixelSize.larger : Appearance.font.pixelSize.large
            }
            TileLabel {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: root.player?.trackArtist || root.player?.identity || ""
                visible: text !== ""
                font.pixelSize: root.width >= 490 ? Appearance.font.pixelSize.small : Appearance.font.pixelSize.smallie
            }
        }
        NeuralLockAction {
            objectName: "previousTrack"
            implicitHeight: root.controlSize
            materialIcon: "skip_previous"
            label: Translation.tr("Previous track")
            available: MprisController.canGoPrevious
            onClicked: if (root.canControl) MprisController.previous()
        }
        NeuralLockAction {
            objectName: "togglePlayback"
            implicitHeight: root.controlSize
            Layout.preferredWidth: root.controlSize * 1.24
            materialIcon: MprisController.isPlaying ? "pause" : "play_arrow"
            label: MprisController.isPlaying ? Translation.tr("Pause") : Translation.tr("Play")
            available: MprisController.canTogglePlaying
            colBackground: Appearance.colors.colPrimary
            colBackgroundHover: Appearance.colors.colPrimaryHover
            colText: Appearance.colors.colOnPrimary
            colLight: colText
            onClicked: if (root.canControl) MprisController.togglePlaying()
        }
        NeuralLockAction {
            objectName: "nextTrack"
            implicitHeight: root.controlSize
            materialIcon: "skip_next"
            label: Translation.tr("Next track")
            available: MprisController.canGoNext
            onClicked: if (root.canControl) MprisController.next()
        }
    }
}
