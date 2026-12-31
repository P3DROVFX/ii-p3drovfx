import QtQuick

/// Smooth wheel steps for a plain ListView, like StyledFlickable's: notches add up and glide.
WheelHandler {
    id: root
    required property Flickable target
    property real goal: 0
    acceptedDevices: PointerDevice.Mouse
    onWheel: event => {
        const min = root.target.originY, max = Math.max(min, min + root.target.contentHeight - root.target.height);
        root.goal = Math.max(min, Math.min(max, (glide.running ? root.goal : root.target.contentY) - event.angleDelta.y));
        glide.to = root.goal;
        glide.restart();
    }
    property NumberAnimation _glide: NumberAnimation {
        id: glide
        target: root.target
        property: "contentY"
        duration: 220
        easing.type: Easing.OutCubic
    }
}
