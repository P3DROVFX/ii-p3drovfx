pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.modules.common
import qs.services

/**
 * The scrcpy mirror the Phone sidebar shows inside itself.
 *
 * Wayland has no window embedding, so the picture and the touches are carried
 * separately:
 *
 *   • The picture is a `ScreencopyView` of scrcpy's own toplevel, which the
 *     page draws like any other item — rounded, clipped, animated with the
 *     panel. Nothing is copied through main memory and no v4l2 loopback,
 *     kernel module or re-encode is involved.
 *
 *   • The touches are the real thing. The scrcpy window waits off the side of
 *     every monitor and, while the page is settled, is moved to sit exactly
 *     under the picture and pinned there. The panel cuts that rectangle out of
 *     its input region, so a click lands on scrcpy at the very coordinates the
 *     user aimed at, and scrcpy does what it has always done with it —
 *     multi-touch, scrolling, the keyboard, text input, the clipboard. The
 *     window itself is never seen: the panel paints over every pixel of it.
 *
 * The window is only attached while it is fully covered. Anything that can
 * uncover it — a page that is still sliding, a closing sidebar — parks it
 * again first.
 */
Singleton {
    id: root

    // The session manager names windows `ii-phone-<type>-<id>`, and Hyprland's
    // rules for this one match on that title.
    readonly property string sessionId: "embed"
    readonly property string sessionType: "embed"
    readonly property string windowTitle: "ii-phone-" + root.sessionType + "-" + root.sessionId
    /** Where the window waits when nothing is showing it. Far past any real
     *  monitor: a special workspace was the obvious place, but Hyprland pulls
     *  one into view the moment a window is assigned to it and reads no
     *  spelling of the `silent` that would stop it — which put an empty
     *  scratchpad, overlay and all, on screen at every start. */
    readonly property int parkCoordinate: 99000

    // ─── Leases held by the page ──────────────────────────────
    /** The page wants a live picture. Dropping it stops scrcpy after a grace. */
    property bool wanted: false
    /** The page is settled and fully covering `touchRect`, so the window may
     *  be attached underneath it. */
    property bool touchWanted: false
    /** Where the picture is, in the panel surface's own coordinates. The
     *  screen position is worked out from the layer surface itself rather than
     *  from anchors and margins here, because a bar's exclusive zone moves a
     *  layer surface without anything in QML saying so. */
    property rect touchRect: Qt.rect(0, 0, 0, 0)
    property string layerNamespace: ""
    property string screenName: ""
    /** The ii tools app holding the mirror instead of the sidebar, or null:
     *  { pid, rect, settled, radius }, the rectangle in its window's own
     *  coordinates. A window of its own cannot cut a hole in its input region
     *  for the scrcpy window beneath, so there the real window sits on top of
     *  the picture's place, moving with the app. The sidebar, while it asks
     *  for the mirror, comes first. */
    property var host: null
    readonly property bool hosted: !root.wanted && root.host !== null
    readonly property bool _needed: root.wanted || root.hosted
    readonly property bool _settled: root.hosted ? root.host.settled === true : root.touchWanted
    readonly property rect _rect: root.hosted ? root.host.rect : root.touchRect
    readonly property int _radius: root.hosted ? root.host.radius : root.cornerRadius
    onHostedChanged: root._placedAttached = false

    /** Matched to the frame's corner radius. The window sits exactly under the
     *  frame, so square corners would poke past the rounded picture and smear
     *  through the panel's blur; rounding it is what lets the frame do without
     *  a bezel to hide them behind. */
    property int cornerRadius: 0

    // ─── Session state ────────────────────────────────────────
    readonly property bool running: PhoneScrcpyService.embedRunning
    readonly property bool launching: PhoneScrcpyService.embedLaunching
    readonly property string lastError: PhoneScrcpyService.embedError
    readonly property bool available: PhoneScrcpyService.available && KdeConnectService.adbReachable

    /** scrcpy's window, once it exists. The loop reads every title, so the
     *  binding re-runs when one changes rather than only when the list does. */
    readonly property Toplevel toplevel: {
        const list = ToplevelManager.toplevels?.values ?? [];
        for (let i = 0; i < list.length; i++) {
            if (list[i] && list[i].title === root.windowTitle)
                return list[i];
        }
        return null;
    }

    /** True once the window is sitting under `touchRect` and taking input. */
    property bool attached: false

    // ─── Phone geometry ───────────────────────────────────────
    property int deviceWidth: 0
    property int deviceHeight: 0
    /** Falls back to a 20:9 phone until the real size comes back, so the
     *  frame never has to jump once it does. */
    readonly property real deviceAspect: (deviceWidth > 0 && deviceHeight > 0)
        ? (deviceWidth / deviceHeight)
        : (9 / 20)

    // The floating mirror's orientation. `wm size` is the natural (portrait) size and never
    // changes on rotation, so the live shape comes from scrcpy itself: its session manager
    // reports the video size it decodes (`video_size`), which flips when the phone rotates.
    // The sidebar embed keeps using the natural size above.
    property bool landscape: false

    readonly property int mirrorWidth: {
        if (deviceWidth > 0 && deviceHeight > 0)
            return landscape === (deviceWidth > deviceHeight) ? deviceWidth : deviceHeight;
        return landscape ? 2340 : 1080;
    }
    readonly property int mirrorHeight: {
        if (deviceWidth > 0 && deviceHeight > 0)
            return landscape === (deviceWidth > deviceHeight) ? deviceHeight : deviceWidth;
        return landscape ? 1080 : 2340;
    }
    readonly property real mirrorAspect: mirrorWidth / mirrorHeight

    function updateStreamSize(width: int, height: int): void {
        if (width > 0 && height > 0)
            root.landscape = width > height;
    }

    function resetMirrorOrientation(): void {
        root.landscape = false;
    }

    // ─── Session lifecycle ────────────────────────────────────

    /** How long a mirror stays up after its page goes away. The sidebar drops
     *  its content aggressively once closed, so without this every trip back
     *  to the Phone tab paid for a fresh connection; the phone keeps encoding
     *  for that long, which is why it is bounded and configurable. */
    readonly property int keepWarmMs: Math.max(0,
        Config.options?.phone?.scrcpy?.embed?.keepWarmSeconds ?? 120) * 1000

    Timer {
        id: stopGrace
        interval: Math.max(1000, root.keepWarmMs)
        repeat: false
        onTriggered: if (!root._needed) root._stopNow()
    }

    on_NeededChanged: {
        if (root._needed) {
            stopGrace.stop();
            root._start();
        } else {
            launchDebounce.stop();
            startFallback.stop();
            root.touchWanted = false;
            if (root.running || root.launching)
                stopGrace.restart();
        }
    }

    // The encoder is sized from the frame, so starting before the page has
    // measured itself asks the phone for a stream that is then scaled up to
    // fill a frame it was never meant for.
    function _start(): void {
        if (root.running || root.launching) {
            // Already up: only the placement can be stale.
            root._schedulePlacement();
            return;
        }
        // Even a measured frame is still growing into place on the way in,
        // and the encoder is sized once: what it wants is the rectangle the
        // frame comes to rest on, not the first one it reports.
        launchDebounce.restart();
        startFallback.restart();
    }

    Timer {
        id: launchDebounce
        interval: 220
        repeat: false
        onTriggered: {
            if (!root._needed || root.running || root.launching)
                return;
            if (root._rect.height <= 0)
                return;
            root._launchNow();
        }
    }

    function _launchNow(): void {
        launchDebounce.stop();
        startFallback.stop();
        // A mirror this engine never asked for is one kept warm across a
        // config reload: the shell has no way to take the old session over,
        // and starting beside it would leave two scrcpy windows fighting for
        // the same frame.
        if (root.toplevel && !root.running) {
            PhoneScrcpyService.stopEmbed();
            root.toplevel.close();
        }
        root._probeDeviceSize();
        PhoneScrcpyService.launchEmbed(root._streamSize());
    }

    // A frame that never reports a size must not mean a mirror that never
    // opens; the floor in _streamSize() covers what it is started with.
    Timer {
        id: startFallback
        interval: 600
        repeat: false
        onTriggered: if (root._needed && !root.running && !root.launching) root._launchNow()
    }

    // The manager outlives a config reload with this session still running,
    // and the shell that comes back has no memory of it. Saying so repeatedly
    // is what makes "nobody is asking for it any more" something the manager
    // can notice at all.
    Timer {
        id: keepalive
        interval: 5000
        repeat: true
        // Also while the session is only being kept warm: the manager drops
        // anything that stops asking for itself, page or no page.
        running: root.running && (root._needed || stopGrace.running)
        triggeredOnStart: true
        onTriggered: PhoneScrcpyService.keepEmbedAlive()
    }

    // A config reload takes this singleton down while the window is still
    // attached — and the panel that was covering it goes with it, so for the
    // moment before the next engine notices the stray, it would simply be a
    // scrcpy window sitting on the desktop. Parking it first is cheap.
    Component.onDestruction: root._park()

    function _stopNow(): void {
        root._park();
        PhoneScrcpyService.stopEmbed();
        root.attached = false;
    }

    /** The encoded stream is capped to what the panel actually shows: a phone
     *  streaming 1080x2340 into a 400-pixel-wide frame spends the whole budget
     *  on pixels that are thrown away at the first scale. */
    function _streamSize(): int {
        // scrcpy caps the longer side, which is the height for a phone held
        // upright and the width once it is turned over.
        const side = Math.round(Math.max(root._rect.width, root._rect.height));
        if (side <= 0)
            return 1024;
        return Math.max(480, Math.min(1440, Math.round(side * root._screenScale())));
    }

    function _screenScale(): real {
        const wanted = String(root.screenName || "");
        const screens = Quickshell.screens ?? [];
        for (let i = 0; i < screens.length; i++) {
            if (screens[i].name === wanted)
                return Math.max(1, Math.min(2, screens[i].devicePixelRatio || 1));
        }
        return 1;
    }

    // ─── Placement ────────────────────────────────────────────

    // Geometry arrives as a stream while the panel resizes or the page
    // settles; Hyprland only needs the value it comes to rest on.
    Timer {
        id: placementDebounce
        interval: 60
        repeat: false
        onTriggered: root._applyPlacement()
    }

    function _schedulePlacement(): void {
        placementDebounce.restart();
    }

    on_RectChanged: {
        root._schedulePlacement();
        // Every change pushes the launch back, so it lands on the size the
        // frame settles at rather than on one it passes through.
        if (root._needed && !root.running && !root.launching)
            launchDebounce.restart();
    }
    on_SettledChanged: root._schedulePlacement()
    on_RadiusChanged: {
        root._placedAttached = false;
        root._schedulePlacement();
    }
    onToplevelChanged: {
        if (root.toplevel) {
            pointerFix.pass = 0;
            pointerFix.restart();
            root._schedulePlacement();
            if (!root._needed)
                strayCheck.restart();
        } else {
            root.attached = false;
            strayCheck.stop();
        }
    }

    // A config reload hands the session manager, and every scrcpy under it,
    // to the new engine — but nothing here remembers having asked for one.
    // Every other session type has a window the user can close; this one is
    // invisible by design, so left behind it would keep the phone encoding
    // video for nobody. The delay is only there to let an ordinary launch
    // claim its own window first.
    Timer {
        id: strayCheck
        interval: 1500
        repeat: false
        onTriggered: {
            if (root._needed || root.running || root.launching || !root.toplevel)
                return;
            // Told to the manager for its bookkeeping, and asked of the window
            // itself in case this engine inherited neither.
            PhoneScrcpyService.stopEmbed();
            root.toplevel.close();
        }
    }

    // What was last sent, so an unchanged rectangle never becomes an IPC call.
    property rect _placedRect: Qt.rect(0, 0, 0, 0)
    property bool _placedAttached: false

    function _applyPlacement(): void {
        if (!root.toplevel)
            return;

        if (!root._settled || !root._needed) {
            root._park();
            return;
        }

        const r = root._rect;
        const rw = Math.round(r.width);
        const rh = Math.round(r.height);
        const rx = Math.round(r.x);
        const ry = Math.round(r.y);
        if (rw < 16 || rh < 16)
            return;

        if (root._placedAttached
            && root._placedRect.x === rx && root._placedRect.y === ry
            && root._placedRect.width === rw && root._placedRect.height === rh)
            return;

        // Resizing with `exact` keeps the window centred on where it was, so
        // the size has to land before the position, or the move would correct
        // a rectangle that is about to shift again.
        const ops = root._luaFindWindow()
            + (root.hosted ? root._luaFindHost() : root._luaFindPanel() + root._luaAttachToPanelScreen())
            + `hl.dispatch(hl.dsp.window.resize({window=w,x=${rw},y=${rh},exact=true})) `
            + `hl.dispatch(hl.dsp.window.move({window=w,x=lx+${rx},y=ly+${ry},exact=true})) `
            + (root.hosted ? `hl.dispatch(hl.dsp.window.alter_zorder({window=w,mode="top"})) ` : `if not w.pinned then hl.dispatch(hl.dsp.window.pin({window=w})) end `)
            + `hl.dispatch(hl.dsp.window.set_prop({window=w,rounding=${Math.max(0, root._radius)}})) `;
        Hyprland.dispatch(root._luaWrap(ops));

        root._placedRect = Qt.rect(rx, ry, rw, rh);
        root._placedAttached = true;
        root.attached = true;
    }

    /** Puts the window back on the rectangle the frame is asking for, after
     *  something outside the shell has moved or resized it. The phone's size
     *  is re-read at the same time, so a handset that was turned over ends up
     *  with a frame that follows it rather than one that fights it. */
    function reassertGeometry(): void {
        root._probeDeviceSize();
        root._placedAttached = false;
        root._schedulePlacement();
    }

    function _park(): void {
        if (!root._placedAttached)
            return;
        root._placedAttached = false;
        root._placedRect = Qt.rect(0, 0, 0, 0);
        root.attached = false;
        if (!root.toplevel)
            return;
        // Unpinned first: a pinned window belongs to every workspace at once,
        // and letting go of it is also what stops it following the user around
        // while it waits out of sight.
        const ops = root._luaFindWindow()
            + `if w.pinned then hl.dispatch(hl.dsp.window.pin({window=w})) end `
            + `hl.dispatch(hl.dsp.window.move({window=w,x=${root.parkCoordinate},y=${root.parkCoordinate},exact=true})) `;
        Hyprland.dispatch(root._luaWrap(ops));
    }

    // Hyprland's IPC takes one Lua expression, so everything a placement does
    // travels as a single call rather than four round trips.
    function _luaWrap(ops: string): string {
        return `(function() ${ops} return hl.dsp.no_op() end)()`;
    }

    function _luaFindWindow(): string {
        return `local t="${root.windowTitle}" local w `
            + `for _,v in ipairs(hl.get_windows()) do if v.title==t then w=v end end `
            + `if not w then return hl.dsp.no_op() end `;
    }

    /** The panel's layer surface: its own position is what the cut-out's
     *  coordinates are relative to, and a surface that is not mapped has no
     *  cut-out to sit under. */
    function _luaFindPanel(): string {
        return `local ns="${root.layerNamespace}" local sn="${root.screenName}" local lx,ly,mon `
            + `for _,l in ipairs(hl.get_layers()) do `
            + `if l.namespace==ns and (sn=="" or not l.monitor or l.monitor.name==sn) then `
            + `lx=l.x ly=l.y mon=l.monitor `
            + `if sn=="" or (l.monitor and l.monitor.name==sn) then break end end end `
            + `if not lx then return hl.dsp.no_op() end `;
    }

    /** The app's window, by its process: where it is, and on its workspace. The
     *  mirror is not pinned there, so it stays behind with the app when the
     *  workspace changes. */
    function _luaFindHost(): string {
        return `local a for _,v in ipairs(hl.get_windows()) do if v.pid==${root.host.pid} or (not a and v.title=="ii tools") then a=v end end `
            + `if not a then return hl.dsp.no_op() end local lx,ly=a.at.x,a.at.y `
            + `if w.pinned then hl.dispatch(hl.dsp.window.pin({window=w})) end `
            + `if a.workspace and (not w.workspace or w.workspace.id~=a.workspace.id) then `
            + `hl.dispatch(hl.dsp.window.move({window=w,workspace=a.workspace,follow=false})) end `;
    }

    /** Pinned windows belong to one monitor, so the window has to reach the
     *  panel's monitor before it is pinned to it. */
    function _luaAttachToPanelScreen(): string {
        return `local ws=mon and mon.active_workspace or hl.get_active_workspace() `
            + `if ws and (not w.workspace or w.workspace.id~=ws.id) then `
            + `hl.dispatch(hl.dsp.window.move({window=w,workspace=ws,follow=false})) end `;
    }

    // Hyprland says nothing while a window is dragged or resized, so while the mirror sits on
    // the app its place is compared there twice a second, and moved only when it is off.
    Timer {
        interval: 500
        repeat: true
        running: root.attached && root.hosted
        onTriggered: Hyprland.dispatch(root._luaWrap(root._luaFindWindow() + root._luaFindHost()
            + `local x,y=lx+${root._placedRect.x},ly+${root._placedRect.y} `
            + `if w.at and (math.abs(w.at.x-x)>1 or math.abs(w.at.y-y)>1) then `
            + `hl.dispatch(hl.dsp.window.move({window=w,x=x,y=y,exact=true})) end `))
    }

    // A pinned window follows the workspace, but it lands wherever it was left
    // when the monitor's layout shifts under it.
    Connections {
        target: Hyprland
        enabled: root.attached
        ignoreUnknownSignals: true
        function onRawEvent(event): void {
            switch (event.name) {
            case "workspace":
            case "focusedmon":
            case "openlayer":
            case "closelayer":
            case "monitoradded":
            case "monitorremoved":
                root._placedAttached = false;
                root._schedulePlacement();
                break;
            // Under an app the window has to follow it, and stay above it.
            case "activewindowv2":
            case "movewindowv2":
            case "changefloatingmode":
            case "fullscreen":
                if (root.hosted) {
                    root._placedAttached = false;
                    root._schedulePlacement();
                }
            }
        }
    }

    // ─── Phone keys ───────────────────────────────────────────
    // One-shot and rare, so the ~120 ms `adb shell input` costs is invisible
    // next to keeping a shell open on the phone for the whole session.
    function sendKey(keycode: string): void {
        if (!keycode || !KdeConnectService.adbReachable)
            return;
        Quickshell.execDetached(["adb"]
            .concat(KdeConnectService.adbTargetArgs())
            .concat(["shell", "input", "keyevent", keycode]));
    }

    function goHome(): void { root.sendKey("KEYCODE_HOME"); }
    function goBack(): void { root.sendKey("KEYCODE_BACK"); }
    function goRecents(): void { root.sendKey("KEYCODE_APP_SWITCH"); }
    function togglePower(): void { root.sendKey("KEYCODE_POWER"); }
    function volumeUp(): void { root.sendKey("KEYCODE_VOLUME_UP"); }
    function volumeDown(): void { root.sendKey("KEYCODE_VOLUME_DOWN"); }
    function openNotifications(): void {
        if (!KdeConnectService.adbReachable)
            return;
        Quickshell.execDetached(["adb"]
            .concat(KdeConnectService.adbTargetArgs())
            .concat(["shell", "cmd", "statusbar", "expand-notifications"]));
    }

    /** Hands the session over to a normal scrcpy window, for when the sidebar
     *  is too small for what is on screen. The page closes itself after this,
     *  which is what releases the embedded session. */
    function detachToWindow(): void {
        PhoneScrcpyService.openMirrorWindow();
    }

    /** Ends the embedded session now instead of keeping it warm: the phone
     *  is being mirrored somewhere else, or not at all any more. */
    function release(): void {
        launchDebounce.stop();
        startFallback.stop();
        stopGrace.stop();
        root.touchWanted = false;
        if (root.running || root.launching || root.toplevel)
            root._stopNow();
    }

    // ─── Phone resolution ─────────────────────────────────────
    // Read once per session: the frame has to have the phone's aspect ratio
    // exactly, or scrcpy letterboxes inside a window the panel drew to fit.
    Process {
        id: deviceSizeProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                // "Physical size: 1080x2340", plus an "Override size:" line
                // when one is set — the override is what is on screen.
                const found = this.text.match(/(\d+)x(\d+)/g);
                if (!found || found.length === 0)
                    return;
                const last = found[found.length - 1].split("x");
                root.deviceWidth = parseInt(last[0]) || 0;
                root.deviceHeight = parseInt(last[1]) || 0;
            }
        }
    }

    function _probeDeviceSize(): void {
        if (!KdeConnectService.adbReachable)
            return;
        deviceSizeProc.running = false;
        deviceSizeProc.command = ["adb"]
            .concat(KdeConnectService.adbTargetArgs())
            .concat(["shell", "wm", "size"]);
        deviceSizeProc.running = true;
    }

    // ── The pointer when the window opens ───────────────────────────────
    // Hyprland warps the pointer to a window it focuses. The embedded scrcpy window opens
    // parked far off the monitor (and `no_initial_focus` does not stop it being focused),
    // so the warp lands clamped on the monitor's bottom-right corner. The pointer is read
    // when the launch starts and put back if it is found sitting in a corner afterwards.
    property point _pointerBefore: Qt.point(-1, -1)
    property bool _pointerSave: false

    function _pointerRead(save: bool): void {
        root._pointerSave = save;
        pointerProbe.running = false;
        pointerProbe.running = true;
    }

    function _pointerCheck(x: real, y: real): void {
        if (root._pointerBefore.x < 0)
            return;
        for (const m of (HyprlandData.monitors ?? [])) {
            const right = Number(m.x) + Number(m.width) / (Number(m.scale) || 1) - 3;
            const bottom = Number(m.y) + Number(m.height) / (Number(m.scale) || 1) - 3;
            if (x >= right && y >= bottom && Number(m.x) <= x && Number(m.y) <= y) {
                Hyprland.dispatch(root._luaWrap(
                    `hl.dispatch(hl.dsp.cursor.move({x=${Math.round(root._pointerBefore.x)},y=${Math.round(root._pointerBefore.y)}})) `));
                return;
            }
        }
    }

    Process {
        id: pointerProbe
        command: ["hyprctl", "cursorpos"]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = String(text).trim().split(",");
                const x = Number(parts[0]);
                const y = Number(parts[1]);
                if (isNaN(x) || isNaN(y))
                    return;
                if (root._pointerSave)
                    root._pointerBefore = Qt.point(x, y);
                else
                    root._pointerCheck(x, y);
            }
        }
    }

    Timer {
        id: pointerFix
        property int pass: 0
        interval: 120
        repeat: true
        onTriggered: {
            root._pointerRead(false);
            pointerFix.pass += 1;
            if (pointerFix.pass >= 6)
                pointerFix.stop();
        }
    }

    onLaunchingChanged: {
        if (root.launching)
            root._pointerRead(true);
    }

    // A phone that rotates changes the aspect the frame has to keep.
    Connections {
        target: PhoneScrcpyService
        ignoreUnknownSignals: true
        function onEmbedRunningChanged(): void {
            if (PhoneScrcpyService.embedRunning) {
                root._probeDeviceSize();
                root._placedAttached = false;
                root._schedulePlacement();
            } else {
                root.attached = false;
                root._placedAttached = false;
            }
        }
    }
}
