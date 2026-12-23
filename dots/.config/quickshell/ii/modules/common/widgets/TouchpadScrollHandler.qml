import QtQuick
import qs.modules.common
import qs.modules.common.functions

/**
 * The scrolling settings for a plain Flickable, ListView or GridView: "Faster
 * touchpad scrolling" and "Same wheel step in every list". Declare it inside the
 * view and point `flickable` at it. With both settings off the handler is
 * disabled and the view keeps Qt's own wheel handling.
 * For a ScrollView, declare it inside the content item and point `flickable`
 * at the ScrollView's contentItem. StyledFlickable and StyledListView carry
 * their own handler; don't add this to them.
 * For a horizontal strip, also set `orientation: Qt.Horizontal`: sideways
 * swipes move the strip, and so does the mouse wheel until the strip ends.
 * A vertical touchpad swipe goes to the page around the strip first.
 * On a page full of strips add `sidewaysOnly: true`: the vertical wheel and swipe
 * stay with the page, and the strip takes sideways ones and Shift+wheel.
 *
 * A view that turns off `interactive` to keep click-and-drag for itself (the file
 * manager's marquee grid/list) can still get the very same engine by setting
 * `forceEnabled: true`: it opts in regardless of the scrolling settings and of
 * `flickable.interactive`. `scrollAllowed` is the owner's own gate (e.g. false
 * while a marquee drag is running). Set `bounce: true` for the Settings-style
 * recoil at either end (the same resistance, 90 ms rebound timer and
 * `expressiveDefaultSpatial` curve as StyledFlickable / StyledListView).
 */
