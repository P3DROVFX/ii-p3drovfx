import QtQuick
import qs.modules.common

// timeHeld only updates when the window renders. Drive the first frame
// even on a completely idle wallpaper, after filtering out quick clicks.
Rectangle {
    id: ring
    required property TapHandler handler
    property bool available: true
    property real progress: 0
    SequentialAnimation {
        running: ring.available && ring.handler.pressed && !Appearance.reducedMotion
        onStopped: ring.progress = 0
        PauseAnimation { duration: 140 }
        NumberAnimation {
            target: ring
            property: "progress"
            from: 0
            to: 1
            duration: Math.max(1, ring.handler.longPressThreshold * 1000 - 140)
        }
    }

    enabled: false
    z: 300
    width: 56
    height: width
    radius: width / 2
    x: handler.point.pressPosition.x - radius
    y: handler.point.pressPosition.y - radius
    scale: 0.44 + 0.56 * progress
    opacity: Math.min(1, progress * 5) * Math.min(1, (1 - progress) * 5)
    visible: opacity > 0
    color: Qt.alpha(Appearance.colors.colPrimary, 0.12)
    border.color: Appearance.colors.colPrimary
    border.width: 2
}
