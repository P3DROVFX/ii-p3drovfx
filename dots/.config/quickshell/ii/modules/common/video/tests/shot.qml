//@ pragma UseQApplication
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.video

ShellRoot {
    id: root
    readonly property string outPath: Quickshell.env("VIDEO_SHOT_OUT")

    // Mock player matching VideoPlayer.engine contract for visual showcase
    QtObject {
        id: mockPlayer
        property var engine: QtObject {
            property bool playing: true
            property real position: 42
            property real duration: 180
            property real buffered: 112
            property real volume: 120
            property real volumeMax: 150
            property bool muted: false
            property real speed: 1.25
            property bool loopFile: true
            property var chapters: [
                { title: "Intro", time: 0 },
                { title: "Main scene", time: 58 },
                { title: "Credits", time: 145 }
            ]
            property real loopA: 24
            property real loopB: 96
            function togglePause() { playing = !playing; }
            function seekKeyframe(s) { position = s; }
            function seek(s) { position = s; }
            function seekRelative(ds) { position = Math.max(0, Math.min(duration, position + ds)); }
        }
    }

    FloatingWindow {
        id: win
        implicitWidth: 1120
        implicitHeight: 820
        visible: true
        title: "ii Video components"

        Item {
            id: stage
            anchors.fill: parent

            // Synthetic video frame backdrop
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: VideoStyle.mix(VideoStyle.colPrimaryContainer, VideoStyle.colBackground, 0.45) }
                    GradientStop { position: 0.5; color: VideoStyle.colBackground }
                    GradientStop { position: 1.0; color: VideoStyle.mix(VideoStyle.colTertiaryContainer, VideoStyle.colBackground, 0.55) }
                }
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 28
                spacing: 24

                // Header row with title + OSD sample
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 16

                    StyledText {
                        text: "qs.modules.common.video"
                        font.family: VideoStyle.family
                        font.pixelSize: 28
                        font.variableAxes: VideoStyle.axesTitle
                        color: VideoStyle.colText
                    }

                    Item { Layout.fillWidth: true }

                    VideoOsd {
                        id: osdPreview
                    }
                }

                // Component showcase card
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 110
                    radius: VideoStyle.radiusLarge
                    color: VideoStyle.colBar

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 20
                        spacing: 16

                        VideoPlayButton { playing: false }
                        VideoPlayButton { playing: true }

                        VideoIconButton { kind: "plain"; iconName: "subtitles"; tooltipText: "Subtitles" }
                        VideoIconButton { kind: "tonal"; iconName: "high_quality"; badge: "4K" }
                        VideoIconButton { kind: "filled"; iconName: "queue_music" }
                        VideoIconButton { kind: "plain"; iconName: "repeat"; checked: true }

                        VideoVolume {
                            volume: 75
                            volumeMax: 150
                            muted: false
                            forceExpanded: true
                        }

                        VideoVolume {
                            volume: 125
                            volumeMax: 150
                            muted: false
                            forceExpanded: true
                        }

                        VideoVolume {
                            volume: 80
                            muted: true
                            compact: true
                        }
                    }
                }

                // Standalone seek bar with chapters, buffer, A-B loop, and wavy active segment
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 96
                    radius: VideoStyle.radiusLarge
                    color: VideoStyle.colBar

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 20
                        spacing: 8

                        VideoSeekBar {
                            id: seekSample
                            Layout.fillWidth: true
                            position: 62
                            duration: 180
                            buffered: 128
                            playing: true
                            wavy: true
                            loopA: 25
                            loopB: 110
                            chapters: [
                                { title: "Opening", time: 0 },
                                { title: "Act I", time: 45 },
                                { title: "Act II", time: 100 },
                                { title: "Outro", time: 155 }
                            ]
                            gapColor: VideoStyle.colBar
                        }
                    }
                }

                Item { Layout.fillHeight: true }

                // CompactControls pill at full width
                CompactControls {
                    Layout.fillWidth: true
                    player: mockPlayer
                    fullscreen: false
                    canOpenExternally: true
                }

                // CompactControls density showcase: 640, 520, 400
                Column {
                    Layout.alignment: Qt.AlignHCenter
                    spacing: 10

                    CompactControls {
                        width: 640
                        player: mockPlayer
                        fullscreen: false
                        canOpenExternally: true
                    }

                    CompactControls {
                        width: 520
                        player: mockPlayer
                        fullscreen: false
                        canOpenExternally: true
                    }

                    CompactControls {
                        width: 400
                        player: mockPlayer
                        fullscreen: false
                        canOpenExternally: true
                    }
                }
            }
        }
    }

    Timer {
        id: showOsd
        interval: 250
        running: true
        onTriggered: {
            osdPreview.show("volume_up", "80%", 0.8);
        }
    }

    Timer {
        interval: 900
        running: true
        onTriggered: {
            stage.grabToImage(result => {
                result.saveToFile(root.outPath);
                console.warn("SHOT " + root.outPath);
                Qt.quit();
            });
        }
    }
}
