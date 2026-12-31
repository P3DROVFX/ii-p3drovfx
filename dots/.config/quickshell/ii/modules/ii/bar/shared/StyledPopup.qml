import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.bar.shared.popupMotion
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import "popupMotion/PopupMotionMath.js" as Motion

/**
 * The popup of a bar widget. This file decides when it is open and where its window
 * goes; PopupMotion moves it and PopupStage draws it. How it opens and closes is
 * `motionStyle`, one of PopupMotionStyles.STYLES: "seamless", "bounce" or "morph".
 *
 * The window is placed around everything the card will cross and never follows the
 * animation: moving a layer surface is a round trip to Hyprland.
 */
LazyLoader {
    id: root
    property Item hoverTarget
    default property Item contentItem

    // ── Motion ──────────────────────────────────────────────────────────────
    property string motionStyle: Config.options?.bar?.tooltips?.popupMotion ?? "seamless"
    readonly property PopupMotion motion: PopupMotion {
        styleName: root.motionStyle
        onSettled: value => {
            if (value === 0 && root._isClosing)
                root._finishClose();
        }
    }
    readonly property real popupOpenProgress: root.motion.progress
    /**
     * A popup whose sections are PopupSections can turn around halfway. One that
     * still runs its own entrances cannot: their queued callbacks would land on the
     * second opening, so it finishes closing first, as it always did.
     */
    property bool reversible: root.motion.hasSections

    // For the style that opens over the widget: its shape, and its drawing without
    // the surface, which flies to `faceSlot` (in the card's own coordinates).
    property Item originItem: root.hoverTarget
    property Item faceItem: root._drawnBy(root.hoverTarget)
    property color originColor: Appearance.colors.colLayer1
    property real originRadius: Appearance.rounding.large
    property rect faceSlot: Qt.rect(0, 0, 0, 0)
    // Most hover targets are a bare MouseArea laid over the widget, often holding the
    // popup's own loader: nothing to see in them, the drawing is what they lie on.
    function _drawnBy(target: Item): Item {
        const host = target?.parent ?? null;
        if (!(target instanceof MouseArea) || !host || host.width !== target.width || host.height !== target.height)
            return target;
        return Array.from(target.children).some(child => child.visible && child.width > 0 && child.height > 0) ? target : host;
    }

    /** The screen edge the bar is on. */
    readonly property string side: BarPlacement.vertical ? (BarPlacement.bottom ? "right" : "left") : (BarPlacement.bottom ? "bottom" : "top")

    readonly property real screenWidth: root.item ? root.item.screenWidth : 0
    readonly property real screenHeight: root.item ? root.item.screenHeight : 0
    readonly property bool isScreenSmall: screenHeight > 0 && screenHeight < 800

    readonly property real layoutScale: {
        if (screenHeight <= 0 || !root.contentItem)
            return 1.0;
        // Portrait monitors should use their shorter dimension for sizing too.
        var referenceSize = screenWidth > 0 ? Math.min(screenWidth, screenHeight) : screenHeight;
        var baseScale = Math.max(0.75, Math.min(1.5, referenceSize / 1080.0));
        var barSpace = BarPlacement.vertical ? 0 : Appearance.sizes.barHeight;
        // The wrapped frame and a pinned dock take room from the screen too; a popup sized
        // against the bare screen ran over them.
        var edgeSpace = root.item ? (BarPlacement.vertical ? root.item.edgeInset("top") + root.item.edgeInset("bottom") : root.item.edgeInset(BarPlacement.bottom ? "top" : "bottom") + root.item.dockReserveOn(BarPlacement.bottom ? "bottom" : "top")) : 0;
        var maxAllowedHeight = screenHeight - barSpace - edgeSpace - Appearance.sizes.elevationMargin * 2 - 40;
        var maxAllowedWidth = (screenWidth > 0 ? screenWidth : 1920) * 0.9;
        
        var userMultiplier = Config.options?.bar?.tooltips?.popupScaleMultiplier ?? 1.0;
        var scale = baseScale * userMultiplier;
        // Measure with the actual candidate scale. Using baseScale here made
        // the size guard ignore the user multiplier and allowed oversized popup
        // surfaces to exceed the monitor's safe bounds.
        var scaledHeight = (root.contentItem.implicitHeight + 20) * scale;
        var scaledWidth = (root.contentItem.implicitWidth + 20) * scale;
        if (scaledHeight > maxAllowedHeight) {
            scale = Math.min(scale, Math.max(0.5, maxAllowedHeight / (root.contentItem.implicitHeight + 20)));
        }
        if (scaledWidth > maxAllowedWidth) {
            scale = Math.min(scale, Math.max(0.5, maxAllowedWidth / (root.contentItem.implicitWidth + 20)));
        }
        return scale;
    }
    property int popupRadius: Appearance.rounding.large
    property bool animate: true
    property bool animateHeight: true
    property bool stickyHover: false
    // Keeps a sticky-hover popup open while the pointer is away — e.g. while
    // the user is typing into it. Releasing it re-checks the hover state.
    property bool holdOpen: false
    onHoldOpenChanged: if (!holdOpen) _evaluateStickyState()
    property int keyboardFocus: WlrKeyboardFocus.None

    // Expose active state to child elements so they can trigger animations,
    // exactly like WeatherPopup does for HourlyForecast.
    readonly property bool opened: _computedActive && !root._isClosing

    // ── When it is open ─────────────────────────────────────────────────────
    property bool _popupHovered: false
    property bool _stickyActive: false
    property bool forceClick: false
    // Set false when the user of this popup runs its own focus grab. Hyprland honours only
    // one grab per client, so a second one silently clears the first.
    property bool selfDismiss: true
    readonly property bool _clickMode: BarInteraction.clickToShow || root.forceClick
    // A card over the widget takes the pointer from it, so there the card has to
    // count as the widget or the popup would close as soon as it opened.
    readonly property bool _sticky: root.stickyHover || root.motion.style.overWidget
    readonly property bool _rawHovered: hoverTarget ? (hoverTarget.containsMouse !== undefined ? hoverTarget.containsMouse : (hoverTarget.hovered !== undefined ? hoverTarget.hovered : false)) : false
    // Closed from inside the card with the pointer over the widget: that hover is
    // not a new visit. It counts again once the pointer has left.
    property bool _hoverMuted: false
    readonly property bool _targetHovered: root._rawHovered && !root._hoverMuted
    on_RawHoveredChanged: if (!root._rawHovered && !root._isClosing) root._hoverMuted = false
    property bool _clickActive: false
    property bool _isClosing: false
    property bool _reopenPending: false

    property string popupId: ""
    readonly property string screenName: root.hoverTarget?.QsWindow?.window?.screen?.name ?? root.QsWindow?.window?.screen?.name ?? ""
    readonly property bool _ipcActive: popupId !== "" && GlobalStates.isBarPopupOpen(popupId, screenName)

    readonly property bool _computedActive: _ipcActive || (BarInteraction.enablePopups && (_clickMode ? _clickActive : (_sticky ? _stickyActive : (_targetHovered && _openDebounced))))

    property bool _openDebounced: false

    active: _computedActive || _isClosing

    on_ComputedActiveChanged: {
        if (!_computedActive) {
            _reopenPending = false;
            _isClosing = true;
            root._grabFace();
            // Nothing on screen yet: there is nothing to animate back.
            if (root.motion.progress === 0)
                root._finishClose();
            else
                root.motion.animateTo(0);
        } else if (_isClosing) {
            if (root.reversible) {
                _isClosing = false;
                root.motion.animateTo(1);
            } else {
                _reopenPending = true;
            }
        }
    }

    function _finishClose(): void {
        const reopen = root._reopenPending;
        root._reopenPending = false;
        root.motion.reset(0);
        PopupHandoff.release(root);
        root._isClosing = false;
        root._muteTimer.restart();
        if (reopen)
            Qt.callLater(root._reopen);
    }
    function _reopen(): void {
        if (root._clickMode)
            root._clickActive = true;
        else if (!root._targetHovered)
            return;
        else if (root._sticky)
            root._stickyActive = true;
        else
            root._openDebounced = true;
    }

    /**
     * Whether the next popup may continue this card. One that something else keeps open
     * (a keybind, typing, a nested menu) stays, and the next opens beside it.
     */
    readonly property bool yieldsCard: !root._ipcActive && !root.holdOpen && root.selfDismiss
    /** Another popup continued this card: leave without closing it on screen. */
    function handOver(): void {
        root.close();
        if (root._isClosing)
            root._finishClose();
    }

    // A card over the widget waits for the drawing: without it the widget would blink.
    property var _face: null
    property bool _faceReady: false
    function _grabFace(): void {
        const face = root.motion.style.overWidget ? root.faceItem : null;
        if (!face || face.width < 1 || face.height < 1) {
            root._faceReady = true;
            return;
        }
        const density = 2 * (face.Screen?.devicePixelRatio ?? 1);
        // Keeping the result keeps its image alive.
        const asked = face.grabToImage(result => {
            root._face = result;
            root._faceReady = true;
        }, Qt.size(Math.ceil(face.width * density), Math.ceil(face.height * density)));
        if (!asked)
            root._faceReady = true;
    }

    // The body of the card this popup is about to take over, so it dissolves instead of
    // vanishing: an item cannot be drawn in two windows.
    property var _ghost: null
    property size _ghostSize: Qt.size(0, 0)
    property bool _ghostReady: true
    function _grabGhost(from: var): void {
        const body = from?.contentHost ?? null;
        if (!body || body.width < 1 || body.height < 1 || body.opacity < 0.5)
            return;
        const scale = from.contentScale;
        const density = scale * (body.Screen?.devicePixelRatio ?? 1);
        root._ghostSize = Qt.size(body.width * scale, body.height * scale);
        root._ghostReady = !body.grabToImage(result => {
            root._ghost = result;
            root._ghostReady = true;
        }, Qt.size(Math.ceil(body.width * density), Math.ceil(body.height * density)));
    }

    // The pointer is told it is over the widget a moment after the card is gone.
    readonly property Timer _muteTimer: Timer {
        interval: 120
        onTriggered: if (!root._rawHovered) root._hoverMuted = false
    }

    property QtObject _timers: QtObject {
        property Timer openDebounce: Timer {
            // Sweeping along the bar must not open cards that cover it.
            interval: root.motion.style.overWidget ? 140 : 60
            repeat: false
            onTriggered: {
                if (!root._targetHovered)
                    return;
                if (root._isClosing && !root.reversible)
                    return;
                root._openDebounced = true;
                if (!root._clickMode)
                    root._evaluateStickyState();
            }
        }
        property Timer grace: Timer {
            interval: 100 + Math.max(0, Config.options?.bar?.tooltips?.closeDelay ?? 0)
            onTriggered: {
                if (root._ipcActive || root.holdOpen)
                    return;
                root._popupHovered = false;
                root._stickyActive = false;
            }
        }
    }

    // ── Touch ───────────────────────────────────────────────────────────────
    /**
     * Opening from a real press, not from hover.
     *
     * Click-to-show was still driven entirely by `containsMouse`: a mouse press happens to
     * set that flag on the way in, so a click looked like it worked. A finger does not.
     * There is no hover to synthesise on a touchscreen, and the widgets set
     * `hoverEnabled: !BarInteraction.clickToShow`, so on the touch-first family — the one
     * family where click-to-show is *forced on* — nothing ever set `_clickActive` and the
     * popups simply never appeared.
     *
     * The target's own press signal is the honest trigger, and it fires for a mouse, a
     * finger and a stylus alike. MouseArea and RippleButton both have one; anything else
     * keeps the old behaviour, since `ignoreUnknownSignals` makes an absent signal a no-op
     * rather than an error.
     */
    property real _lastDismissMs: -Infinity
    readonly property int _dismissGuardMs: 350

    /// Off where the host already drives `_clickActive` from its own click handler. Two
    /// things toggling the same flag on one gesture cancel out: the press opens the popup
    /// and the release the host handles closes it again, so it never appears.
    property bool touchToggle: true

    property Connections _touchTrigger: Connections {
        target: (root.touchToggle && (BarInteraction.clickToShow || root.forceClick))
            ? root.hoverTarget : null
        ignoreUnknownSignals: true
        // MouseArea raises `pressed`. RippleButton replaces Control's own pointer handling
        // with an inner MouseArea and only drives `down`, so Control's `pressed` signal
        // never fires there — the two together cover every target the bar actually uses,
        // and ignoreUnknownSignals makes the one a given target lacks a no-op.
        function onPressed(mouse) {
            // A widget that cycles on the right button keeps that press away from the popup.
            if (mouse?.button === Qt.RightButton && root.hoverTarget?.rightClickCycles)
                return;
            root.toggleFromPress();
        }
        function onDownChanged() {
            if (root.hoverTarget?.down)
                root.toggleFromPress();
        }
    }

    /**
     * A press on the widget: open it, or close it if this press is what dismissed it.
     *
     * The focus grab clears on a press outside the popup, and the bar is outside the popup,
     * so tapping the widget while its popup is up arrives here as "closed already". Without
     * the guard this would read that as "closed, so open it" and the popup would never shut
     * from its own button — the one control a finger is certain to find.
     */
    function toggleFromPress() {
        if (Date.now() - root._lastDismissMs < root._dismissGuardMs)
            return;
        if (root._ipcActive && root.popupId !== "") {
            GlobalStates.closeBarPopup(root.popupId, root.screenName);
            root._lastDismissMs = Date.now();
            return;
        }
        if (root._clickActive) {
            root.close();
            root._lastDismissMs = Date.now();
            return;
        }
        if (root._isClosing && !root.reversible) {
            root._reopenPending = true;
            return;
        }
        root._clickActive = true;
    }

    // Dismiss the popup regardless of which mode opened it (click, sticky hover or plain hover).
    function close() {
        if (root.motion.style.overWidget && !root._clickMode)
            root._hoverMuted = true;
        if (root._ipcActive && root.popupId !== "") {
            GlobalStates.closeBarPopup(root.popupId, root.screenName);
        }
        _clickActive = false;
        _stickyActive = false;
        _openDebounced = false;
        _popupHovered = false;
        _timers.openDebounce.stop();
        _timers.grace.stop();
    }

    function _evaluateStickyState() {
        if (!_sticky)
            return;

        if (_isClosing && !root.reversible) {
            if (_targetHovered)
                _reopenPending = true;
            return;
        }

        if ((_targetHovered && (_openDebounced || !root.motion.style.overWidget)) || _popupHovered) {
            _stickyActive = true;
            _timers.grace.stop();
        } else if (_stickyActive && !_targetHovered && !_timers.grace.running) {
            _timers.grace.start();
        }
    }

    on_TargetHoveredChanged: {
        if (_targetHovered) {
            if (_isClosing && !root.reversible)
                _reopenPending = true;
            _timers.grace.stop();
            _timers.openDebounce.restart();
        } else {
            _timers.openDebounce.stop();
            _openDebounced = false;
            _reopenPending = false;
        }

        // Deliberately not opening from hover in click mode. A mouse press happens to set
        // containsMouse on its way in, which is the only reason opening from hover ever
        // looked like clicking — and it fires *before* the press signal, so leaving it here
        // made the press arrive at an already-open popup and shut it again. One trigger:
        // toggleFromPress.
        if (!_clickMode)
            _evaluateStickyState();
    }

    onActiveChanged: {
        if (!active) {
            _popupHovered = false;
            _isClosing = false;
            _openDebounced = false;
            _timers.openDebounce.stop();
            _timers.grace.stop();
            // A host with an `active` of its own can take the window away mid-flight.
            root.motion.reset(0);
            PopupHandoff.release(root);
            _face = null;
            _faceReady = false;
            _ghost = null;
            _ghostReady = true;
        }
    }

    Component.onDestruction: PopupHandoff.release(root)

    component: PanelWindow {
        id: popupWindow
        WlrLayershell.keyboardFocus: root.keyboardFocus
        WlrLayershell.namespace: "quickshell:popup"
        WlrLayershell.layer: WlrLayer.Overlay
        exclusionMode: ExclusionMode.Ignore
        exclusiveZone: 0
        color: "transparent"

        readonly property real screenWidth: popupWindow.screen?.width ?? 0
        readonly property real screenHeight: popupWindow.screen?.height ?? 0

        // The sidebars push the vertical bar inward (TopLayerPanel offsets the bar's x by
        // the same animated width). The popup is anchored by layer-shell margins, which know
        // nothing about that push, so it must add the offset itself — otherwise it stays at
        // the bar's resting position and ends up underneath the open sidebar. Same side,
        // same monitor, following the animated clock so the popup tracks the motion both ways.
        readonly property real sidebarPush: {
            const screenName = popupWindow.screen?.name ?? "";
            if (screenName === "")
                return 0;
            if (!BarPlacement.bottom && screenName === GlobalStates.effectiveLeftMonitor)
                return GlobalStates.animatedLeftSidebarWidth;
            if (BarPlacement.bottom && screenName === GlobalStates.effectiveRightMonitor)
                return GlobalStates.animatedRightSidebarWidth;
            return 0;
        }

        // Room the popup must leave at each screen edge besides the bar: the wrapped frame's
        // ring and a pinned dock's exclusive zone. The window ignores the compositor's zones
        // (it is placed from the screen edge, like the bar), so it has to add them itself —
        // clamped to the bare screen, a popup near an end of the bar sat on the frame and
        // over a dock lying beside the widget. The popup's elevation margin then keeps the
        // same gap from the frame and the dock that it keeps from the bar.
        readonly property string screenName: popupWindow.screen?.name ?? ""
        readonly property real frameInset: Config.options?.appearance?.fakeScreenRounding === 3 ? (Config.options?.appearance?.wrappedFrameThickness ?? 0) : 0
        readonly property var dockInset: (Config.options?.dock?.enable ?? false) ? (GlobalStates.dockInsets[popupWindow.screenName] ?? null) : null
        function dockReserveOn(side) {
            return (popupWindow.dockInset && popupWindow.dockInset.side === side) ? (popupWindow.dockInset.reserved ?? 0) : 0;
        }
        function edgeInset(side) {
            return popupWindow.frameInset + popupWindow.dockReserveOn(side);
        }
        // The bar's own edge: the bar's zone already covers the frame there, so only a dock
        // pinned on that same edge pushes the popup further in.
        readonly property real barSideDock: popupWindow.dockReserveOn(root.side)

        // ── Geometry ────────────────────────────────────────────────────────
        // All of it in screen coordinates.
        readonly property real targetWidth: ((root.contentItem?.implicitWidth ?? 0) + stage.padding * 2) * root.layoutScale
        readonly property real targetHeight: ((root.contentItem?.implicitHeight ?? 0) + stage.padding * 2) * root.layoutScale
        readonly property real gap: Appearance.sizes.elevationMargin
        // From the screen's edge to the bar's inner one.
        readonly property real barDepth: (BarPlacement.vertical ? Appearance.sizes.verticalBarWidth + popupWindow.sidebarPush : Appearance.sizes.barHeight)
            + popupWindow.barSideDock
        property rect surface: Qt.rect(0, 0, 1, 1)
        // The push at the time of measuring; the margins add what it moved since.
        property real _measuredPush: 0
        property bool _measured: false

        function _homeRect(): var {
            const item = root.originItem ?? root.hoverTarget;
            const win = item?.QsWindow?.window ?? null;
            if (!item || !win)
                return { x: popupWindow.screenWidth / 2, y: 0, w: 1, h: 1 };
            const a = item.mapToItem(null, 0, 0);
            const b = item.mapToItem(null, item.width, item.height);
            // A bar window is as long as its edge and sits against it.
            const winX = root.side === "right" ? popupWindow.screenWidth - win.width : 0;
            const winY = root.side === "bottom" ? popupWindow.screenHeight - win.height : 0;
            return { x: a.x + winX, y: a.y + winY, w: b.x - a.x, h: b.y - a.y };
        }

        // `glide` lets the card on screen travel to where it now belongs.
        function _place(glide: bool): void {
            if (!(popupWindow.targetWidth > 0 && popupWindow.screenWidth > 0))
                return;
            const style = root.motion.style;
            const vertical = BarPlacement.vertical;
            const home = popupWindow._homeRect();
            // Where a card outside the bar starts, and its bounds along the bar.
            const depth = popupWindow.barDepth + popupWindow.gap;
            const inner = root.side === "bottom" ? popupWindow.screenHeight - depth : root.side === "right" ? popupWindow.screenWidth - depth : depth;
            const lo = popupWindow.edgeInset(vertical ? "top" : "left") + popupWindow.gap;
            const hi = (vertical ? popupWindow.screenHeight : popupWindow.screenWidth) - popupWindow.edgeInset(vertical ? "bottom" : "right") - popupWindow.gap;
            const rest = Motion.restRect(style, home, popupWindow.targetWidth, popupWindow.targetHeight, root.side, inner, lo, hi);
            const from = popupWindow.started ? null : PopupHandoff.candidateFor(root)?.item?.stage ?? null;
            const crossed = [Motion.seedRect(style, home, rest, root.side)];
            if (from)
                crossed.push({ x: from.cardX + from.origin.x, y: from.cardY + from.origin.y, w: from.cardWidth, h: from.cardHeight });
            popupWindow.surface = popupWindow._surfaceAround(rest, crossed, popupWindow.started);
            popupWindow._measuredPush = popupWindow.sidebarPush;
            popupWindow._measured = true;
            stage.place(home, rest, glide);
        }

        // What the window has to cover: the card at rest, the way there and back, the
        // overshoot and the shadow. Once on screen it only grows, and by more than it was
        // asked to, so content that grows frame by frame does not resize it every frame.
        // Growing towards the top or the left moves the window's corner, and until the next
        // frame arrives the compositor shows the old one there: that side has room to spare
        // from the start.
        function _surfaceAround(rest: var, crossed: var, shown: bool): rect {
            const now = popupWindow.surface;
            const gap = popupWindow.gap;
            const room = shown ? 0 : gap + Math.ceil(0.04 * Math.max(rest.w, rest.h));
            const all = crossed.map(r => ({ x: r.x - room, y: r.y - room, w: r.w + room * 2, h: r.h + room * 2 }));
            all.push({ x: rest.x - gap - room, y: rest.y - gap - room, w: rest.w + (gap + room) * 2, h: rest.h + (gap + room) * 2 });
            if (shown)
                all.push({ x: now.x, y: now.y, w: now.width, h: now.height });
            let x0 = Math.max(0, Math.floor(Math.min(...all.map(r => r.x))));
            let y0 = Math.max(0, Math.floor(Math.min(...all.map(r => r.y))));
            let x1 = Math.min(popupWindow.screenWidth, Math.ceil(Math.max(...all.map(r => r.x + r.w))));
            let y1 = Math.min(popupWindow.screenHeight, Math.ceil(Math.max(...all.map(r => r.y + r.h))));
            if (root.side === "top" && shown && y1 > now.y + now.height)
                y1 = Math.min(popupWindow.screenHeight, y1 + 64);
            else if (root.side === "left" && shown && x1 > now.x + now.width)
                x1 = Math.min(popupWindow.screenWidth, x1 + 64);
            else if (root.side === "bottom" && (!shown || y0 < now.y))
                y0 = Math.max(0, y0 - 240);
            else if (root.side === "right" && (!shown || x0 < now.x))
                x0 = Math.max(0, x0 - 240);
            return Qt.rect(x0, y0, x1 - x0, y1 - y0);
        }

        // Content that grows or shrinks while it is open.
        onTargetWidthChanged: Qt.callLater(popupWindow._resized)
        onTargetHeightChanged: Qt.callLater(popupWindow._resized)
        function _resized(): void {
            if (popupWindow._measured && !root._isClosing)
                popupWindow._place(popupWindow.started && root.animate && root.animateHeight);
        }
        // The widget changed size or place under its popup (many widen on hover), or the
        // popup belongs to another one now: wait for it to settle, then follow.
        readonly property string _homeKey: {
            const item = root.originItem;
            return [item, item?.x, item?.y, item?.width, item?.height, popupWindow.barDepth - popupWindow.sidebarPush,
                popupWindow.edgeInset("top"), popupWindow.edgeInset("bottom"), popupWindow.edgeInset("left"), popupWindow.edgeInset("right"),
                popupWindow.screenWidth, popupWindow.screenHeight].join();
        }
        on_HomeKeyChanged: homeSettled.restart()
        Timer {
            id: homeSettled
            interval: 80
            onTriggered: {
                if (popupWindow._measured && !root._isClosing)
                    popupWindow._place(popupWindow.started);
            }
        }

        anchors {
            top: root.side !== "bottom"
            bottom: root.side === "bottom"
            left: root.side !== "right"
            right: root.side === "right"
        }
        readonly property real _pushed: popupWindow.sidebarPush - popupWindow._measuredPush
        margins {
            top: popupWindow.surface.y
            bottom: popupWindow.screenHeight - popupWindow.surface.y - popupWindow.surface.height
            left: popupWindow.surface.x + popupWindow._pushed
            right: popupWindow.screenWidth - popupWindow.surface.x - popupWindow.surface.width + popupWindow._pushed
        }
        implicitWidth: popupWindow.surface.width
        implicitHeight: popupWindow.surface.height

        // The card at rest, not the moving one: transforms do not emit the signals a
        // Region listens to. Closing, the bar underneath can be used again at once.
        Item { id: nothing; width: 0; height: 0 }
        mask: Region {
            item: root._isClosing ? nothing : stage.cardArea
        }

        property bool _dismissGrabArmed: false

        HyprlandFocusGrab {
            id: dismissGrab
            windows: [popupWindow]
            active: !root._ipcActive && root.selfDismiss && (BarInteraction.clickToShow || root.forceClick) && root._computedActive && popupWindow._dismissGrabArmed
            onCleared: () => {
                // A host can take over dismissal while a nested menu is open.
                if (!root.selfDismiss || root._ipcActive)
                    return;
                // Stamped so a press on the widget that caused this clear is understood as
                // the dismissal it was, instead of reopening what it just closed.
                root._lastDismissMs = Date.now();
                root._clickActive = false;
            }
        }

        // Other shell modules (sidebars, cheatsheet, usage stats) run a HyprlandFocusGrab
        // that routes ALL pointer input to their grabbed windows. With such a grab active,
        // hover and clicks aimed at this popup were silently denied. Joining the shared
        // grab as persistent lets the compositor deliver input here while a module is
        // open — the same mechanism BarWindow.qml already uses for the bar itself.
        // Click-to-show popups are excluded: they run their own dismissGrab above.
        readonly property bool joinsSharedGrab: !(root.selfDismiss
            && (BarInteraction.clickToShow || root.forceClick)) || root._ipcActive

        onJoinsSharedGrabChanged: updateSharedGrabMembership()

        function updateSharedGrabMembership() {
            if (popupWindow.joinsSharedGrab && root.active)
                GlobalFocusGrab.addPersistent(popupWindow);
            else
                GlobalFocusGrab.removePersistent(popupWindow);
        }

        Component.onDestruction: GlobalFocusGrab.removePersistent(popupWindow)

        // ── Start ───────────────────────────────────────────────────────────
        // Mapping a surface takes Hyprland a few frames. The motion starts on the first
        // one that is on screen, instead of after a fixed pause.
        // Until then nothing is drawn, so the widget stays in view.
        property bool presented: false
        property bool started: false
        // Content that loads late resizes the window right after it maps: the card would
        // start in one still too small for it.
        readonly property bool fitted: Math.abs(popupWindow.width - popupWindow.surface.width) < 1
            && Math.abs(popupWindow.height - popupWindow.surface.height) < 1
        readonly property bool ready: popupWindow.presented && popupWindow.fitted && root._faceReady && root._ghostReady
        onReadyChanged: popupWindow._start()
        function _start(): void {
            if (popupWindow.started || root._isClosing)
                return;
            presentFallback.stop();
            const from = PopupHandoff.candidateFor(root);
            popupWindow.started = true;
            PopupHandoff.current = root;
            if (from?.item) {
                stage.takeFrom(from.item.stage);
                from.handOver();
            }
            root.motion.animateTo(1);
        }
        Timer {
            id: presentFallback
            interval: 160
            running: true
            onTriggered: popupWindow._start()
        }
        Connections {
            target: stage.Window.window
            enabled: !popupWindow.presented
            function onFrameSwapped() { popupWindow.presented = true; }
        }

        Connections {
            target: root
            function onActiveChanged() {
                popupWindow.updateSharedGrabMembership();
            }
            function on_ComputedActiveChanged() {
                if (root._computedActive && root.selfDismiss && !root._ipcActive) {
                    popupWindow._dismissGrabArmed = false;
                    dismissGrabArmTimer.restart();
                } else {
                    dismissGrabArmTimer.stop();
                    popupWindow._dismissGrabArmed = false;
                }
            }
        }

        Component.onCompleted: {
            if (root.selfDismiss && root._clickMode && !root._ipcActive)
                dismissGrabArmTimer.restart();
            root.motion.reset(0);
            root._grabFace();
            root._grabGhost(PopupHandoff.candidateFor(root)?.item?.stage ?? null);
            popupWindow._place(false);
            popupWindow.updateSharedGrabMembership();
        }

        Timer {
            id: dismissGrabArmTimer
            interval: 250
            onTriggered: popupWindow._dismissGrabArmed = true
        }

        // ── Drawing ─────────────────────────────────────────────────────────
        readonly property alias stage: stage
        PopupStage {
            id: stage
            anchors.fill: parent
            opacity: popupWindow.started ? 1 : 0
            motion: root.motion
            side: root.side
            // From the size the window has, not the one it asked for: until Hyprland
            // answers, a window held by its far edge is still where it was.
            origin: Qt.point(root.side === "right" ? popupWindow.surface.x + popupWindow.surface.width - popupWindow.width : popupWindow.surface.x,
                root.side === "bottom" ? popupWindow.surface.y + popupWindow.surface.height - popupWindow.height : popupWindow.surface.y)
            surfaceColor: Config.options.appearance.transparency.popups ? Appearance.colors.colLayer0 : Appearance.m3colors.m3surfaceContainer
            shadowOpacity: Config.options.appearance.transparency.popups || Config.options.appearance.transparency.enable ? 0 : Appearance.colors.colShadow.a
            cardRadius: root.popupRadius
            widgetColor: root.originColor
            widgetRadius: root.originRadius
            faceUrl: root._face?.url?.toString() ?? ""
            faceSize: Qt.size(root.faceItem?.width ?? 0, root.faceItem?.height ?? 0)
            faceSlot: root.faceSlot
            ghostUrl: root._ghost?.url?.toString() ?? ""
            ghostSize: root._ghostSize
            contentWidth: root.contentItem?.implicitWidth ?? 0
            contentHeight: root.contentItem?.implicitHeight ?? 0
            contentScale: root.layoutScale
        }
        ShellRegionTarget {
            target: stage.cardArea
            label: Translation.tr("Popup")
            namespace: "quickshell:popup"
        }
        // On the stage, which holds the content: an item beside it stops hearing the pointer
        // over anything in there that takes hover. The mask keeps it to the card.
        HoverHandler {
            parent: stage
            onHoveredChanged: {
                root._popupHovered = hovered;
                root._evaluateStickyState();
            }
        }

        // contentItem is owned by root, which is a LazyLoader (not an Item), so it
        // outlives this window. Detach it before the window's item tree is torn down,
        // otherwise it keeps a dangling visual parent and anchors into freed items.
        Item {
            Component.onCompleted: {
                const content = root.contentItem;
                if (!content)
                    return;
                content.parent = stage.contentHost;
                content.anchors.centerIn = undefined;
                content.anchors.top = undefined;
                content.anchors.bottom = undefined;
                content.anchors.left = undefined;
                content.anchors.right = undefined;
                content.anchors.fill = stage.contentHost;
            }
            Component.onDestruction: {
                if (!root?.contentItem)
                    return;
                root.contentItem.anchors.fill = undefined;
                root.contentItem.parent = null;
            }
        }
    }
}
