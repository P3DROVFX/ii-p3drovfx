pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import QtQuick.Window
import qs.modules.common.widgets
import qs.services

Item {
    id: root

    property real position: 0
    property real duration: 0
    property real buffered: 0
    property var chapters: []
    property real loopA: -1
    property real loopB: -1
    property bool playing: false
    property bool wavy: true
    property string previewSource: ""
    property bool showPreview: true
    property real stepShort: 5
    property real stepLong: 30
    property color gapColor: VideoStyle.colBar
    // Engine with a frameReady() signal: the wave moves with the video's own frames, so
    // it adds no repaints. Without one (QtMultimedia, audio) a timer moves it.
    property var frameSource: null
    readonly property bool _frameDriven: root.frameSource !== null && root.frameSource !== undefined
        && root.frameSource.frameReady !== undefined && Number(root.frameSource.videoWidth ?? 0) > 0
    property real _lastWaveMs: 0

    signal scrubStarted()
    signal scrubbed(real s)
    signal committed(real s)

    implicitHeight: 40
    implicitWidth: 220
    activeFocusOnTab: enabled
    focus: false
    opacity: enabled ? 1.0 : 0.45

    Accessible.role: Accessible.Slider
    Accessible.name: Translation.tr("Seek")

    readonly property bool dragging: pointerArea.pressed
    readonly property bool hovered: hoverHandler.hovered
    readonly property real activePosition: root.dragging ? root._dragTime : root.position
    readonly property real progress: root.duration > 0 ? Math.max(0, Math.min(1, root.activePosition / root.duration)) : 0
    readonly property real bufferedFrac: root.duration > 0 ? Math.max(0, Math.min(1, root.buffered / root.duration)) : 0
    property real trackH: (root.hovered || root.dragging || root.activeFocus) ? 8 : 6
    property real handleW: root.dragging ? 6 : 4
    property real handleH: root.dragging ? 32 : 28
    readonly property real handleGap: 6
    readonly property real usableW: Math.max(0, root.width - 6)
    readonly property real thumbX: 3 + Math.round(root.progress * root.usableW)
    readonly property real waveLength: 28
    readonly property real waveTargetAmp: (root.wavy && root.playing && !root.dragging && root.enabled && !VideoStyle.reducedMotion) ? 3.0 : 0.0
    property real waveAmp: waveTargetAmp
    property real wavePhase: 0
    property real _dragTime: 0
    property real _hoverX: 0
    property real _lastPreviewAspect: 16 / 9

    readonly property bool _windowVisible: {
        const w = root.Window.window;
        if (!w)
            return true;
        return w.visible && w.visibility !== Window.Hidden && w.visibility !== Window.Minimized;
    }

    readonly property bool waveAnimating: root.visible && root.playing && root.wavy && root.waveAmp > 0.05 && !root.dragging && root.enabled && !VideoStyle.reducedMotion && root._windowVisible

    readonly property real playedEndX: root.thumbX - root.handleW / 2 - root.handleGap
    readonly property real playedWidth: Math.max(0, root.playedEndX - 3)

    function waveY(localX: real): real {
        const mid = waveClip.height / 2;
        if (root.waveAmp <= 0.05)
            return mid;
        const k = (Math.PI * 2) / root.waveLength;
        return mid + root.waveAmp * Math.sin((localX + root.wavePhase) * k);
    }

    Timer {
        id: waveTimer
        interval: 33
        repeat: true
        running: root.waveAnimating && !root._frameDriven
        onTriggered: {
            root.wavePhase = (root.wavePhase + 0.75) % root.waveLength;
        }
    }

    Connections {
        target: root._frameDriven ? root.frameSource : null
        enabled: root.waveAnimating
        function onFrameReady() {
            const now = Date.now();
            const dt = Math.min(66, Math.max(0, now - root._lastWaveMs));
            root._lastWaveMs = now;
            root.wavePhase = (root.wavePhase + dt * 0.0227) % root.waveLength;
        }
    }

    readonly property bool hasABLoop: root.duration > 0 && root.loopA >= 0 && root.loopB > root.loopA
    readonly property real hoverFrac: root.usableW > 0 ? Math.max(0, Math.min(1, (root._hoverX - 3) / root.usableW)) : 0
    readonly property real hoverTime: root.hoverFrac * root.duration
    readonly property bool previewIsLocal: {
        const s = root.previewSource;
        if (!s)
            return false;
        if (s.indexOf("file://") === 0)
            return true;
        return s.indexOf("://") === -1;
    }

    readonly property string hoverChapterTitle: {
        if (!root.chapters || root.chapters.length === 0 || root.duration <= 0)
            return "";
        const t = root.hoverTime;
        let title = "";
        for (let i = 0; i < root.chapters.length; i++) {
            const ch = root.chapters[i];
            if (ch && ch.time <= t)
                title = String(ch.title ?? "");
            else
                break;
        }
        return title;
    }

    Behavior on trackH {
        enabled: !VideoStyle.reducedMotion
        NumberAnimation {
            duration: VideoStyle.durationFast
            easing.type: Easing.BezierSpline
            easing.bezierCurve: VideoStyle.curveFast
        }
    }
    Behavior on handleW {
        enabled: !VideoStyle.reducedMotion
        NumberAnimation {
            duration: VideoStyle.durationSmall
            easing.type: Easing.BezierSpline
            easing.bezierCurve: VideoStyle.curveSmall
        }
    }
    Behavior on handleH {
        enabled: !VideoStyle.reducedMotion
        NumberAnimation {
            duration: VideoStyle.durationSmall
            easing.type: Easing.BezierSpline
            easing.bezierCurve: VideoStyle.curveSmall
        }
    }
    Behavior on waveAmp {
        enabled: !VideoStyle.reducedMotion
        NumberAnimation {
            duration: VideoStyle.durationDefault
            easing.type: Easing.BezierSpline
            easing.bezierCurve: VideoStyle.curveDefault
        }
    }

    // Subtle focus plate (no border/ring)
    Rectangle {
        visible: root.activeFocus
        anchors.fill: parent
        anchors.topMargin: 2
        anchors.bottomMargin: 2
        radius: VideoStyle.radiusSmall
        color: VideoStyle.colFocusFill
    }

    // A-B loop segment under the track
    Item {
        visible: root.hasABLoop
        x: 3 + Math.max(0, Math.min(1, root.loopA / Math.max(0.001, root.duration))) * root.usableW
        y: root.height - 4
        width: Math.max(2, (Math.max(0, Math.min(1, root.loopB / Math.max(0.001, root.duration))) - Math.max(0, Math.min(1, root.loopA / Math.max(0.001, root.duration)))) * root.usableW)
        height: 3

        Rectangle {
            anchors.fill: parent
            radius: 1.5
            color: VideoStyle.colTertiary
        }
        Rectangle {
            x: -1
            y: -2
            width: 3
            height: 7
            radius: 1.5
            color: VideoStyle.colTertiary
        }
        Rectangle {
            x: parent.width - 2
            y: -2
            width: 3
            height: 7
            radius: 1.5
            color: VideoStyle.colTertiary
        }
    }

    // Remaining track (separate rounded bar starting after handle gap)
    Rectangle {
        id: remainingTrack
        readonly property real startX: Math.min(root.width - 3, root.thumbX + root.handleW / 2 + root.handleGap)
        x: startX
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(0, (root.width - 3) - startX)
        height: root.trackH
        radius: height / 2
        color: VideoStyle.colTrack
        visible: width > 1

        // Buffered overlay inside remaining track
        Rectangle {
            readonly property real bufEndX: 3 + root.bufferedFrac * root.usableW
            visible: bufEndX > remainingTrack.x
            x: 0
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(0, Math.min(remainingTrack.width, bufEndX - remainingTrack.x))
            height: parent.height
            radius: height / 2
            color: VideoStyle.colBuffered
        }
    }

    // Played track: straight bar when flat, clipped precomputed Shape wave when wavy.
    Rectangle {
        visible: root.waveAmp <= 0.05 && width > 1
        x: 3
        anchors.verticalCenter: parent.verticalCenter
        width: root.playedWidth
        height: root.trackH
        radius: height / 2
        color: VideoStyle.colPrimary
    }

    Item {
        id: waveWrap
        visible: root.waveAmp > 0.05 && root.playedWidth > 1
        x: 3
        anchors.verticalCenter: parent.verticalCenter
        width: root.playedWidth
        height: 20

        Item {
            id: waveClip
            readonly property real pad: Math.min(root.trackH / 2, waveWrap.width / 2)
            x: pad
            y: 0
            width: Math.max(0, waveWrap.width - pad * 2)
            height: waveWrap.height
            clip: true

            Shape {
                id: waveShape
                x: -(root.wavePhase)
                y: 0
                width: Math.max(120, Math.ceil(root.width + root.waveLength * 2))
                height: waveClip.height
                preferredRendererType: Shape.CurveRenderer

                ShapePath {
                    fillColor: "transparent"
                    strokeColor: VideoStyle.colPrimary
                    strokeWidth: root.trackH
                    capStyle: ShapePath.RoundCap
                    joinStyle: ShapePath.RoundJoin

                    PathSvg {
                        path: {
                            const w = waveShape.width;
                            const mid = waveShape.height / 2;
                            const amp = root.waveAmp;
                            const wl = root.waveLength;
                            if (amp <= 0.05 || w <= 0)
                                return "";
                            const k = (Math.PI * 2) / wl;
                            let s = "";
                            for (let px = 0; px <= w; px += 4) {
                                const py = mid + amp * Math.sin(px * k);
                                s += (px === 0 ? "M" : "L") + px + " " + py.toFixed(2);
                            }
                            return s;
                        }
                    }
                }
            }
        }

        // Round end caps matching the wave's y position at both ends
        Rectangle {
            readonly property real capX: waveClip.x
            x: capX - width / 2
            y: root.waveY(0) - height / 2
            width: root.trackH
            height: root.trackH
            radius: height / 2
            color: VideoStyle.colPrimary
        }

        Rectangle {
            visible: waveClip.width > 0
            readonly property real capX: waveClip.x + waveClip.width
            x: capX - width / 2
            y: root.waveY(waveClip.width) - height / 2
            width: root.trackH
            height: root.trackH
            radius: height / 2
            color: VideoStyle.colPrimary
        }
    }

    // Chapter markers: 3 px gaps cut cleanly into the track, with round caps on played wave edges
    Repeater {
        model: root.duration > 0 ? root.chapters : []
        Item {
            required property var modelData
            readonly property real t: Number(modelData?.time ?? -1)
            readonly property real gapX: Math.round(3 + (t / root.duration) * root.usableW)
            readonly property bool inPlayedWave: root.waveAmp > 0.05 && gapX > (3 + root.trackH + 2) && gapX < (root.playedEndX - root.trackH - 2)
            visible: t > 0 && t < root.duration
            x: gapX - 1.5
            anchors.verticalCenter: parent.verticalCenter
            width: 3
            height: 20

            Rectangle {
                anchors.centerIn: parent
                width: 3
                height: Math.max(root.trackH + 4, Math.ceil(root.trackH + root.waveAmp * 2 + 4))
                color: root.gapColor
            }
            Rectangle {
                visible: parent.inPlayedWave
                x: -root.trackH / 2
                y: root.waveY(parent.gapX - 1.5 - waveWrap.x - waveClip.x) - height / 2
                width: root.trackH
                height: root.trackH
                radius: height / 2
                color: VideoStyle.colPrimary
            }
            Rectangle {
                visible: parent.inPlayedWave
                x: 3 - root.trackH / 2
                y: root.waveY(parent.gapX + 1.5 - waveWrap.x - waveClip.x) - height / 2
                width: root.trackH
                height: root.trackH
                radius: height / 2
                color: VideoStyle.colPrimary
            }
        }
    }

    // Handle bar
    Rectangle {
        x: Math.round(root.thumbX - width / 2)
        anchors.verticalCenter: parent.verticalCenter
        width: root.handleW
        height: root.handleH
        radius: width / 2
        color: VideoStyle.colPrimary
    }

    // Hover bubble with time, optional chapter title, and optional lazy SeekPreview
    readonly property bool _bubbleWanted: (root.hovered || root.dragging) && root.duration > 0
    property real _bubbleProgress: root._bubbleWanted ? 1.0 : 0.0
    Behavior on _bubbleProgress {
        enabled: !VideoStyle.reducedMotion
        NumberAnimation {
            duration: root._bubbleWanted ? VideoStyle.durationFast : Math.max(0, Math.round(VideoStyle.durationFast * 0.8))
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root._bubbleWanted ? VideoStyle.curveEnter : VideoStyle.curveExit
        }
    }

    Loader {
        id: bubbleLoader
        active: root._bubbleWanted || root._bubbleProgress > 0.01
        z: 10
        sourceComponent: Rectangle {
            id: bubble
            property bool _ready: false
            readonly property bool previewEnabled: root.showPreview && root.previewIsLocal && root.duration > 0 && VideoEngineSetup.state === "ready"
            readonly property real previewW: 224
            readonly property real previewH: Math.max(84, Math.min(240, Math.round(previewW / root._lastPreviewAspect)))
            readonly property bool showPreviewBox: previewEnabled && previewLoader.status !== Loader.Error
            width: Math.max(
                timeLabel.implicitWidth + 24,
                chapterLabel.visible ? Math.min(224, chapterLabel.implicitWidth + 24) : 0,
                showPreviewBox ? previewW + 12 : 0
            )
            height: bubbleCol.implicitHeight + 12
            radius: VideoStyle.radiusNormal
            color: VideoStyle.colPill
            opacity: root._bubbleProgress
            scale: VideoStyle.reducedMotion ? 1.0 : (0.9 + 0.1 * root._bubbleProgress)
            transformOrigin: Item.Bottom
            x: Math.max(0, Math.min(root.width - width, root._hoverX - width / 2))
            y: -height - 10
            Component.onCompleted: Qt.callLater(() => { bubble._ready = true; })
            Behavior on x {
                enabled: bubble._ready && !VideoStyle.reducedMotion
                NumberAnimation {
                    duration: VideoStyle.durationFast
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: VideoStyle.curveFast
                }
            }

            Column {
                id: bubbleCol
                anchors.centerIn: parent
                spacing: 4

                Rectangle {
                    id: previewFrame
                    visible: bubble.showPreviewBox
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: bubble.previewW
                    height: bubble.previewH
                    radius: VideoStyle.radiusSmall
                    color: VideoStyle.colField
                    clip: true

                    Loader {
                        id: previewLoader
                        anchors.fill: parent
                        active: bubble.previewEnabled
                        source: Qt.resolvedUrl("VideoSeekPreview.qml")
                        onLoaded: {
                            const it = previewLoader.item;
                            if (!it)
                                return;
                            if ("radius" in it)
                                it.radius = VideoStyle.radiusSmall;
                            if ("source" in it)
                                it.source = root.previewSource;
                            if ("time" in it)
                                it.time = root.hoverTime;
                            else if ("position" in it)
                                it.position = root.hoverTime;
                            if ("active" in it)
                                it.active = true;
                            if ("aspect" in it && it.aspect > 0.2 && it.aspect < 5)
                                root._lastPreviewAspect = it.aspect;
                        }
                        Connections {
                            target: root
                            function onHoverTimeChanged() {
                                const it = previewLoader.item;
                                if (!it)
                                    return;
                                if ("time" in it)
                                    it.time = root.hoverTime;
                                else if ("position" in it)
                                    it.position = root.hoverTime;
                            }
                            function onPreviewSourceChanged() {
                                const it = previewLoader.item;
                                if (!it)
                                    return;
                                if ("source" in it)
                                    it.source = root.previewSource;
                            }
                        }
                        Connections {
                            target: previewLoader.item
                            ignoreUnknownSignals: true
                            function onAspectChanged() {
                                const it = previewLoader.item;
                                if (it && "aspect" in it && it.aspect > 0.2 && it.aspect < 5)
                                    root._lastPreviewAspect = it.aspect;
                            }
                        }
                    }
                }

                StyledText {
                    id: timeLabel
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: VideoStyle.formatTime(root.hoverTime, root.duration >= 3600)
                    font.family: VideoStyle.family
                    font.pixelSize: 16
                    font.variableAxes: VideoStyle.axesDigits
                    color: VideoStyle.colText
                }

                StyledText {
                    id: chapterLabel
                    visible: root.hoverChapterTitle.length > 0
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(208, implicitWidth)
                    elide: Text.ElideRight
                    text: root.hoverChapterTitle
                    font.family: VideoStyle.family
                    font.pixelSize: 11
                    font.variableAxes: VideoStyle.axesText
                    color: VideoStyle.colSubtext
                }
            }
        }
    }

    function _timeAt(mx: real): real {
        if (root.duration <= 0 || root.usableW <= 0)
            return 0;
        const frac = Math.max(0, Math.min(1, (mx - 3) / root.usableW));
        return frac * root.duration;
    }

    HoverHandler {
        id: hoverHandler
        enabled: root.enabled
        cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onPointChanged: {
            root._hoverX = point.position.x;
        }
    }

    MouseArea {
        id: pointerArea
        anchors.fill: parent
        enabled: root.enabled
        cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onPressed: mouse => {
            root._hoverX = mouse.x;
            root._dragTime = root._timeAt(mouse.x);
            root.scrubStarted();
            root.scrubbed(root._dragTime);
        }
        onPositionChanged: mouse => {
            root._hoverX = mouse.x;
            if (pressed) {
                root._dragTime = root._timeAt(mouse.x);
                root.scrubbed(root._dragTime);
            }
        }
        onReleased: mouse => {
            root._hoverX = mouse.x;
            root._dragTime = root._timeAt(mouse.x);
            root.committed(root._dragTime);
        }
        onCanceled: {
            root.committed(root._dragTime);
        }
    }

    Keys.onLeftPressed: event => {
        if (!root.enabled || root.duration <= 0)
            return;
        const step = (event.modifiers & Qt.ShiftModifier) ? root.stepLong : root.stepShort;
        const t = Math.max(0, root.position - step);
        root.scrubbed(t);
        root.committed(t);
        event.accepted = true;
    }

    Keys.onRightPressed: event => {
        if (!root.enabled || root.duration <= 0)
            return;
        const step = (event.modifiers & Qt.ShiftModifier) ? root.stepLong : root.stepShort;
        const t = Math.min(root.duration, root.position + step);
        root.scrubbed(t);
        root.committed(t);
        event.accepted = true;
    }
}
