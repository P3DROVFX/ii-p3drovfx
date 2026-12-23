import QtQuick
import qs.modules.common
import qs.modules.common.widgets

// Unread notifications from an app, on the icon's top-right corner. Shared by
// the dock and the desktop icons.
Rectangle {
    id: badge

    property int count: 0

    anchors.right: parent.right
    anchors.top: parent.top
    anchors.rightMargin: -4
    anchors.topMargin: -4
    height: 18
    width: Math.max(height, badgeText.implicitWidth + 10)
    radius: height / 2
    color: Appearance.colors.colTertiary
    scale: badge.count > 0 ? 1 : 0
    visible: scale > 0.01
    Behavior on scale {
        NumberAnimation {
            duration: Appearance.animation.elementMoveFast.duration
            easing.type: Easing.OutBack
            easing.overshoot: 2
        }
    }
    Behavior on width {
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(badge)
    }

    // A new count rolls in over the old one, up for more and down for fewer,
    // and a new notification gives the badge a pulse.
    property int _shown: 0
    property int _previous: 0
    property int _direction: 1
    property real _roll: 1
    property real _pulse: 1
    transform: Scale {
        origin.x: badge.width / 2
        origin.y: badge.height / 2
        xScale: badge._pulse
        yScale: badge._pulse
    }
    function _label(value: int): string {
        return value > 99 ? "99+" : String(value);
    }
    Component.onCompleted: badge._shown = badge.count
    onCountChanged: {
        // Leaving: the badge shrinks away with its last number on.
        if (badge.count <= 0 || badge.count === badge._shown)
            return;
        const wasEmpty = !badge.visible;
        badge._previous = badge._shown;
        badge._direction = badge.count > badge._shown ? 1 : -1;
        badge._shown = badge.count;
        if (wasEmpty || Appearance.reducedMotion)
            return;
        rollAnimation.restart();
        if (badge._direction > 0)
            pulseAnimation.restart();
    }
    NumberAnimation {
        id: rollAnimation
        target: badge
        property: "_roll"
        from: 0
        to: 1
        duration: Appearance.animation.elementMoveFast.duration
        easing.type: Appearance.animation.elementMoveFast.type
        easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
    }
    SequentialAnimation {
        id: pulseAnimation
        NumberAnimation { target: badge; property: "_pulse"; to: 1.28; duration: 110 * Appearance.animMultiplier; easing.type: Easing.OutCubic }
        NumberAnimation { target: badge; property: "_pulse"; to: 1; duration: 300 * Appearance.animMultiplier; easing.type: Easing.OutBack; easing.overshoot: 3 }
    }

    Item {
        anchors.fill: parent
        clip: rollAnimation.running
        BadgeText {
            id: badgeText
            text: badge._label(badge._shown)
            y: (parent.height - height) / 2 + (1 - badge._roll) * badge._direction * badge.height
        }
        BadgeText {
            visible: rollAnimation.running
            text: badge._label(badge._previous)
            y: (parent.height - height) / 2 - badge._roll * badge._direction * badge.height
        }
    }
    component BadgeText: StyledText {
        x: (parent.width - width) / 2
        font.pixelSize: Appearance.font.pixelSize.smallest
        font.weight: Font.DemiBold
        color: Appearance.colors.colOnTertiary
    }
}
