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

    background: Rectangle {
        radius: root.targetRadius
        color: root.bgColor
        scale: VideoStyle.reducedMotion ? 1.0 : (root.down ? 0.95 : 1.0)

        Behavior on radius {
            enabled: !VideoStyle.reducedMotion
            NumberAnimation {
                duration: VideoStyle.durationFast
                easing.type: VideoStyle.motionFast.type
                easing.bezierCurve: VideoStyle.curveFast
            }
        }
        Behavior on color {
            enabled: !VideoStyle.reducedMotion
            ColorAnimation { duration: VideoStyle.durationFast }
        }
        Behavior on scale {
            enabled: !VideoStyle.reducedMotion
            NumberAnimation { duration: 100; easing.type: Easing.OutQuad }
        }
    }

    contentItem: MaterialSymbol {
        anchors.centerIn: parent
        text: root.playing ? "pause" : (root.replay ? "replay" : "play_arrow")
        fill: 1
        iconSize: root.iconSize
        color: root.fgColor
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
