pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import qs.modules.common.widgets

AbstractButton {
    id: root

    property int size: VideoStyle.iconButtonSize
    property string iconName: ""
    property real iconSize: Math.round(size * 0.52)
    property real iconFill: checked ? 1 : 0
    property string kind: "plain" // "plain" | "tonal" | "filled"
    property string tooltipText: ""
    property string tooltipSide: "auto"
    property string badge: ""
    property bool activeShape: true

    hoverEnabled: true
    // Once pressed, the tooltip stays away until the pointer comes back.
    property bool _tipSpent: false
    onPressedChanged: if (pressed) _tipSpent = true
    onHoveredChanged: if (!hovered) _tipSpent = false
    focusPolicy: Qt.TabFocus
    implicitWidth: size
    implicitHeight: size
    opacity: enabled ? 1.0 : 0.38

    readonly property bool isCheckedStyle: checked
    readonly property color fgColor: {
        if (root.isCheckedStyle)
            return VideoStyle.colOnSecondaryContainer;
        if (root.kind === "filled")
            return VideoStyle.colOnPrimary;
        if (root.kind === "tonal")
            return VideoStyle.colOnSecondaryContainer;
        return VideoStyle.colText;
    }

    readonly property color bgColor: {
        if (root.isCheckedStyle) {
            if (root.down)
                return VideoStyle.colSecondaryContainerActive;
            if (root.hovered || root.activeFocus)
                return VideoStyle.colSecondaryContainerHover;
            return VideoStyle.colSecondaryContainer;
        }
        if (root.kind === "filled") {
            if (root.down)
                return VideoStyle.colPrimaryActive;
            if (root.hovered || root.activeFocus)
                return VideoStyle.colPrimaryHover;
            return VideoStyle.colPrimary;
        }
        if (root.kind === "tonal") {
            if (root.down)
                return VideoStyle.colSecondaryContainerActive;
            if (root.hovered || root.activeFocus)
                return VideoStyle.colSecondaryContainerHover;
            return VideoStyle.colSecondaryContainer;
        }
        if (root.down)
            return VideoStyle.colPlainActive;
        if (root.hovered)
            return VideoStyle.colPlainHover;
        if (root.activeFocus)
            return VideoStyle.colFocusFill;
        return "transparent";
    }

    readonly property real targetRadius: (root.checked && root.activeShape)
        ? VideoStyle.activeSquare(height)
        : VideoStyle.pill(height)

    // Cross-fade icon when iconName changes after initial creation.
    property string _shownIcon: iconName
    property real _iconOpacity: 1.0
    property bool _iconReady: false
    Component.onCompleted: Qt.callLater(() => { root._iconReady = true; })
    onIconNameChanged: {
        if (!root._iconReady || VideoStyle.reducedMotion) {
            iconSwapAnim.stop();
            root._shownIcon = root.iconName;
            root._iconOpacity = 1.0;
            return;
        }
        iconSwapAnim.restart();
    }

    SequentialAnimation {
        id: iconSwapAnim
        NumberAnimation {
            target: root
            property: "_iconOpacity"
            to: 0.0
            duration: Math.max(0, Math.round(VideoStyle.durationFast * 0.45))
            easing.type: Easing.BezierSpline
            easing.bezierCurve: VideoStyle.curveExit
        }
        ScriptAction {
            script: root._shownIcon = root.iconName
        }
        NumberAnimation {
            target: root
            property: "_iconOpacity"
            to: 1.0
            duration: Math.max(0, Math.round(VideoStyle.durationFast * 0.65))
            easing.type: Easing.BezierSpline
            easing.bezierCurve: VideoStyle.curveEnter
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

    contentItem: Item {
        MaterialSymbol {
            anchors.centerIn: parent
            text: root._shownIcon
            iconSize: root.iconSize
            fill: root.iconFill
            color: root.fgColor
            opacity: root._iconOpacity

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
            active: root.badge.length > 0
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.topMargin: 2
            anchors.rightMargin: 2
            sourceComponent: Rectangle {
                height: 15
                width: Math.max(15, badgeText.implicitWidth + 6)
                radius: VideoStyle.pill(height)
                color: VideoStyle.colTertiary

                StyledText {
                    id: badgeText
                    anchors.centerIn: parent
                    text: root.badge
                    font.family: VideoStyle.family
                    font.pixelSize: 9
                    font.variableAxes: VideoStyle.axesStrong
                    color: VideoStyle.colOnTertiary
                }
            }
        }
    }

    // Built only while hovered to keep idle object count low.
    Loader {
        active: root.hovered && !root._tipSpent && root.tooltipText.length > 0
        sourceComponent: VideoToolTip {
            target: root
            active: root.hovered && !root._tipSpent
            text: root.tooltipText
            side: root.tooltipSide
            delay: 350
        }
    }

    HoverHandler {
        cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    }
}
