pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services

Rectangle {
    id: root

    property var player: null
    property bool fullscreen: false
    property bool canOpenExternally: false
    property bool wavy: true
    property string previewSource: ""
    property var speeds: [0.5, 0.75, 1, 1.25, 1.5, 2]
    property int density: -1 // -1 = auto from width; 0=minimal, 1=+speed, 2=+loop, 3=+skip

    signal fullscreenRequested()
    signal openExternallyRequested()
    signal volumeEdited(real volume)
    signal mutedEdited(bool muted)
    signal interactingChanged(bool interacting)

    readonly property int effectiveDensity: {
        if (root.density >= 0)
            return root.density;
        if (root.width >= 620)
            return 3;
        if (root.width >= 540)
            return 2;
        if (root.width >= 460)
            return 1;
        return 0;
    }
    readonly property bool showSkip: root.effectiveDensity >= 3
    readonly property bool showLoop: root.effectiveDensity >= 2
    readonly property bool showSpeed: root.effectiveDensity >= 1
    readonly property bool showTotalTime: root.effectiveDensity >= 1
    readonly property bool showInlineVolume: root.width >= 720

    property bool volumePopupOpen: false

    readonly property var eng: root.player?.engine ?? null
    readonly property bool isPlaying: Boolean(root.eng?.playing ?? false)
    readonly property real pos: Number(root.eng?.position ?? 0)
    readonly property real dur: Number(root.eng?.duration ?? 0)
    readonly property real buf: Number(root.eng?.buffered ?? 0)
    readonly property real vol: Number(root.eng?.volume ?? 100)
    readonly property real volMax: Number(root.eng?.volumeMax ?? 100)
    readonly property bool isMuted: Boolean(root.eng?.muted ?? false)
    readonly property real curSpeed: Number(root.eng?.speed ?? 1)
    readonly property bool isLoop: Boolean(root.eng?.loopFile ?? false)
    readonly property var chapterList: root.eng?.chapters ?? []
    readonly property real loopAVal: Number(root.eng?.loopA ?? -1)
    readonly property real loopBVal: Number(root.eng?.loopB ?? -1)
    readonly property bool _interacting: barHover.hovered || seekBar.dragging || root.volumePopupOpen

    on_InteractingChanged: root.interactingChanged(root._interacting)
    onShowInlineVolumeChanged: if (root.showInlineVolume) root.volumePopupOpen = false

    implicitHeight: VideoStyle.compactBarHeight
    implicitWidth: 640
    radius: VideoStyle.pill(height)
    color: VideoStyle.colBar

    HoverHandler {
        id: barHover
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 8
        anchors.rightMargin: 12
        spacing: 6

        VideoPlayButton {
            playing: root.isPlaying
            onClicked: {
                if (root.eng)
                    root.eng.togglePause();
            }
        }

        VideoIconButton {
            visible: root.showSkip
            size: 40
            iconName: "replay_10"
            iconSize: 24
            tooltipText: Translation.tr("Back 10s (J)")
            onClicked: {
                if (root.eng)
                    root.eng.seekRelative(-10);
            }
        }

        VideoIconButton {
            visible: root.showSkip
            size: 40
            iconName: "forward_10"
            iconSize: 24
            tooltipText: Translation.tr("Forward 10s (L)")
            onClicked: {
                if (root.eng)
                    root.eng.seekRelative(10);
            }
        }

        Row {
            Layout.alignment: Qt.AlignVCenter
            Layout.leftMargin: 4
            Layout.rightMargin: 6
            spacing: 4

            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                text: VideoStyle.formatTime(root.pos, root.dur >= 3600)
                font.family: VideoStyle.family
                font.pixelSize: 22
                font.variableAxes: VideoStyle.axesDigits
                color: VideoStyle.colText
            }
            StyledText {
                visible: root.showTotalTime
                anchors.verticalCenter: parent.verticalCenter
                text: "/ " + VideoStyle.formatTime(root.dur, root.dur >= 3600)
                font.family: VideoStyle.family
                font.pixelSize: 15
                font.variableAxes: VideoStyle.axesText
                color: VideoStyle.colSubtext
            }
        }

        VideoSeekBar {
            id: seekBar
            Layout.fillWidth: true
            Layout.minimumWidth: 120
            position: root.pos
            duration: root.dur
            buffered: root.buf
            chapters: root.chapterList
            loopA: root.loopAVal
            loopB: root.loopBVal
            playing: root.isPlaying
            wavy: root.wavy
            previewSource: root.previewSource
            frameSource: root.eng
            gapColor: VideoStyle.colBar
            onScrubbed: s => {
                if (root.eng)
                    root.eng.seekKeyframe(s);
            }
            onCommitted: s => {
                if (root.eng)
                    root.eng.seek(s);
            }
        }

        // Inline volume when there is enough room (>= 720 px)
        VideoVolume {
            visible: root.showInlineVolume
            volume: root.vol
            volumeMax: root.volMax
            muted: root.isMuted
            buttonSize: 38
            sliderWidth: 68
            onVolumeEdited: v => {
                if (root.eng)
                    root.eng.volume = v;
                root.volumeEdited(v);
            }
            onMutedEdited: m => {
                if (root.eng)
                    root.eng.muted = m;
                root.mutedEdited(m);
            }
        }

        // Compact volume button with floating popup when narrow
        VideoIconButton {
            id: volPopupBtn
            visible: !root.showInlineVolume
            size: 38
            iconSize: 20
            checked: root.volumePopupOpen
            iconName: (root.isMuted || root.vol <= 0.5)
                ? "volume_off"
                : (root.vol < 50 ? "volume_down" : "volume_up")
            tooltipText: Translation.tr("Volume")
            onClicked: root.volumePopupOpen = !root.volumePopupOpen

            Popup {
                id: volPopup
                parent: volPopupBtn
                visible: !root.showInlineVolume && root.volumePopupOpen
                x: Math.round((volPopupBtn.width - width) / 2)
                y: -height - 10
                padding: 10
                closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
                onClosed: root.volumePopupOpen = false
                enter: Transition {
                    ParallelAnimation {
                        NumberAnimation {
                            property: "opacity"
                            from: 0; to: 1
                            duration: VideoStyle.durationEnter
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: VideoStyle.curveEnter
                        }
                        NumberAnimation {
                            property: "scale"
                            from: 0.9; to: 1
                            duration: VideoStyle.durationSmall
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: VideoStyle.curveSmall
                        }
                    }
                }
                exit: Transition {
                    ParallelAnimation {
                        NumberAnimation {
                            property: "opacity"
                            to: 0
                            duration: VideoStyle.durationExit
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: VideoStyle.curveExit
                        }
                        NumberAnimation {
                            property: "scale"
                            to: 0.92
                            duration: VideoStyle.durationExit
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: VideoStyle.curveExit
                        }
                    }
                }

                background: Rectangle {
                    radius: VideoStyle.pill(height)
                    color: VideoStyle.colPill
                }

                contentItem: VideoVolume {
                    volume: root.vol
                    volumeMax: root.volMax
                    muted: root.isMuted
                    forceExpanded: true
                    buttonSize: 34
                    sliderWidth: 96
                    onVolumeEdited: v => {
                        if (root.eng)
                            root.eng.volume = v;
                        root.volumeEdited(v);
                    }
                    onMutedEdited: m => {
                        if (root.eng)
                            root.eng.muted = m;
                        root.mutedEdited(m);
                    }
                }
            }
        }

        // Speed cycle pill
        AbstractButton {
            id: speedBtn
            visible: root.showSpeed
            implicitWidth: 54
            implicitHeight: 38
            hoverEnabled: true
            focusPolicy: Qt.TabFocus
            onClicked: {
                if (!root.eng || !root.speeds.length)
                    return;
                let idx = 0;
                let bestDiff = 999;
                for (let i = 0; i < root.speeds.length; i++) {
                    const d = Math.abs(root.speeds[i] - root.curSpeed);
                    if (d < bestDiff) {
                        bestDiff = d;
                        idx = i;
                    }
                }
                const next = root.speeds[(idx + 1) % root.speeds.length];
                root.eng.speed = next;
            }
            background: Rectangle {
                radius: speedBtn.hovered ? VideoStyle.activeSquare(height) : VideoStyle.pill(height)
                color: speedBtn.down
                    ? VideoStyle.colSecondaryContainerActive
                    : (speedBtn.hovered || speedBtn.activeFocus
                        ? VideoStyle.colSecondaryContainerHover
                        : VideoStyle.colSecondaryContainer)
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
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                text: root.curSpeed + "×"
                font.family: VideoStyle.family
                font.pixelSize: 14
                font.variableAxes: VideoStyle.axesStrong
                color: VideoStyle.colOnSecondaryContainer
            }
            Loader {
                active: speedBtn.hovered && !speedBtn.down
                sourceComponent: VideoToolTip {
                    target: speedBtn
                    active: speedBtn.hovered && !speedBtn.down
                    text: Translation.tr("Playback speed")
                    side: "auto"
                    delay: 350
                }
            }
            HoverHandler {
                cursorShape: Qt.PointingHandCursor
            }
        }

        VideoIconButton {
            visible: root.showLoop
            size: 38
            iconSize: 20
            iconName: "repeat"
            checked: root.isLoop
            tooltipText: Translation.tr("Repeat")
            onClicked: {
                if (root.eng)
                    root.eng.loopFile = !root.eng.loopFile;
            }
        }

        VideoIconButton {
            size: 38
            iconSize: 21
            iconName: root.fullscreen ? "fullscreen_exit" : "fullscreen"
            tooltipText: root.fullscreen ? Translation.tr("Exit fullscreen (F)") : Translation.tr("Fullscreen (F)")
            onClicked: root.fullscreenRequested()
        }

        VideoIconButton {
            visible: root.canOpenExternally
            size: 38
            iconSize: 20
            iconName: "open_in_new"
            tooltipText: Translation.tr("Open in ii Video")
            onClicked: root.openExternallyRequested()
        }
    }
}
