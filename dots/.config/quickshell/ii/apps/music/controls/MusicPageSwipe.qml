import QtQuick

// Sideways scrolling for blocks that turn pages instead of moving a strip: a touchpad swipe,
// a tilt wheel or a Shift+wheel notch turns one page. Vertical scrolling stays with the page.
WheelHandler {
    id: root
    signal turned(int direction)

    readonly property int swipeDistance: 40   // px of finger travel that turns the page
    readonly property int gestureGap: 250     // ms of silence that end a swipe
    property real _travel: 0
    property bool _done: false
    property double _last: 0
    // As in TouchpadScrollHandler: a sideways gesture's vertical drift must not move the page.
    property bool _sideways: false

    orientation: Qt.Horizontal
    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
    target: null
    blocking: _sideways
    property Timer _sidewaysTimer: Timer {
        interval: root.gestureGap
        onTriggered: root._sideways = false
    }

    function feed(angle: real, pixel: real, phase: int): void {
        const now = Date.now();
        if (now - _last > gestureGap || phase === Qt.ScrollBegin) {
            _travel = 0;
            _done = false;
        }
        _last = now;
        const notch = phase === Qt.NoScrollPhase;
        // Qt reports 12 units of angle per pixel of finger.
        _travel += notch ? angle : pixel !== 0 ? pixel : angle / 12;
        if (!_done && Math.abs(_travel) >= (notch ? 120 : swipeDistance)) {
            turned(_travel > 0 ? -1 : 1);
            _travel = 0;
            _done = !notch;   // one page per swipe, one per notch
        }
        if (phase === Qt.ScrollEnd) {
            _travel = 0;
            _done = false;
        }
    }

    onWheel: event => {
        const x = Math.abs(event.angleDelta.x);
        const y = Math.abs(event.angleDelta.y);
        if (x !== y) _sideways = x > y;
        _sidewaysTimer.restart();
        if (y <= x) feed(event.angleDelta.x, event.pixelDelta.x, event.phase);
    }

    property WheelHandler _shiftWheel: WheelHandler {
        parent: root.parent
        enabled: root.enabled
        acceptedDevices: root.acceptedDevices
        acceptedModifiers: Qt.ShiftModifier
        target: null
        onWheel: event => root.feed(event.angleDelta.y, event.pixelDelta.y, event.phase)
    }
}
