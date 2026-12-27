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
    property bool muteLow: false
    property bool muteMid: false
    property bool muteHigh: false
    property real savedLow: 1.0
    property real savedMid: 1.0
    property real savedHigh: 1.0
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
    readonly property bool isDirty: root.muteLow || root.muteMid || root.muteHigh
        || MusicMix.playback.liveFxPad !== "none"
        || Math.abs(MusicMix.playback.liveFilter) >= 0.01
        || Math.abs(MusicMix.playback.liveTempoScale - 1.0) >= 0.005
        || Math.abs(MusicMix.playback.liveEqLow - 1.0) >= 0.01
        || Math.abs(MusicMix.playback.liveEqMid - 1.0) >= 0.01
        || Math.abs(MusicMix.playback.liveEqHigh - 1.0) >= 0.01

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

    function toggleBandMute(band: string): void {
        if (band === "lo") {
            if (!root.muteLow) {
                root.savedLow = MusicMix.playback.liveEqLow > 0.02 ? MusicMix.playback.liveEqLow : 1.0;
                root.muteLow = true;
                MusicMix.playback.setLiveControl({ eqLow: 0.0 });
            } else {
                root.muteLow = false;
                MusicMix.playback.setLiveControl({ eqLow: root.savedLow });
            }
        } else if (band === "mi") {
            if (!root.muteMid) {
                root.savedMid = MusicMix.playback.liveEqMid > 0.02 ? MusicMix.playback.liveEqMid : 1.0;
                root.muteMid = true;
                MusicMix.playback.setLiveControl({ eqMid: 0.0 });
            } else {
                root.muteMid = false;
                MusicMix.playback.setLiveControl({ eqMid: root.savedMid });
            }
        } else if (band === "hi") {
            if (!root.muteHigh) {
                root.savedHigh = MusicMix.playback.liveEqHigh > 0.02 ? MusicMix.playback.liveEqHigh : 1.0;
                root.muteHigh = true;
                MusicMix.playback.setLiveControl({ eqHigh: 0.0 });
            } else {
                root.muteHigh = false;
                MusicMix.playback.setLiveControl({ eqHigh: root.savedHigh });
            }
        }
    }

    function setBandValue(band: string, value: real): void {
        if (band === "lo") {
            root.muteLow = false;
            MusicMix.playback.setLiveControl({ eqLow: value });
        } else if (band === "mi") {
            root.muteMid = false;
            MusicMix.playback.setLiveControl({ eqMid: value });
        } else if (band === "hi") {
            root.muteHigh = false;
            MusicMix.playback.setLiveControl({ eqHigh: value });
        }
    }

    function releaseAll(): void {
        root.muteLow = false;
        root.muteMid = false;
        root.muteHigh = false;
        root.savedLow = 1.0;
        root.savedMid = 1.0;
        root.savedHigh = 1.0;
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

    Rectangle {
        anchors.fill: parent
        color: MusicStyle.colBackground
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
                Layout.preferredHeight: root.isNarrow ? 290 : 336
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
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentWidth: width
                contentHeight: root.isNarrow ? bodyCol.implicitHeight : height
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                interactive: root.isNarrow || contentHeight > height + 1

                ColumnLayout {
                    id: bodyCol
                    width: parent.width
                    height: root.isNarrow ? implicitHeight : Math.max(implicitHeight, parent.height)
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

                            // 3-column desktop grid (340 | flex | 440) or vertical stack on narrow.
                            Loader {
                                Layout.fillWidth: true
                                Layout.fillHeight: !root.isNarrow
                                Layout.preferredHeight: root.isNarrow && item ? item.implicitHeight : 320
                                sourceComponent: root.isNarrow ? narrowControlsComp : wideControlsComp
                            }

                            // Footer
                            Item {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 44

                                Row {
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 6

                                    MusicIcon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        symbol: "sensors"
                                        size: 18
                                        filled: MusicStyle.mixIconFilled
                                        color: MusicStyle.colSubtext
                                    }

                                    MusicText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: Translation.tr("Live only. Nothing here is saved")
                                        font.pixelSize: 13
                                        font.weight: 600
                                        color: MusicStyle.colSubtext
                                    }
                                }

                                AbstractButton {
                                    id: resetBtn
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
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
                muteLow: root.muteLow
                muteMid: root.muteMid
                muteHigh: root.muteHigh
                onToggleMute: band => root.toggleBandMute(band)
                onValueEdited: (band, value) => root.setBandValue(band, value)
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
                muteLow: root.muteLow
                muteMid: root.muteMid
                muteHigh: root.muteHigh
                onToggleMute: band => root.toggleBandMute(band)
                onValueEdited: (band, value) => root.setBandValue(band, value)
            }
            MixDeskSliders {
                Layout.fillWidth: true
                Layout.preferredHeight: 290
                baseBpmA: root.baseBpmA
            }
            MixDeskFxPads {
                Layout.fillWidth: true
                Layout.preferredHeight: 300
            }
        }
    }
}
