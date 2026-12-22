import QtQuick
import QtQuick.Controls
import qs.music

// Horizontal strip for any card: a vertical wheel keeps scrolling the page, Shift+wheel, a
// horizontal wheel and shift(±1) move the strip by whole cards.
ListView {
    id: root
    property real step: 1   // card width + spacing
    readonly property bool overflows: contentWidth > width + 1

    orientation: ListView.Horizontal
    boundsBehavior: Flickable.StopAtBounds
    interactive: false
    clip: true
    reuseItems: true
    cacheBuffer: 0
    spacing: MusicStyle.shelfGap
    Behavior on contentX {
        enabled: MusicStyle.animate && !root.moving
        NumberAnimation {
            duration: MusicStyle.motion.duration
            easing.type: MusicStyle.motion.type
            easing.bezierCurve: MusicStyle.motion.bezierCurve
        }
    }
    function clampX(x: real): real {
        return Math.max(originX, Math.min(originX + Math.max(0, contentWidth - width), x));
    }
    function shift(direction: int): void {
        contentX = clampX(contentX + direction * step * Math.max(1, Math.floor(width / step)));
    }
    WheelHandler {
        acceptedModifiers: Qt.KeyboardModifierMask
        onWheel: event => {
            const horizontal = Math.abs(event.angleDelta.x) > Math.abs(event.angleDelta.y);
            if (!(event.modifiers & Qt.ShiftModifier) && !horizontal) {
                event.accepted = false;
                return;
            }
            root.contentX = root.clampX(root.contentX - (horizontal ? event.angleDelta.x : event.angleDelta.y));
        }
    }
}
