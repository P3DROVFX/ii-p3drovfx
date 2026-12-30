import QtQuick

/**
 * An animation clock for the unlock, counted in frames that were actually drawn.
 *
 * Releasing the session lock tears its windows down in the middle of the unlock, and the shell
 * can stall there for hundreds of milliseconds. A NumberAnimation comes back from a stall at
 * the time it should have reached: the ripple and the blur jumped to their end in one frame.
 * This one goes on from the last frame, a little later than planned and with nothing skipped.
 */
FrameAnimation {
    id: root

    property int duration: 0
    /** The most one frame may advance: slow frames keep the pace, a stall does not count. */
    readonly property real longestStep: 50
    property real spent: 0
    /** 0 to 1, linear in time. */
    readonly property real fraction: root.reached()

    signal finished()

    function begin() {
        root.stop();
        root.spent = 0;
        root.restart();
    }

    onTriggered: {
        root.spent += Math.min(root.longestStep, root.frameTime * 1000);
        if (root.fraction < 1)
            return;
        root.stop();
        root.finished();
    }

    function reached(): real {
        return root.duration > 0 ? Math.min(1, root.spent / root.duration) : 1;
    }

    /** `fraction` through a cubic bezier (x1, y1, x2, y2), the curves of Appearance. */
    function eased(curve: var): real {
        // Not the property: in onSpentChanged it still holds the frame before, and the last frame
        // left the blur a hair short of 0 for good, which kept the depth cutout hidden.
        const fraction = root.reached();
        const at = (a, b, t) => ((1 - t) * (1 - t) * a + (1 - t) * t * b) * 3 * t + t * t * t;
        let low = 0;
        let high = 1;
        for (let i = 0; i < 20; i++) {
            const mid = (low + high) / 2;
            if (at(curve[0], curve[2], mid) < fraction)
                low = mid;
            else
                high = mid;
        }
        return fraction >= 1 ? 1 : at(curve[1], curve[3], (low + high) / 2);
    }
}
