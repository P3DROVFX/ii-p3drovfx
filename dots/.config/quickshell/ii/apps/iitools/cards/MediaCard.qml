import QtQuick
import Quickshell.Services.Mpris
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.iitools.components
import qs.monitor
import qs.monitor.components

/// What plays on the phone, controlled from here, and the way to go on with it on this PC.
Item {
    id: root
    property int columns: 2
    property int rows: 3
    readonly property MprisPlayer player: ToolsPlayer.player
    readonly property bool playing: root.player?.isPlaying ?? false
    readonly property color ink: MonitorStyle.onsc

    Timer { // an MPRIS position only moves when asked
        interval: 1000
        repeat: true
        running: root.playing && root.visible
        onTriggered: root.player.positionChanged()
    }

    CardNote {
        anchors.fill: parent
        visible: !root.player
        icon: "music_note"
        text: Translation.tr("Nothing playing on the phone")
    }
    Item {
        anchors.fill: parent
        anchors.margins: 16
        visible: root.player !== null
        ShapedImage {
            id: cover
            readonly property real side: Math.min(parent.width - 88, below.y - 10)
            width: side
            height: side
            source: root.player?.trackArtUrl ?? ""
            shape: MonitorStyle.shapes.cookie12
            empty: MonitorStyle.alpha(root.ink, 0.14)
            RotationAnimation on rotation {
                running: root.playing && cover.visible && !MonitorStyle.still
                from: 0
                to: 360
                duration: 26000
                loops: Animation.Infinite
            }
            MaterialSymbol { anchors.centerIn: parent; visible: !cover.ready; text: "music_note"; iconSize: cover.side * 0.3; fill: 1; color: root.ink }
        }
        RoundButton {
            anchors.right: parent.right
            visible: (root.player?.dbusName ?? "").includes("iitools")
            icon: "computer"
            base: MonitorStyle.alpha(root.ink, 0.12)
            ink: root.ink
            text: Translation.tr("Continue on this PC")
            onClicked: PhoneLink.ask("media.continue", root.player.dbusName)
        }
        DynCard {
            anchors.right: parent.right
            y: cover.side - height
            width: 76
            height: 76
            radii: root.playing ? 24 : 38
            clickable: true
            base: MonitorStyle.p
            label: root.playing ? Translation.tr("Pause") : Translation.tr("Play")
            onClicked: root.player.togglePlaying()
            MaterialSymbol { anchors.centerIn: parent; text: root.playing ? "pause" : "play_arrow"; iconSize: 32; fill: 1; color: MonitorStyle.onp }
        }
        Column {
            id: below
            anchors.bottom: parent.bottom
            width: parent.width
            MText { width: parent.width; text: root.player?.trackTitle || Translation.tr("No title"); size: 21; leading: 26; axes: MonitorStyle.axesWide; color: root.ink }
            MText { width: parent.width; text: [root.player?.trackArtist, Translation.tr("on the phone")].filter(Boolean).join(" · "); size: 13; leading: 18; tabular: false; color: root.ink }
            Item { width: 1; height: 8 }
            Item {
                width: parent.width
                height: 36
                RoundButton { id: previous; size: 36; quiet: true; filled: true; ink: root.ink; icon: "skip_previous"; text: Translation.tr("Previous"); enabled: root.player?.canGoPrevious ?? false; onClicked: root.player.previous() }
                M3EWavyProgressBar {
                    id: bar
                    anchors { left: previous.right; right: next.left; leftMargin: 4; rightMargin: 4; verticalCenter: parent.verticalCenter }
                    height: 16
                    value: (root.player?.length ?? 0) > 0 ? root.player.position / root.player.length : 0
                    running: root.playing && visible
                    indicatorColor: root.ink
                    trackColor: MonitorStyle.alpha(root.ink, 0.3)
                    TapHandler { enabled: root.player?.canSeek ?? false; onTapped: at => root.player.position = at.position.x / bar.width * root.player.length }
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                }
                RoundButton { id: next; anchors.right: parent.right; size: 36; quiet: true; filled: true; ink: root.ink; icon: "skip_next"; text: Translation.tr("Next"); enabled: root.player?.canGoNext ?? false; onClicked: root.player.next() }
            }
        }
    }
}