WheelHandler {
    id: root

    required property Flickable flickable
    readonly property bool fasterTouchpadScroll: Config.options?.interactions?.scrolling?.fasterTouchpadScroll ?? false
    readonly property bool uniformMouseWheel: Config.options?.interactions?.scrolling?.uniformMouseWheel ?? false
    property real touchpadScrollFactor: Config.options?.interactions?.scrolling?.touchpadScrollFactor ?? 450
    property real mouseScrollFactor: Config.options?.interactions?.scrolling?.mouseScrollFactor ?? 120
    property real mouseScrollDeltaThreshold: Config.options?.interactions?.scrolling?.mouseScrollDeltaThreshold ?? 120

    // Explicit opt-in for non-interactive views (see the file header). With
    // forceEnabled the handler stops depending on the two scrolling settings
    // and on flickable.interactive; scrollAllowed still lets the owner pause it.
    property bool forceEnabled: false
    property bool scrollAllowed: true

    // Horizontal strips only (see the file header)
    property bool sidewaysOnly: false
    // The gesture in progress runs sideways: its vertical drift must not move the page.
    // Qt reads `blocking` before onWheel, so this holds from the second event on.
    property bool _sidewaysGesture: false
    blocking: !sidewaysOnly || _sidewaysGesture
    property Timer _sidewaysTimer: Timer {
        interval: 250
        onTriggered: root._sidewaysGesture = false
    }

    // Settings-style recoil on wheel notches: the edge compresses with
    // resistance and springs back once the wheel stops. Off by default so all
    // existing consumers keep their current behaviour.
    property bool bounce: false
    readonly property bool bounceEnabled: bounce && !(Config.options?.appearance?.settingsPerformanceMode ?? false)
    readonly property real maxBounceOvershoot: Math.min(60, Math.max(30,
        (flickable ? (horizontal ? flickable.width : flickable.height) : 0) * 0.12))

    readonly property bool horizontal: orientation === Qt.Horizontal

    /**
     * The wheel moved a flickable. Unlike a drag, this raises no
     * movementStarted, so a view that pauses auto-scrolling once the reader
     * takes over has to listen here as well.
     */
    signal scrolled()

    readonly property real minPos: flickable ? root.lowerBound(flickable, horizontal) : 0
    readonly property real maxPos: flickable ? root.upperBound(flickable, horizontal) : 0

    enabled: scrollAllowed
        && flickable !== null
        && maxPos - minPos > 1
        && (forceEnabled || ((fasterTouchpadScroll || uniformMouseWheel) && flickable.interactive))
    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
    // Only the flickable moves; the handler's own parent stays put
    target: null

    function lowerBound(f, alongX) {
        return alongX ? f.originX - f.leftMargin : f.originY - f.topMargin;
    }

    function upperBound(f, alongX) {
        return alongX
            ? Math.max(root.lowerBound(f, true), f.originX + f.contentWidth - f.width + f.rightMargin)
            : Math.max(root.lowerBound(f, false), f.originY + f.contentHeight - f.height + f.bottomMargin);
    }

    // Rejecting a wheel event from a WheelHandler does not hand it back to Qt:
    // neither this flickable nor an enclosing one would scroll. So the edge
    // hand-off Qt normally does is done here, by moving the nearest enclosing
    // vertical scroller instead.
    function enclosingScroller(f) {
        for (let p = f.parent; p; p = p.parent) {
            if (p.contentY === undefined || p.flickableDirection === undefined)
                continue;
            if (p.interactive && p.flickableDirection !== Flickable.HorizontalFlick
                    && root.upperBound(p, false) - root.lowerBound(p, false) > 1)
                return p;
        }
        return null;
    }

    // What one event may move, in order: the first that can still move takes it.
    // A notch scrolls a strip before the page around it; a vertical touchpad swipe
    // goes to the page first, as the touchpad has a sideways axis for the strip.
    function scrollChain(sideways, notch) {
        const own = [{ f: root.flickable, alongX: root.horizontal }];
        if (sideways || root.sidewaysOnly)
            return own;
        const outer = [];
        for (let p = root.enclosingScroller(root.flickable); p; p = root.enclosingScroller(p))
            outer.push({ f: p, alongX: false });
        return root.horizontal && !notch ? outer.concat(own) : own.concat(outer);
    }

    // Springs a compressed edge back to its bound, exactly like Settings:
    // interrupt the approach animation, then glide home with the expressive curve.
    function rebound(): void {
        const f = root.flickable;
        if (!f || !root.bounceEnabled)
            return;
        const alongX = root.horizontal;
        const pos = f[alongX ? "contentX" : "contentY"];
        const lo = root.lowerBound(f, alongX);
        const hi = root.upperBound(f, alongX);
        if (pos >= lo && pos <= hi)
            return;
        const target = pos < lo ? lo : hi;
        (alongX ? xAnim : yAnim).stop();
        bounceAnim.stop();
        bounceAnim.target = f;
        bounceAnim.to = target;
        bounceAnim.start();
    }

    // Halts a wheel scroll still animating, for a view about to place its
    // contentX or contentY itself
    function stop() {
        reboundTimer.stop();
        bounceAnim.stop();
        xAnim.stop();
        yAnim.stop();
        kinetic.stop();
    }

    // One event's delta along one axis; each axis has its own handler, so a
    // diagonal swipe moves a strip by both
    function scroll(event, sideways) {
        const angle = sideways ? event.angleDelta.x : event.angleDelta.y;
        const pixel = sideways ? event.pixelDelta.x : event.pixelDelta.y;
        const notch = ScrollWheel.isNotch(angle, root, event.phase);
        const step = notch ? ScrollWheel.notchStep(angle, root) : ScrollWheel.touchpadStep(angle, pixel, root);
        event.accepted = true;
        // The lift carries no delta; it only sets the glide off
        if (step === 0) {
            if (event.phase === Qt.ScrollEnd)
                kinetic.feed(0, event.phase);
            return;
        }
        // A new input takes over any rebound still in flight.
        reboundTimer.stop();
        bounceAnim.stop();
        if (notch)
            kinetic.stop();

        for (const t of root.scrollChain(sideways, notch)) {
            // One animation per axis: a diagonal swipe can move a strip and its page at once
            const anim = t.alongX ? xAnim : yAnim;
            // Fingers on the handler's own view go through the kinetic, as in StyledListView
            const glides = !notch && t.f === root.flickable && t.alongX === root.horizontal;
            // While animating, deltas stack on where the wheel already sent it
            const base = !glides && anim.running && anim.target === t.f ? anim.to : t.f[anim.property];
            const lo = root.lowerBound(t.f, t.alongX);
            const hi = root.upperBound(t.f, t.alongX);
            const raw = base - step;
            var targetPos = raw;
            var overshooting = false;

            // Wheel notches past the end compress with the same resistance curve
            // as Settings instead of snapping to the bound.
            if (root.bounceEnabled && !glides) {
                if (raw < lo) {
                    overshooting = true;
                    const cur = Math.max(0, lo - base);
                    const resistance = Math.max(0.1, 0.45 * (1.0 - cur / root.maxBounceOvershoot));
                    const effective = (base <= lo) ? (step * resistance) : ((step - (lo - base)) * resistance);
                    targetPos = lo - Math.min(root.maxBounceOvershoot, cur + effective);
                } else if (raw > hi) {
                    overshooting = true;
                    const cur = Math.max(0, base - hi);
                    const resistance = Math.max(0.1, 0.45 * (1.0 - cur / root.maxBounceOvershoot));
                    const stepDown = -step;
                    const effective = (base >= hi) ? (stepDown * resistance) : ((stepDown - (hi - base)) * resistance);
                    targetPos = hi + Math.min(root.maxBounceOvershoot, cur + effective);
                }
            }
            if (!overshooting)
                targetPos = Math.max(lo, Math.min(hi, raw));
            if (overshooting)
                reboundTimer.restart();

            if (Math.abs(targetPos - base) < 0.5)
                continue;
            if (glides) {
                if (anim.target === t.f)
                    anim.stop();
                kinetic.feed(step, event.phase);
            } else {
                anim.stop();
                anim.target = t.f;
                anim.to = targetPos;
                anim.start();
            }
            root.scrolled();
            return;
        }
    }

    // A vertical handler never sees sideways-only deltas (WheelHandler.orientation),
    // so Qt routes those as usual. A horizontal one sees them here.
    onWheel: event => {
        if (root.sidewaysOnly) {
            const x = Math.abs(event.angleDelta.x);
            const y = Math.abs(event.angleDelta.y);
            if (x !== y)
                root._sidewaysGesture = x > y;
            root._sidewaysTimer.restart();
            // The sideways drift of a vertical swipe
            if (y > x)
                return;
        }
        root.scroll(event, root.horizontal);
    }

    // A WheelHandler starts only on events along its own axis, so a horizontal
    // strip takes the vertical wheel through this second one on the same item
    property WheelHandler _verticalAxis: WheelHandler {
        parent: root.parent
        enabled: root.enabled && root.horizontal
        acceptedDevices: root.acceptedDevices
        // Without Shift the event never starts this handler, so it reaches the page's own
        acceptedModifiers: root.sidewaysOnly ? Qt.ShiftModifier : Qt.KeyboardModifierMask
        target: null
        onWheel: event => root.scroll(event, false)
    }

    // Touchpad steps on the handler's own view: it follows the fingers and glides on after they lift
    property TouchpadKinetic _kinetic: TouchpadKinetic {
        id: kinetic
        flickable: root.flickable
        horizontal: root.horizontal
    }

    property NumberAnimation _xAnim: NumberAnimation {
        id: xAnim
        property: "contentX"
        duration: Appearance.animation.scroll.duration
        easing.type: Appearance.animation.scroll.type
        easing.bezierCurve: Appearance.animation.scroll.bezierCurve
    }

    property NumberAnimation _yAnim: NumberAnimation {
        id: yAnim
        property: "contentY"
        duration: Appearance.animation.scroll.duration
        easing.type: Appearance.animation.scroll.type
        easing.bezierCurve: Appearance.animation.scroll.bezierCurve
    }

    // The compressed edge springs back once the wheel stops (90 ms after the
    // last notch, as in StyledFlickable / StyledListView).
    property Timer _reboundTimer: Timer {
        id: reboundTimer
        interval: 90
        repeat: false
        onTriggered: root.rebound()
    }

    property NumberAnimation _bounceAnim: NumberAnimation {
        id: bounceAnim
        target: root.flickable
        property: root.horizontal ? "contentX" : "contentY"
        duration: Math.round(350 * Appearance.animMultiplier)
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
    }

    // A drag or flick owns the position from its first frame
    property Connections _xMovement: Connections {
        target: xAnim.target
        ignoreUnknownSignals: true
        function onMovementStarted() {
            xAnim.stop();
            bounceAnim.stop();
        }
    }

    property Connections _yMovement: Connections {
        target: yAnim.target
        ignoreUnknownSignals: true
        function onMovementStarted() {
            yAnim.stop();
            bounceAnim.stop();
        }
    }
}
