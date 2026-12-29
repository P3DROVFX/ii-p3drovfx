pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import qs.services
import qs.music

// The player on its own, above the other windows, in a corner of the screen. A flick or a
// drag sends it to the corner on that side: the surface only moves once, on release, because
// a layer that follows the pointer would chase its own coordinates.
PanelWindow {
    id: root
    readonly property string corner: MusicStore.miniCorner
    readonly property bool atTop: corner.startsWith("top")
    readonly property bool atLeft: corner.endsWith("Left")
    readonly property var cur: MusicPlayer.current

    WlrLayershell.namespace: "quickshell:musicMini"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Normal
    exclusiveZone: 0
    color: "transparent"
    anchors { top: root.atTop; bottom: !root.atTop; left: root.atLeft; right: !root.atLeft }
    margins { top: MusicStyle.gapLarge; bottom: MusicStyle.gapLarge; left: MusicStyle.gapLarge; right: MusicStyle.gapLarge }
    implicitWidth: MusicStyle.miniWidth
    implicitHeight: MusicStyle.miniHeight

    Rectangle {
        id: card
        width: parent.width
        height: parent.height
        // Leans towards the corner it will go to.
        x: drag.active ? Math.max(-MusicStyle.gap, Math.min(MusicStyle.gap, drag.activeTranslation.x / 8)) : 0
        y: drag.active ? Math.max(-MusicStyle.gap, Math.min(MusicStyle.gap, drag.activeTranslation.y / 8)) : 0
        Behavior on x {
            enabled: MusicStyle.animate && !drag.active
            NumberAnimation { duration: MusicStyle.motionFast.duration }
        }
        Behavior on y {
            enabled: MusicStyle.animate && !drag.active
            NumberAnimation { duration: MusicStyle.motionFast.duration }
        }
        radius: MusicStyle.miniRadius
        color: Qt.alpha(MusicStyle.colFloatingSurface, 1)

        DragHandler {
            id: drag
            target: null
            onActiveChanged: {
                if (active) return;
                const t = activeTranslation;
                const far = MusicStyle.miniFlick;
                const left = Math.abs(t.x) > far ? t.x < 0 : root.atLeft;
                const top = Math.abs(t.y) > far ? t.y < 0 : root.atTop;
                MusicStore.miniCorner = (top ? "top" : "bottom") + (left ? "Left" : "Right");
            }
        }
        WheelHandler {
            onWheel: event => MusicPlayer.adjustVolume(event.angleDelta.y > 0 ? 0.05 : -0.05)
        }

        RowLayout {
            anchors.fill: parent
            anchors.margins: MusicStyle.miniPad
            spacing: MusicStyle.gap
            MusicCover {
                size: MusicStyle.miniCover
                url: root.cur?.coverUrl || root.cur?.thumbnail || ""
                radius: MusicStyle.miniRadius - MusicStyle.miniPad      // concentric with the card
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        MusicText {
                            Layout.fillWidth: true
                            text: root.cur?.title || Translation.tr("Nothing playing")
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            axes: MusicStyle.axesRowTitle
                            color: MusicStyle.colOnSurface
                            font.pixelSize: MusicStyle.textBodyLargeSize
                        }
                        MusicText {
                            Layout.fillWidth: true
                            visible: text.length > 0
                            text: root.cur?.artistsText || ""
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: MusicStyle.colSubtext
                            font.pixelSize: MusicStyle.textSmallSize
                        }
                    }
                    MixPillButton {
                        showLabel: false
                        btnHeight: MusicStyle.iconButtonSmall
                        btnWidth: MusicStyle.iconButtonSmall
                        iconSize: 18
                    }
                    MusicIconButton {
                        symbol: "open_in_full"
                        label: Translation.tr("Open the app")
                        size: MusicStyle.iconButtonSmall
                        iconPx: MusicStyle.iconSmall
                        onClicked: MusicStore.miniOpen = false
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: MusicStyle.gapTiny
                    MusicIconButton {
                        symbol: "skip_previous"
                        label: Translation.tr("Previous")
                        size: MusicStyle.iconButtonSmall
                        isEnabled: MusicPlayer.canPrevious
                        onClicked: MusicPlayer.previous()
                    }
                    MusicIconButton {
                        kind: "filled"
                        symbol: MusicPlayer.isPlaying ? "pause" : "play_arrow"
                        label: MusicPlayer.isPlaying ? Translation.tr("Pause") : Translation.tr("Play")
                        size: MusicStyle.iconButtonSmall
                        isEnabled: !!root.cur
                        onClicked: MusicPlayer.togglePlay()
                    }
                    MusicIconButton {
                        symbol: "skip_next"
                        label: Translation.tr("Next")
                        size: MusicStyle.iconButtonSmall
                        onClicked: MusicPlayer.next()
                    }
                    MusicSeekBar {
                        Layout.fillWidth: true
                        Layout.leftMargin: MusicStyle.gapSmall
                        Layout.rightMargin: MusicStyle.gapSmall
                        positionMs: MusicPlayer.positionMs
                        durationMs: MusicPlayer.durationMs
                        mixMarkerMs: MusicMix.playback.active ? MusicMix.playback.nextMixStartMs : -1
                        mixDurationMs: MusicMix.playback.active ? MusicMix.playback.nextMixDurationMs : 0
                        playing: MusicPlayer.isPlaying
                        onSeeked: ms => MusicPlayer.seek(ms)
                    }
                }
            }
        }

        MixBarOverlay {
            anchors.fill: parent
            z: 5
            curTrack: root.cur
            cornerRadius: card.radius
            showTransport: false
            showArtists: false
            showPercent: false
            showExpand: false
            coverSize: MusicStyle.miniCover
            coverRadius: MusicStyle.miniRadius - MusicStyle.miniPad
            onExpandRequested: MusicStore.miniOpen = false
        }
    }
}
