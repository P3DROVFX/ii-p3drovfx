pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.music

// Full-window Live Desk ("Mesa ao vivo"): two-colour split header, immediate mix style strip,
// 3-band EQ, filter & speed sliders, 6 latched FX pads, and Release everything footer.
Item {
    id: root

    property bool open: false
    signal closed()

    property string selectedPreset: "club_overlap"
    // Where a muted band was, per deck.
    property var savedBands: ({})
    property var nextTrack: null

    readonly property var curTrack: MusicPlayer.current
    readonly property var metaA: {
        void MusicMix.analysis.analysisVersion;
        return root.curTrack?.videoId ? MusicMix.analysis.analysisOf(root.curTrack.videoId) : null;
    }
    readonly property var metaB: {
        void MusicMix.analysis.analysisVersion;
        return root.nextTrack?.videoId ? MusicMix.analysis.analysisOf(root.nextTrack.videoId) : null;
    }
    readonly property real baseBpmA: Number(root.metaA?.bpm || 0)
    readonly property bool isNarrow: root.width < 960
    readonly property bool isDirty: MusicMix.playback.liveTouched

    property real enterProgress: 0.0

    anchors.fill: parent
    visible: enterProgress > 0.001 || open
    focus: open

    onOpenChanged: {
        if (open) {
            root.refreshNext();
            enterAnim.to = 1.0;
            enterAnim.duration = MusicStyle.motionEnter.duration;
            enterAnim.easing.type = MusicStyle.motionEnter.type;
            enterAnim.easing.bezierCurve = MusicStyle.motionEnter.bezierCurve;
            enterAnim.restart();
            root.forceActiveFocus();
        } else {
            enterAnim.to = 0.0;
            enterAnim.duration = MusicStyle.motionExit.duration;
            enterAnim.easing.type = MusicStyle.motionExit.type;
            enterAnim.easing.bezierCurve = MusicStyle.motionExit.bezierCurve;
            enterAnim.restart();
        }
    }

    NumberAnimation {
        id: enterAnim
        target: root
        property: "enterProgress"
        onStopped: {
            if (!root.open && root.enterProgress <= 0.001) {
                root.closed();
            }
        }
    }

    function refreshNext(): void {
        const nxt = MusicPlayer.currentIndex + 1;
        if (nxt < 0 || nxt >= MusicPlayer.queue.count) {
            root.nextTrack = null;
            return;
        }
        const row = MusicPlayer.queue.get(nxt);
        root.nextTrack = row ? {
            videoId: row.videoId,
            title: row.title,
            artistsText: row.artistsText || "",
            coverUrl: row.coverUrl || row.thumbnail || ""
        } : null;
    }

    function toggleBandMute(key: string): void {
        const live = MusicMix.playback;
        const slot = live.liveTarget + key;
        const value = live.liveShown[key];
        if (value > 0.01) root.savedBands[slot] = value;
        live.setLiveControl({ [key]: value > 0.01 ? 0.0 : (root.savedBands[slot] ?? 1.0) });
    }

    function releaseAll(): void {
        root.savedBands = {};
        MusicMix.playback.resetLiveControls();
    }

    Component.onCompleted: {
        root.refreshNext();
        if (root.open) root.enterProgress = MusicStyle.animate ? 0.0 : 1.0;
        if (root.open && MusicStyle.animate) {
            enterAnim.to = 1.0;
            enterAnim.duration = MusicStyle.motionEnter.duration;
            enterAnim.easing.type = MusicStyle.motionEnter.type;
            enterAnim.easing.bezierCurve = MusicStyle.motionEnter.bezierCurve;
            enterAnim.restart();
        }
    }

    Connections {
        target: MusicPlayer
        function onCurrentIndexChanged() { Qt.callLater(root.refreshNext); }
        function onQueueVersionChanged() { Qt.callLater(root.refreshNext); }
    }
    Connections {
        target: MusicPlayer.queue
        function onCountChanged() { Qt.callLater(root.refreshNext); }
        function onRowsMoved() { Qt.callLater(root.refreshNext); }
        function onDataChanged() { Qt.callLater(root.refreshNext); }
    }

    Keys.onEscapePressed: event => {
        MusicMix.playback.djDeckOpen = false;
        event.accepted = true;
    }

    Keys.onPressed: event => {
        if (event.key === Qt.Key_Space && MusicPlayer.hasTrack) {
            MusicPlayer.togglePlay();
            event.accepted = true;
        } else if (event.key === Qt.Key_Left && MusicPlayer.durationMs > 0) {
            MusicPlayer.seek(Math.max(0, MusicPlayer.positionMs - 5000));
            event.accepted = true;
        } else if (event.key === Qt.Key_Right && MusicPlayer.durationMs > 0) {
            MusicPlayer.seek(Math.min(MusicPlayer.durationMs, MusicPlayer.positionMs + 5000));
            event.accepted = true;
        }
    }

    Rectangle {
        anchors.fill: parent
        color: MusicStyle.colPage
        opacity: root.enterProgress
        transform: Translate { y: (1.0 - root.enterProgress) * Math.min(root.height, 140) }

        // Swallow clicks/wheel behind the desk.
        MouseArea {
            anchors.fill: parent
            z: -1
            acceptedButtons: Qt.AllButtons
            hoverEnabled: true
            onWheel: wheel => wheel.accepted = true
        }

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            MixDeskHeader {
                Layout.fillWidth: true
                Layout.preferredHeight: root.isNarrow ? 290 : Math.max(270, Math.min(336, root.height - 522))
                curTrack: root.curTrack
                nextTrack: root.nextTrack
                metaA: root.metaA
                metaB: root.metaB
                selectedPreset: root.selectedPreset
                compact: root.isNarrow
                onCloseRequested: MusicMix.playback.djDeckOpen = false
            }

            // Body: fixed fit on desktop (>= 960px), scrollable stacked layout on narrow windows.
            Flickable {
                id: body
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentWidth: width
                contentHeight: bodyCol.height
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                interactive: root.isNarrow || contentHeight > height + 1

                ColumnLayout {
                    id: bodyCol
                    width: parent.width
                    height: root.isNarrow ? implicitHeight : Math.max(implicitHeight, body.height)
                    spacing: 10

                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.topMargin: 12
                        Layout.leftMargin: 18
                        Layout.rightMargin: 18
                        Layout.bottomMargin: 8
                        implicitHeight: innerCol.implicitHeight

                        ColumnLayout {
                            id: innerCol
                            anchors.fill: parent
                            spacing: 10

                            MixDeskStyleStrip {
                                Layout.fillWidth: true
                                selectedPreset: root.selectedPreset
                                stacked: root.isNarrow
                                onPresetSelected: presetId => root.selectedPreset = presetId
                            }

                            MixDeskCrossfader {
                                Layout.fillWidth: true
                                stacked: root.isNarrow
                            }

                            // 3-column desktop grid (340 | flex | 440) or vertical stack on narrow.
                            Loader {
                                Layout.fillWidth: true
                                Layout.fillHeight: !root.isNarrow
                                Layout.preferredHeight: root.isNarrow && item ? item.implicitHeight : 320
                                sourceComponent: root.isNarrow ? narrowControlsComp : wideControlsComp
                            }

                            // Footer: live notice, transport seekbar with time pill, and Release everything.
                            GridLayout {
                                Layout.fillWidth: true
                                columns: root.isNarrow ? 2 : 3
                                columnSpacing: 14
                                rowSpacing: 8

                                RowLayout {
                                    Layout.row: root.isNarrow ? 1 : 0
                                    Layout.column: 0
                                    Layout.alignment: Qt.AlignVCenter
                                    spacing: 6

                                    MusicIcon {
                                        symbol: "sensors"
                                        size: 18
                                        filled: MusicStyle.mixIconFilled
                                        color: MusicStyle.colSubtext
                                    }

                                    MusicText {
                                        text: Translation.tr("Live only. Nothing here is saved")
                                        font.pixelSize: 13
                                        font.weight: 600
                                        color: MusicStyle.colSubtext
                                    }
                                }

                                RowLayout {
                                    Layout.row: 0
                                    Layout.column: root.isNarrow ? 0 : 1
                                    Layout.columnSpan: root.isNarrow ? 2 : 1
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 44
                                    spacing: 10

                                    MusicIconButton {
                                        symbol: MusicPlayer.isPlaying ? "pause" : "play_arrow"
                                        label: MusicPlayer.isPlaying ? Translation.tr("Pause") : Translation.tr("Play")
                                        kind: "filled"
                                        size: 40
                                        iconPx: 22
                                        busy: MusicPlayer.isLoading
                                        isEnabled: MusicPlayer.hasTrack
                                        onClicked: MusicPlayer.togglePlay()
                                    }

                                    MusicSeekBar {
                                        id: deskSeek
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 120
                                        Layout.preferredHeight: MusicStyle.playerSeekHeight
                                        positionMs: MusicPlayer.positionMs
                                        durationMs: MusicPlayer.durationMs
                                        mixMarkerMs: MusicMix.playback.active ? MusicMix.playback.nextMixStartMs : -1
                                        mixDurationMs: MusicMix.playback.active ? MusicMix.playback.nextMixDurationMs : 0
                                        playing: MusicPlayer.isPlaying && root.open
                                        showHandle: true
                                        onSeeked: ms => MusicPlayer.seek(ms)
                                    }

                                    Rectangle {
                                        Layout.alignment: Qt.AlignVCenter
                                        height: 30
                                        radius: 15
                                        implicitWidth: timePillText.implicitWidth + 20
                                        color: MusicStyle.colSecondaryContainer

                                        MusicText {
                                            id: timePillText
                                            anchors.centerIn: parent
                                            text: MusicStyle.formatTime(deskSeek.displayMs) + " / "
                                                + (MusicPlayer.durationMs > 0 ? MusicStyle.formatTime(MusicPlayer.durationMs) : "–:––")
                                            font.pixelSize: 12
                                            font.weight: 700
                                            font.features: MusicStyle.tabular
                                            color: MusicStyle.colOnSecondaryContainer
                                        }
                                    }
                                }

                                AbstractButton {
                                    id: resetBtn
                                    Layout.row: root.isNarrow ? 1 : 0
                                    Layout.column: root.isNarrow ? 1 : 2
                                    Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                                    height: 44
                                    implicitWidth: resetRow.implicitWidth + 32
                                    padding: 0
                                    hoverEnabled: true
                                    enabled: root.isDirty
                                    opacity: root.isDirty ? 1.0 : 0.38
                                    focusPolicy: Qt.TabFocus
                                    activeFocusOnTab: true
                                    Accessible.name: Translation.tr("Release everything")
                                    onClicked: root.releaseAll()

                                    Behavior on opacity { enabled: MusicStyle.animate; NumberAnimation { duration: 180 } }
                                    HoverHandler { cursorShape: resetBtn.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }

                                    background: Rectangle {
                                        radius: 22
                                        color: resetBtn.hovered && resetBtn.enabled
                                            ? MusicStyle.colSecondaryContainerHover
                                            : MusicStyle.colSecondaryContainer
                                        Behavior on color { enabled: MusicStyle.animate; ColorAnimation { duration: 150 } }
                                        MusicFocusRing { active: resetBtn.visualFocus; radiusValue: 22 }
                                    }

                                    contentItem: Item {
                                        Row {
                                            id: resetRow
                                            anchors.centerIn: parent
                                            spacing: 8
                                            MusicIcon {
                                                anchors.verticalCenter: parent.verticalCenter
                                                symbol: "restart_alt"
                                                size: 20
                                                filled: MusicStyle.mixIconFilled
                                                color: MusicStyle.colOnSecondaryContainer
                                            }
                                            MusicText {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: Translation.tr("Release everything")
                                                font.pixelSize: 14
                                                font.weight: 650
                                                color: MusicStyle.colOnSecondaryContainer
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    Component {
        id: wideControlsComp
        RowLayout {
            spacing: 10
            MixDeskEq {
                Layout.preferredWidth: 340
                Layout.fillHeight: true
                onToggleMute: key => root.toggleBandMute(key)
            }
            MixDeskSliders {
                Layout.fillWidth: true
                Layout.fillHeight: true
                baseBpmA: root.baseBpmA
            }
            MixDeskFxPads {
                Layout.preferredWidth: 440
                Layout.fillHeight: true
            }
        }
    }

    Component {
        id: narrowControlsComp
        ColumnLayout {
            spacing: 10
            MixDeskEq {
                Layout.fillWidth: true
                Layout.preferredHeight: 280
                onToggleMute: key => root.toggleBandMute(key)
            }
            MixDeskSliders {
                Layout.fillWidth: true
                Layout.preferredHeight: 290
                baseBpmA: root.baseBpmA
            }
            MixDeskFxPads {
                Layout.fillWidth: true
                Layout.preferredHeight: 340
            }
        }
    }
}
