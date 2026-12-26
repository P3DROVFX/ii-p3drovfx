pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import qs.modules.common.widgets
import qs.services

AbstractButton {
    id: root

    property bool playing: false
    property bool replay: false
    property int buttonWidth: 60
    property int buttonHeight: 52
    property real iconSize: 28
    property string playTooltip: Translation.tr("Play (Space)")
    property string pauseTooltip: Translation.tr("Pause (Space)")
    property string replayTooltip: Translation.tr("Replay (Space)")

    hoverEnabled: true
    // Once pressed, the tooltip stays away until the pointer comes back.
    property bool _tipSpent: false
    onPressedChanged: if (pressed) _tipSpent = true
    onHoveredChanged: if (!hovered) _tipSpent = false
    focusPolicy: Qt.TabFocus
    implicitWidth: buttonWidth
    implicitHeight: buttonHeight
    opacity: enabled ? 1.0 : 0.38

    readonly property color fgColor: root.playing
        ? VideoStyle.colOnPrimaryContainer
        : VideoStyle.colOnPrimary

    readonly property color bgColor: {
        if (root.playing) {
            if (root.down)
                return VideoStyle.colPrimaryContainerActive;
            if (root.hovered || root.activeFocus)
                return VideoStyle.colPrimaryContainerHover;
            return VideoStyle.colPrimaryContainer;
        }
        if (root.down)
            return VideoStyle.colPrimaryActive;
        if (root.hovered || root.activeFocus)
            return VideoStyle.colPrimaryHover;
        return VideoStyle.colPrimary;
    }

    readonly property real targetRadius: root.playing
        ? VideoStyle.activeSquare(height)
        : VideoStyle.pill(height)

    readonly property string targetIcon: root.playing ? "pause" : (root.replay ? "replay" : "play_arrow")
    property string _shownIcon: targetIcon
    property real _iconOpacity: 1.0
    property real _iconScale: 1.0
    property bool _iconReady: false
    Component.onCompleted: Qt.callLater(() => { root._iconReady = true; })
    onTargetIconChanged: {
        if (!root._iconReady || VideoStyle.reducedMotion) {
            iconSwapAnim.stop();
            root._shownIcon = root.targetIcon;
            root._iconOpacity = 1.0;
            root._iconScale = 1.0;
            return;
        }
        iconSwapAnim.restart();
    }

    SequentialAnimation {
        id: iconSwapAnim
        ParallelAnimation {
            NumberAnimation {
                target: root
                property: "_iconOpacity"
                to: 0.0
                duration: Math.max(0, Math.round(VideoStyle.durationFast * 0.4))
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveExit
            }
            NumberAnimation {
                target: root
                property: "_iconScale"
                to: 0.72
                duration: Math.max(0, Math.round(VideoStyle.durationFast * 0.4))
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveExit
            }
        }
        ScriptAction {
            script: root._shownIcon = root.targetIcon
        }
        ParallelAnimation {
            NumberAnimation {
                target: root
                property: "_iconOpacity"
                to: 1.0
                duration: Math.max(0, Math.round(VideoStyle.durationSmall * 0.65))
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveEnter
            }
            NumberAnimation {
                target: root
                property: "_iconScale"
                to: 1.0
                duration: Math.max(0, Math.round(VideoStyle.durationSmall * 0.65))
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveSmall
            }
        }
    }

    background: Rectangle {
        radius: root.targetRadius
        color: root.bgColor
        scale: VideoStyle.reducedMotion ? 1.0 : (root.down ? 0.95 : 1.0)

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

    contentItem: MaterialSymbol {
        anchors.centerIn: parent
        text: root._shownIcon
        fill: 1
        iconSize: root.iconSize
        color: root.fgColor
        opacity: root._iconOpacity
        scale: root._iconScale

        Behavior on color {
            enabled: !VideoStyle.reducedMotion
            ColorAnimation {
                duration: VideoStyle.durationFast
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveFast
            }
        }
    }

    Loader {
        active: root.hovered && !root._tipSpent
        sourceComponent: VideoToolTip {
            target: root
            active: root.hovered && !root._tipSpent
            text: root.playing ? root.pauseTooltip : (root.replay ? root.replayTooltip : root.playTooltip)
            side: "auto"
            delay: 350
        }
    }

    HoverHandler {
        cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    }
}
