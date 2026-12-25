import QtQuick
import qs.monitor

// Units are samples. Keep a small reserve for late arrivals. A tick shifts
// the data and compensates its origin exactly, never restarting the clock.
Item {
    id: clock
    property bool recent: true
    readonly property bool buffered: recent && !MonitorStyle.still && !MonitorData.fixture
    readonly property bool moving: buffered && visible && MonitorData.live
        && Window.window && Window.window.visible && Window.window.visibility !== Window.Minimized
    property real delay: 1.25
    property real rate: 1
    // The helper can have one outstanding deadline at the old interval.
    property int period: MonitorData.interval
    readonly property real bars: buffered ? (delay - (MonitorData.beat % 2 ? 0 : 1)) / 2 - 2 : 0
    readonly property real curve: buffered ? delay + 2 - 8 : 0
    onBufferedChanged: delay = 1.25

    Connections {
        target: MonitorData
        function onBeatChanged() {
            if (!clock.moving) return;
            clock.period = MonitorData.interval;
            clock.delay = Math.min(3, clock.delay + 1);
            clock.rate = 1 + Math.max(-0.015, Math.min(0.015, (clock.delay - 1.25) * 0.08));
        }
    }
    // Not a FrameAnimation: that draws the window at the screen's rate (165 times a second) for a move of
    // 15 px a second. These steps stay near half a pixel, which reads as continuous, at a fraction of the cost.
    Timer {
        property real last: 0
        running: clock.moving
        repeat: true
        interval: Math.max(16, Math.min(33, clock.period / 30))
        onRunningChanged: last = 0
        onTriggered: {
            const now = Date.now(), gone = last ? Math.min(250, now - last) : interval;
            last = now;
            clock.delay = Math.max(0, clock.delay - gone * clock.rate / clock.period);
        }
    }

    // Only complete even/odd pairs. Three spare columns cover both edges.
    function pairs(samples: var): var {
        const end = samples.length - 1 - (MonitorData.beat % 2 ? 0 : 1);
        const out = [];
        for (let i = end - 64; i <= end; i += 2)
            out.push(((samples[i - 1] ?? 0) + (samples[i] ?? 0)) / 2);
        return out;
    }
}
