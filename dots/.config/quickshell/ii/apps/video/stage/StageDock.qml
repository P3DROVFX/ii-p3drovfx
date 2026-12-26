pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common.video
import qs.modules.common.widgets
import qs.services
import qs.video

Item {
    id: root

    property var session: null
    property real layoutWidth: width
    signal menuRequested(real globalX, real globalY)

    readonly property var engine: root.session ? root.session.engine : null
    readonly property real position: root.session ? root.session.position : 0
    readonly property real duration: root.session ? root.session.duration : 0
    readonly property real buffered: root.session ? root.session.buffered : 0
    readonly property bool isPlaying: root.session ? root.session.isPlaying : false
    readonly property bool isEnded: root.session ? root.session.isEnded : false
    readonly property bool showRemaining: Boolean(VideoStore.opt("showRemaining"))
    readonly property real speed: root.engine ? Number(root.engine.speed || 1) : 1
    readonly property bool subVisible: root.engine ? Boolean(root.engine.subtitlesVisible) : false
    readonly property bool loopFile: root.engine ? Boolean(root.engine.loopFile) : false
    readonly property bool isError: root.session ? root.session.isError : false
    readonly property bool hasMedia: !root.isError && root.duration > 0
    readonly property bool isCompactRow: root.layoutWidth < 480
    readonly property bool isNarrow: root.layoutWidth < 720
    readonly property bool isMedium: root.layoutWidth < 900

    readonly property real dockWidth: Math.min(1320, root.width)
    implicitWidth: dockWidth
    implicitHeight: root.isCompactRow ? 56 : (52 + 3 + 76)

    readonly property string speedLabel: {
        const s = Math.round(root.speed * 100) / 100;
        return String(s).replace(/\.00$/, "") + "×";
    }

    // Compact single row (< 480 px)
    Rectangle {
        visible: root.isCompactRow
        anchors.centerIn: parent
        width: root.dockWidth
        height: 56
        radius: VideoStyle.radiusVeryLarge
        color: VideoStyle.colBar

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 8
            anchors.rightMargin: 8
            spacing: 4

            VideoPlayButton {
                playing: root.isPlaying
                replay: root.isEnded
                buttonWidth: 48
                buttonHeight: 40
                iconSize: 24
                onClicked: if (root.session) root.session.togglePlay()
            }

            VideoSeekBar {
                Layout.fillWidth: true
                enabled: root.hasMedia
                position: root.hasMedia ? root.position : 0
                duration: root.hasMedia ? root.duration : 0
                buffered: root.hasMedia ? root.buffered : 0
                playing: root.hasMedia && root.isPlaying
                wavy: VideoStore.opt("progressStyle") !== "flat"
                showPreview: Boolean(VideoStore.opt("seekPreview"))
                previewSource: root.session ? root.session.currentPath : ""
                frameSource: root.engine
                stepShort: Number(VideoStore.opt("seekShort") || 5)
                stepLong: Number(VideoStore.opt("seekLong") || 30)
                gapColor: VideoStyle.colBar
                onCommitted: s => { if (root.session) root.session.seekTo(s); }
            }

            VideoIconButton {
                size: 40
                iconName: VideoStore.fullscreen ? "fullscreen_exit" : "fullscreen"
                tooltipText: Translation.tr("Fullscreen (F)")
                onClicked: if (root.session) root.session.toggleFullscreen()
            }
        }
    }

    // Standard two-surface grouped dock (>= 480 px)
    Column {
        visible: !root.isCompactRow
        anchors.centerIn: parent
        width: root.dockWidth
        spacing: 3

        // Upper surface: elapsed time, seek bar, remaining/total
        Rectangle {
            id: upperBar
            width: parent.width
            height: 52
            topLeftRadius: VideoStyle.radiusVeryLarge
            topRightRadius: VideoStyle.radiusVeryLarge
            bottomLeftRadius: VideoStyle.roundingScale === 0 ? 0 : 6
            bottomRightRadius: VideoStyle.roundingScale === 0 ? 0 : 6
            color: VideoStyle.colBar

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 20
                anchors.rightMargin: 16
                spacing: 12

                StyledText {
                    text: root.hasMedia ? VideoStyle.formatTime(root.position, root.duration >= 3600) : "–:––"
                    font.family: VideoStyle.family
                    font.pixelSize: 20
                    font.variableAxes: VideoStyle.axesDigits
                    color: root.hasMedia ? VideoStyle.colText : VideoStyle.colSubtext
                }

                VideoSeekBar {
                    Layout.fillWidth: true
                    enabled: root.hasMedia
                    position: root.hasMedia ? root.position : 0
                    duration: root.hasMedia ? root.duration : 0
                    buffered: root.hasMedia ? root.buffered : 0
                    chapters: (root.engine && root.engine.chapters) ? root.engine.chapters : []
                    loopA: (root.engine && root.engine.loopA !== undefined) ? root.engine.loopA : -1
                    loopB: (root.engine && root.engine.loopB !== undefined) ? root.engine.loopB : -1
                    playing: root.hasMedia && root.isPlaying
                    wavy: VideoStore.opt("progressStyle") !== "flat"
                    showPreview: Boolean(VideoStore.opt("seekPreview"))
                    previewSource: root.session ? root.session.currentPath : ""
                frameSource: root.engine
                    stepShort: Number(VideoStore.opt("seekShort") || 5)
                    stepLong: Number(VideoStore.opt("seekLong") || 30)
                    gapColor: VideoStyle.colBar
                    onScrubbed: s => {
                        if (root.engine && root.duration > 0)
                            root.engine.seekKeyframe(s);
                    }
                    onCommitted: s => {
                        if (root.session)
                            root.session.seekTo(s);
                    }
                }

                AbstractButton {
                    hoverEnabled: root.hasMedia
                    enabled: root.hasMedia
                    implicitWidth: endTimeText.implicitWidth + 12
                    implicitHeight: 34
                    onClicked: VideoStore.set("showRemaining", !root.showRemaining)

                    HoverHandler {
                        cursorShape: parent.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    }

                    background: Rectangle {
                        radius: VideoStyle.pill(height)
                        color: parent.hovered ? VideoStyle.colPlainHover : "transparent"

                        Behavior on color {
                            enabled: !VideoStyle.reducedMotion
                            ColorAnimation {
                                duration: VideoStyle.durationFast
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: VideoStyle.curveFast
                            }
                        }
                    }
                    contentItem: StyledText {
                        id: endTimeText
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: !root.hasMedia
                            ? "–:––"
                            : (root.showRemaining && root.duration > 0
                                ? "−" + VideoStyle.formatTime(Math.max(0, root.duration - root.position), root.duration >= 3600)
                                : VideoStyle.formatTime(root.duration, root.duration >= 3600))
                        font.family: VideoStyle.family
                        font.pixelSize: 20
                        font.variableAxes: VideoStyle.axesDigits
                        color: VideoStyle.colSubtext
                    }
                }
            }
        }

        // Lower surface: transport + volume (left), tools (right)
        Rectangle {
            id: lowerBar
            width: parent.width
            height: 76
            topLeftRadius: VideoStyle.roundingScale === 0 ? 0 : 6
            topRightRadius: VideoStyle.roundingScale === 0 ? 0 : 6
            bottomLeftRadius: VideoStyle.radiusVeryLarge
            bottomRightRadius: VideoStyle.radiusVeryLarge
            color: VideoStyle.colBar

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                spacing: 16

                // Left cluster: transport
                Row {
                    spacing: 4
                    Layout.alignment: Qt.AlignVCenter

                    VideoIconButton {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !root.isNarrow
                        size: 44
                        iconName: "skip_previous"
                        enabled: root.hasMedia && (VideoQueue.canPrevious || root.position > 5)
                        tooltipText: Translation.tr("Previous (Shift+N)")
                        onClicked: if (root.session) root.session.playPrevious()
                    }

                    VideoIconButton {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !root.isMedium
                        size: 44
                        iconName: "replay_10"
                        enabled: root.hasMedia
                        tooltipText: Translation.tr("Back 10 s (J)")
                        onClicked: if (root.session) root.session.seekBy(-Number(VideoStore.opt("seekButton") || 10))
                    }

                    VideoPlayButton {
                        anchors.verticalCenter: parent.verticalCenter
                        playing: root.isPlaying
                        replay: root.isEnded
                        enabled: !root.isError
                        buttonWidth: 72
                        buttonHeight: 56
                        iconSize: 30
                        onClicked: if (root.session) root.session.togglePlay()
                    }

                    VideoIconButton {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !root.isMedium
                        size: 44
                        iconName: "forward_10"
                        enabled: root.hasMedia
                        tooltipText: Translation.tr("Forward 10 s (L)")
                        onClicked: if (root.session) root.session.seekBy(Number(VideoStore.opt("seekButton") || 10))
                    }

                    VideoIconButton {
                        anchors.verticalCenter: parent.verticalCenter
                        size: 44
                        iconName: "skip_next"
                        enabled: VideoQueue.canNext
                        tooltipText: Translation.tr("Next (N)")
                        onClicked: if (root.session) root.session.playNext()
                    }
                }

                // Volume cluster
                VideoVolume {
                    Layout.alignment: Qt.AlignVCenter
                    volume: root.engine ? Number(root.engine.volume || 0) : 100
                    volumeMax: root.engine ? Number(root.engine.volumeMax || 100) : 100
                    muted: root.engine ? Boolean(root.engine.muted) : false
                    compact: root.isNarrow
                    forceExpanded: root.layoutWidth >= 900
                    buttonSize: 44
                    sliderWidth: 96
                    onVolumeEdited: v => { if (root.session) root.session.setVolume(v); }
                    onMutedEdited: m => {
                        if (!root.engine)
                            return;
                        root.engine.muted = m;
                        VideoStore.set("muted", m);
                    }
                }

                Item { Layout.fillWidth: true }

                // Right cluster: subtitles, audio, speed, loop, fullscreen
                Row {
                    spacing: 4
                    Layout.alignment: Qt.AlignVCenter

                    VideoIconButton {
                        anchors.verticalCenter: parent.verticalCenter
                        size: 44
                        iconName: root.subVisible ? "subtitles" : "subtitles_off"
                        checked: VideoStore.sheet === "subtitles"
                        tooltipText: Translation.tr("Subtitles (V)")
                        onClicked: if (root.session) root.session.toggleSheet("subtitles")
                    }

                    VideoIconButton {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !root.isNarrow
                        size: 44
                        iconName: "audiotrack"
                        checked: VideoStore.sheet === "audio"
                        tooltipText: Translation.tr("Audio tracks (A)")
                        onClicked: if (root.session) root.session.toggleSheet("audio")
                    }

                    AbstractButton {
                        id: speedBtn
                        anchors.verticalCenter: parent.verticalCenter
                        hoverEnabled: true
                        implicitHeight: 44
                        implicitWidth: Math.max(54, speedText.implicitWidth + 24)
                        onClicked: if (root.session) root.session.cycleSpeed()

                        HoverHandler {
                            cursorShape: speedBtn.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                        }

                        background: Rectangle {
                            radius: speedBtn.hovered ? VideoStyle.activeSquare(height) : VideoStyle.pill(height)
                            color: speedBtn.down
                                ? VideoStyle.colSecondaryContainerActive
                                : (speedBtn.hovered ? VideoStyle.colSecondaryContainerHover : VideoStyle.colSecondaryContainer)
                            scale: VideoStyle.reducedMotion ? 1.0 : (speedBtn.down ? 0.95 : 1.0)

                            Behavior on radius {
                                enabled: !VideoStyle.reducedMotion
                                NumberAnimation {
                                    duration: VideoStyle.durationDefault
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: VideoStyle.curveDefault
                                }
                            }
                            Behavior on color {
                                enabled: !VideoStyle.reducedMotion
                                ColorAnimation {
                                    duration: VideoStyle.durationFast
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: VideoStyle.curveFast
                                }
                            }
                            Behavior on scale {
                                enabled: !VideoStyle.reducedMotion
                                NumberAnimation {
                                    duration: VideoStyle.durationSmall
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: VideoStyle.curveSmall
                                }
                            }
                        }
                        contentItem: StyledText {
                            id: speedText
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            text: root.speedLabel
                            font.family: VideoStyle.family
                            font.pixelSize: 15
                            font.variableAxes: VideoStyle.axesStrong
                            color: VideoStyle.colOnSecondaryContainer
                        }

                        WheelHandler {
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                            onWheel: event => {
                                if (root.session)
                                    root.session.adjustSpeed(event.angleDelta.y > 0 ? 0.05 : -0.05);
                                event.accepted = true;
                            }
                        }
                        TapHandler {
                            acceptedButtons: Qt.RightButton
                            onTapped: {
                                if (root.session)
                                    root.session.toggleSheet("playback");
                            }
                        }
                    }

                    VideoIconButton {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !root.isMedium
                        size: 44
                        iconName: root.loopFile ? "repeat_one_on" : "repeat"
                        checked: root.loopFile
                        tooltipText: Translation.tr("Repeat video (R)")
                        onClicked: if (root.session) root.session.toggleLoop()
                    }

                    VideoIconButton {
                        anchors.verticalCenter: parent.verticalCenter
                        size: 44
                        iconName: VideoStore.fullscreen ? "fullscreen_exit" : "fullscreen"
                        tooltipText: Translation.tr("Fullscreen (F)")
                        onClicked: if (root.session) root.session.toggleFullscreen()
                    }
                }
            }
        }
    }
}
