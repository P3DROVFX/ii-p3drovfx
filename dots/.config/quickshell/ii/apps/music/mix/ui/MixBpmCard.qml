// Compact BPM override popover card ("ficha"), matching MixPlaylist_bpm and MixEditor_bpm.
//
// Public API (reused by PlaylistPage, LikedPage, and MixEditor P4A):
//   track: var            - Track object { videoId, title, artistsText, coverUrl, thumbnail, localPath }
//   bpm: real             - Current base BPM to display (rolls smoothly when changed)
//   camelot: string       - Optional Camelot key string (e.g. "9A"), shown as "Key 9A"
//   liveCommit: bool      - When true (default), clicking adjustments calls MusicMix.analysis.overrideTrackBpm
//   signal bpmChangedTo(real nextBpm)
//   signal closeRequested()
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

ColumnLayout {
    id: root

    property var track: null
    property real bpm: 120
    property string camelot: ""
    property bool liveCommit: true

    signal bpmChangedTo(real nextBpm)
    signal closeRequested()

    implicitWidth: 288
    spacing: 2

    function applyBpm(val) {
        const next = Math.round(Math.max(45, Math.min(220, Number(val) || 120)) * 10) / 10;
        root.bpm = next;
        root.bpmChangedTo(next);
        if (root.liveCommit && root.track?.videoId) {
            MusicMix.analysis.overrideTrackBpm(String(root.track.videoId), String(root.track.localPath || ""), next, null);
        }
    }

    function fmtNum(v) {
        return MusicStyle.decimal(v);
    }

    // Track header: 44x44 cover, title + "Key 9A", close icon button
    RowLayout {
        Layout.fillWidth: true
        spacing: 12

        MusicCover {
            Layout.preferredWidth: 44
            Layout.preferredHeight: 44
            size: 44
            url: String(root.track?.coverUrl || root.track?.thumbnail || "")
            radius: MusicStyle.radiusSmall
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 1

            MusicText {
                Layout.fillWidth: true
                text: String(root.track?.title || Translation.tr("Track"))
                font.pixelSize: 16
                font.weight: 700
                color: MusicStyle.colOnSurface
                elide: Text.ElideRight
            }

            MusicText {
                Layout.fillWidth: true
                visible: root.camelot.length > 0
                text: Translation.tr("Key %1").arg(root.camelot)
                font.pixelSize: 13
                font.weight: 450
                color: MusicStyle.colSubtext
                elide: Text.ElideRight
            }
        }

        MusicIconButton {
            kind: "text-neutral"
            size: 32
            iconPx: 20
            symbol: "close"
            label: Translation.tr("Close")
            onClicked: root.closeRequested()
        }
    }

    // Big BPM readout with rolling transition
    Item {
        Layout.fillWidth: true
        Layout.preferredHeight: 80
        Layout.topMargin: 0

        RowLayout {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8

            Item {
                id: rollClip
                Layout.preferredWidth: bpmNumText.implicitWidth
                Layout.preferredHeight: 74
                clip: true

                property int displayedBpm: Math.round(root.bpm)
                property int rollDir: 1
                property real rollOffset: 0
                property real rollAlpha: 1

                onDisplayedBpmChanged: {
                    if (!MusicStyle.animate) {
                        rollOffset = 0;
                        rollAlpha = 1;
                        return;
                    }
                    rollAnim.restart();
                }

                Connections {
                    target: root
                    function onBpmChanged() {
                        const next = Math.round(root.bpm);
                        if (next !== rollClip.displayedBpm) {
                            rollClip.rollDir = next >= rollClip.displayedBpm ? 1 : -1;
                            rollClip.displayedBpm = next;
                        }
                    }
                }

                ParallelAnimation {
                    id: rollAnim
                    NumberAnimation {
                        target: rollClip
                        property: "rollOffset"
                        from: rollClip.rollDir * 18
                        to: 0
                        duration: MusicStyle.motionFast.duration
                        easing.type: Easing.OutCubic
                    }
                    NumberAnimation {
                        target: rollClip
                        property: "rollAlpha"
                        from: 0.25
                        to: 1
                        duration: MusicStyle.motionFast.duration
                        easing.type: Easing.OutCubic
                    }
                }

                MusicText {
                    id: bpmNumText
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.verticalCenterOffset: rollClip.rollOffset
                    opacity: rollClip.rollAlpha
                    text: String(rollClip.displayedBpm)
                    font.pixelSize: 64
                    font.letterSpacing: -2
                    axes: MusicStyle.axesMixNumber
                    font.features: MusicStyle.tabular
                    color: MusicStyle.colOnSurface
                }
            }

            MusicText {
                Layout.alignment: Qt.AlignBottom
                Layout.bottomMargin: 12
                text: Translation.tr("base BPM")
                font.pixelSize: 15
                font.weight: 650
                color: MusicStyle.colSubtext
            }

            Item { Layout.fillWidth: true }
        }
    }

    // 2x3 adjustment grid: 3px gaps, 16px outer corners, 6px inner corners
    GridLayout {
        Layout.fillWidth: true
        columns: 3
        rowSpacing: MusicStyle.mixGroupGap
        columnSpacing: MusicStyle.mixGroupGap

        Repeater {
            model: [
                { label: "−1",                          delta: -1,   factor: 0,       tl: 16, tr: 6,  br: 6,  bl: 6  },
                { label: "+1",                          delta: 1,    factor: 0,       tl: 6,  tr: 6,  br: 6,  bl: 6  },
                { label: "× " + root.fmtNum(1.5),       delta: 0,    factor: 1.5,     tl: 6,  tr: 16, br: 6,  bl: 6  },
                { label: "÷ " + root.fmtNum(1.5),       delta: 0,    factor: 1 / 1.5, tl: 6,  tr: 6,  br: 6,  bl: 16 },
                { label: "× 2",                         delta: 0,    factor: 2.0,     tl: 6,  tr: 6,  br: 6,  bl: 6  },
                { label: "÷ 2",                         delta: 0,    factor: 0.5,     tl: 6,  tr: 6,  br: 16, bl: 6  }
            ]
            delegate: RippleButton {
                required property var modelData
                Layout.fillWidth: true
                Layout.preferredHeight: 44
                topLeftRadius: modelData.tl
                topRightRadius: modelData.tr
                bottomRightRadius: modelData.br
                bottomLeftRadius: modelData.bl
                colBackground: MusicStyle.colLayer2
                colBackgroundHover: MusicStyle.colLayer2Hover
                colRipple: MusicStyle.colLayer2Active
                Accessible.name: modelData.label
                onClicked: {
                    if (modelData.delta !== 0) root.applyBpm(root.bpm + modelData.delta);
                    else root.applyBpm(root.bpm * modelData.factor);
                }
                contentItem: MusicText {
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    text: modelData.label
                    font.pixelSize: 15
                    font.weight: 650
                    color: MusicStyle.colOnSurface
                }
            }
        }
    }

    // Scope line with music_note icon
    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: 10
        spacing: 6

        MusicIcon {
            symbol: "music_note"
            filled: MusicStyle.mixIconFilled
            size: 18
            color: MusicStyle.colSubtext
            Layout.alignment: Qt.AlignVCenter
        }

        MusicText {
            Layout.fillWidth: true
            text: Translation.tr("Applies to this song everywhere in the app")
            font.pixelSize: 13
            font.weight: 600
            color: MusicStyle.colSubtext
            wrapMode: Text.WordWrap
        }
    }
}
