import QtQuick
import QtQuick.Controls
import qs.modules.common.widgets
import qs.music

// Horizontal strip for any card. A sideways swipe, a tilt wheel and Shift+wheel scroll it;
// a vertical wheel keeps scrolling the page. shift(±1) moves it by whole cards.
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

    function clampX(x: real): real {
        return Math.max(originX, Math.min(originX + Math.max(0, contentWidth - width), x));
    }
    function shift(direction: int): void {
        // Quick clicks add up instead of restarting from half-way.
        const from = glide.running ? glide.to : contentX;
        const to = clampX(from + direction * step * Math.max(1, Math.floor(width / step)));
        wheel.stop();
        glide.stop();
        if (!MusicStyle.animate) {
            contentX = to;
            return;
        }
        glide.to = to;
        glide.start();
    }
    // Not a Behavior: it would also ease every frame of a swipe.
    NumberAnimation {
        id: glide
        target: root
        property: "contentX"
        duration: MusicStyle.motion.duration
        easing.type: MusicStyle.motion.type
        easing.bezierCurve: MusicStyle.motion.bezierCurve
    }
    TouchpadScrollHandler {
        id: wheel
        flickable: root
        orientation: Qt.Horizontal
        forceEnabled: true
        sidewaysOnly: true
        bounce: MusicStyle.scrollBounce
        onScrolled: glide.stop()
    }
}
