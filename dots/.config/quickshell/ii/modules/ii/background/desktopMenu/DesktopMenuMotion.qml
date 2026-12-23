import QtQuick
import qs.modules.ii.dock.widgets

// Use the same two springs as a desktop group. Only the shell changes size;
// the contents keep their final layout and reveal by distance from the click.
DockMorphMotion {
    id: motion

    required property real anchorX
    required property real anchorY
    required property real cardWidth
    required property real cardHeight
    required property real padding
    signal exitFinished()

    readonly property real pivotX: Math.max(0, Math.min(cardWidth, anchorX))
    readonly property real pivotY: Math.max(0, Math.min(cardHeight, anchorY))
    readonly property real fractionX: pivotX / Math.max(1, cardWidth)
    readonly property real fractionY: pivotY / Math.max(1, cardHeight)
    readonly property real progress: Math.max(0, Math.min(1, (lead + trail) / 2))
    readonly property real reveal: ease((progress - 0.045) / 0.44)
    readonly property real shellWidth: extent(cardWidth, trail)
    readonly property real shellHeight: extent(cardHeight, lead)

    function extent(size: real, value: real): real {
        const seed = Math.min(44, size);
        return seed + (size - seed) * value;
    }

    function ease(value: real): real {
        const t = Math.max(0, Math.min(1, value));
        return t * t * (3 - 2 * t);
    }

    // One continuous wave in both directions, with no per-delegate timers.
    function arrival(x: real, y: real, horizontal: bool): real {
        const dx = Math.abs(x + padding - pivotX) / Math.max(1, cardWidth);
        const dy = Math.abs(y + padding - pivotY) / Math.max(1, cardHeight);
        const delay = horizontal ? 0.34 * dx + 0.20 * dy : 0.08 * dx + 0.46 * dy;
        return ease((progress - 0.1 - delay) / (0.66 - 0.34 * delay));
    }

    property bool exiting: false
    function close(): void {
        exiting = true;
        animateTo(0);
    }

    function open(fresh: bool): void {
        exiting = false;
        unmap.stop();
        if (fresh)
            reset(0);
        animateTo(1);
    }

    // Skip the invisible tail of the closing spring. Leave one transparent
    // frame for the compositor before the host unmaps the window.
    onTicked: {
        if (destination === 0 && progress <= 0.045) {
            reset(0);
            unmap.restart();
        }
    }
    Timer {
        id: unmap
        interval: 32
        onTriggered: {
            motion.exiting = false;
            motion.exitFinished();
        }
    }
}
