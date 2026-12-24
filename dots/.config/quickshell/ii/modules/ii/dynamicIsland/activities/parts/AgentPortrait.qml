import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

/**
 * An AI agent's mark on a shape that says how it is: moving from form to form while it
 * works (as a loading indicator does), held and lit while it waits for an answer, plain
 * once it rests.
 */
Item {
    id: portrait

    property var agent: null
    property real size: 88
    /** Whether the working one may keep moving: not on something that is always on screen. */
    property bool lively: true
    readonly property bool busy: AiStatusService.isBusy(portrait.agent)
    readonly property bool asking: portrait.agent?.requiresAttention === true
    readonly property bool resting: !portrait.busy && !portrait.asking
    readonly property bool hovered: pointer.hovered

    readonly property var forms: [MaterialShape.Shape.Cookie9Sided, MaterialShape.Shape.SoftBurst, MaterialShape.Shape.Pentagon,
        MaterialShape.Shape.Sunny, MaterialShape.Shape.Cookie4Sided, MaterialShape.Shape.Clover4Leaf]
    property int step: 0

    implicitWidth: portrait.size
    implicitHeight: portrait.size

    function nudge() {
        if (!Appearance.reducedMotion)
            nod.restart();
    }

    Timer {
        interval: 1500
        repeat: true
        running: portrait.lively && portrait.busy && portrait.visible && !Appearance.reducedMotion
        onTriggered: portrait.step = (portrait.step + 1) % portrait.forms.length
    }
    HoverHandler {
        id: pointer
    }
    MaterialShape {
        id: backdrop
        anchors.fill: parent
        implicitSize: portrait.size
        shape: portrait.asking ? MaterialShape.Shape.Cookie12Sided
            : portrait.busy ? portrait.forms[portrait.step]
            : portrait.hovered ? MaterialShape.Shape.Cookie9Sided : MaterialShape.Shape.Circle
        color: portrait.asking ? Appearance.colors.colPrimary
            : portrait.busy ? ColorUtils.mix(Appearance.colors.colPrimaryContainer, Appearance.colors.colPrimary, 0.72)
            : Appearance.colors.colSurfaceContainerHighest
        Behavior on color {
            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(backdrop)
        }
    }
    CustomIcon {
        id: mark
        anchors.centerIn: parent
        width: Math.round(portrait.size * 0.46)
        height: width
        source: AiStatusService.iconFor(portrait.agent)
        colorize: true
        color: portrait.asking ? Appearance.colors.colOnPrimary
            : portrait.busy ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnSurfaceVariant
        property real nodScale: 1
        property real hoverScale: portrait.hovered ? 1.1 : 1
        scale: mark.nodScale * mark.hoverScale
        Behavior on hoverScale {
            enabled: !Appearance.reducedMotion
            NumberAnimation { duration: Appearance.animation.elementMoveEnter.duration; easing.type: Easing.OutBack; easing.overshoot: 2.4 }
        }
        SequentialAnimation {
            id: nod
            NumberAnimation { target: mark; property: "nodScale"; to: 0.84; duration: 90; easing.type: Easing.OutQuad }
            NumberAnimation { target: mark; property: "nodScale"; to: 1; duration: Appearance.animation.elementMoveEnter.duration; easing.type: Easing.OutBack; easing.overshoot: 3 }
        }
    }
}
