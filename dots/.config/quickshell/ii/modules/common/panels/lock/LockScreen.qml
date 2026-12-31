pragma ComponentBehavior: Bound
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

import Qt5Compat.GraphicalEffects

Scope {
    id: root

    // Ensure Idle service is always loaded so the idle inhibitor works in both panel families
    // (e.g. even when "Keep right sidebar loaded" is off in ii).
    Item {
        id: idleServiceAnchor
        property bool _ensureIdleLoaded: Idle.inhibit
    }

    required property Component lockSurface
    property bool animateLockEdges: false
    // The loader is born active when Wayland creates the surface. There may
    // never be an activeChanged signal before the first unlock.
    readonly property bool contentRequested: GlobalStates.screenLocked || root.lockPending || exitGuard.running
    readonly property bool surfaceRequested: root.contentRequested || surfaceDrain.running
    // Before surfaceRequested can drop: the timer has to be running when its binding is read.
    onContentRequestedChanged: {
        if (root.contentRequested)
            surfaceDrain.stop();
        else
            surfaceDrain.start();
    }

    // The lock surface is a new window with a new GL context, which blocks the GUI thread for
    // ~100 ms (more under load). Raise it first and flip screenLocked, which starts every lock
    // animation, once the compositor has it: the animations no longer run through the stall.
    property bool lockPending: false
    property int activeLockSurfaces: 0
    function commitLock() {
        lockCommitGuard.stop();
        if (!root.lockPending)
            return;
        GlobalStates.screenLocked = true;
        root.lockPending = false;
    }
    Timer {
        id: lockCommitGuard
        interval: 400 // `secure` may never come; the lock must not depend on it
        onTriggered: root.commitLock()
    }

    // Destroying the surface with a frame in flight makes its swap wait out a 100 ms timeout with
    // the GUI thread behind it. Let the emptied surface settle for a few frames first.
    Timer {
        id: surfaceDrain
        interval: 50
    }
    property alias context: lockContext
    property Component sessionLockSurface: WlSessionLockSurface {
        id: sessionLockSurface
        color: "transparent"
        Component.onCompleted: root.activeLockSurfaces += 1
        Component.onDestruction: root.activeLockSurfaces = Math.max(0, root.activeLockSurfaces - 1)

        Loader {
            id: lockSurfaceLoader
            active: root.contentRequested
            enabled: GlobalStates.screenLocked || root.lockPending
            visible: active || opacity > 0.01
            anchors.fill: parent
            opacity: active ? 1 : 0
            Behavior on opacity {
                enabled: !root.animateLockEdges
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
            }
            sourceComponent: root.lockSurface

            // The surface's own screen, for surfaces that ask (the ii lock keys its
            // Always On Display on it).
            Binding {
                target: lockSurfaceLoader.item !== null && lockSurfaceLoader.item.screenName !== undefined ? lockSurfaceLoader.item : null
                property: "screenName"
                value: sessionLockSurface.screen?.name ?? ""
            }
        }

        // Privacy shade: opaque cover shown *instantly* when locking for sleep, so the last
        // frame presented before suspend never shows the desktop mid-transition. Hidden again
        // (with a fade) on wake via the `lockFocus` hook, or on unlock as a fallback.
        Rectangle {
            anchors.fill: parent
            color: Appearance.colors.colLayer0Base
            visible: opacity > 0.01
            opacity: root.sleepShade ? 1 : 0
            Behavior on opacity {
                enabled: !root.sleepShade // instant on, animated off
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
            }
        }
    }

    // True between `lock sleep` (hypridle before_sleep_cmd) and wake/unlock
    property bool sleepShade: false
    property bool deferredWake: false
    property string deferredWakeReason: ""
    property int sleepShadeNoLockTimeoutMs: 4000
    readonly property bool lockReadyForShadeFallback: GlobalStates.screenLocked
        && lock.locked
        && !root.sleepLockPending
        && !root.lockPending
        && !lockCommitGuard.running
        && root.activeLockSurfaces > 0
    readonly property bool noActiveSessionLock: !lock.locked
        && root.activeLockSurfaces === 0
        && !root.sleepLockPending
        && !root.lockPending
        && !lockCommitGuard.running
    onLockReadyForShadeFallbackChanged: {
        if (root.lockReadyForShadeFallback && root.sleepShade && root.deferredWake) {
            if (lock.secure)
                root.clearSleepShade("confirmed compositor lock");
            else if (!sleepShadeFallbackGuard.running)
                sleepShadeFallbackGuard.start();
        } else if (!root.lockReadyForShadeFallback) {
            sleepShadeFallbackGuard.stop();
        }
    }
    onNoActiveSessionLockChanged: {
        if (root.noActiveSessionLock && root.sleepShade && root.deferredWake && !lock.secure) {
            if (!sleepShadeNoLockGuard.running)
                sleepShadeNoLockGuard.start();
        } else if (!root.noActiveSessionLock) {
            sleepShadeNoLockGuard.stop();
        }
    }

    // Bounded fallback matching lockCommitGuard if the compositor never emits `lock.secure`.
    // Never lowers the shade blindly: requires the lock to be committed, active on Wayland,
    // and backed by at least one live WlSessionLockSurface.
    Timer {
        id: sleepShadeFallbackGuard
        interval: lockCommitGuard.interval
        onTriggered: {
            if (!root.sleepShade || !root.deferredWake)
                return;
            if (lock.secure) {
                root.clearSleepShade("confirmed compositor lock");
                return;
            }
            if (!root.lockReadyForShadeFallback)
                return;
            root.clearSleepShade(`${root.deferredWakeReason || "wake"} (lock active without secure)`, true);
        }
    }

    // Last-resort wake timeout when no session lock is active at all (e.g. compositor
    // rejected the lock or another locker already holds it), so sleepShade cannot stay
    // stuck black forever. Never lowers the shade while `lock.locked` or any lock surface
    // is active.
    Timer {
        id: sleepShadeNoLockGuard
        interval: Math.max(0, root.sleepShadeNoLockTimeoutMs)
        onTriggered: {
            if (!root.sleepShade || !root.deferredWake)
                return;
            if (lock.secure) {
                root.clearSleepShade("confirmed compositor lock");
                return;
            }
            if (!root.noActiveSessionLock)
                return;
            root.clearSleepShade(`${root.deferredWakeReason || "wake"} (no active session lock)`, true);
        }
    }

    function clearSleepShade(reason: string, allowUnsecuredFallback = false): void {
        if (!root.sleepShade)
            return;
        // A wake/focus event is not a compositor acknowledgement of the session lock.
        // Wait for `lock.secure`, falling back only after the grace window confirms the
        // session lock is actually committed and backed by a live lock surface, or after
        // the last-resort timeout confirms no session lock is active at all.
        if (reason !== "unlock" && !Config.options.lock.useHyprlock && !lock.secure) {
            const fallbackReady = root.lockReadyForShadeFallback || root.noActiveSessionLock;
            if (!allowUnsecuredFallback || !fallbackReady) {
                root.deferredWake = true;
                root.deferredWakeReason = reason;
                if (root.lockReadyForShadeFallback && !sleepShadeFallbackGuard.running)
                    sleepShadeFallbackGuard.start();
                if (root.noActiveSessionLock && !sleepShadeNoLockGuard.running)
                    sleepShadeNoLockGuard.start();
                return;
            }
        }
        sleepShadeFallbackGuard.stop();
        sleepShadeNoLockGuard.stop();
        root.deferredWake = false;
        root.deferredWakeReason = "";
        console.info(`[Lock] sleep shade lowered: ${reason}`);
        root.sleepShade = false;
    }

    // The wake hook is a compositor round trip that can go missing, and a shade left up is a
    // black screen over a lock that still takes input. Timers stop while the system sleeps and
    // the wall clock does not, so a tick that finds it far ahead means we just woke up.
    Timer {
        id: resumeWatch
        property real lastTick: 0
        interval: 1000
        repeat: true
        running: root.sleepShade
        onRunningChanged: lastTick = Date.now()
        onTriggered: {
            const now = Date.now();
            if (now - lastTick > 4000)
                root.clearSleepShade(`resume detected (${Math.round((now - lastTick) / 1000)} s gap)`);
            lastTick = now;
        }
    }

    // Second privacy shade, on the Overlay layer. The lock surface's first buffer can come in at
    // scale 1 on fractionally scaled outputs, covering only part of the screen; with
    // misc:session_lock_xray on (needed to show the background layer under the lock surface)
    // the live desktop would show through the rest. This window is mapped at the right scale
    // and is what xray reveals instead.
    Variants {
        id: shadeVariants
        model: Quickshell.screens
        PanelWindow {
            id: shadeWindow
            required property ShellScreen modelData
            screen: modelData
            visible: root.sleepShade || shadeRect.opacity > 0.01
            onBackingWindowVisibleChanged: root.tryCompleteSleepLock()
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "quickshell:sleepShade"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }
            mask: Region {}

            Rectangle {
                id: shadeRect
                anchors.fill: parent
                color: Appearance.colors.colLayer0Base
                opacity: root.sleepShade ? 1 : 0
                Behavior on opacity {
                    enabled: !root.sleepShade
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
            }
        }
    }

    Process {
        id: unlockKeyringProc
        onExited: (exitCode, exitStatus) => {
            KeyringStorage.fetchKeyringData();
        }
    }
    function unlockKeyring() {
        unlockKeyringProc.exec({
            environment: ({
                    "UNLOCK_PASSWORD": lockContext._remotePassword.length > 0 ? lockContext._remotePassword : lockContext.currentText
                }),
            command: ["bash", "-c", Quickshell.shellPath("scripts/keyring/unlock.sh")]
        });
    }

    // This stores all the information shared between the lock surfaces on each screen.
    // https://github.com/quickshell-mirror/quickshell-examples/tree/master/lockscreen
    LockContext {
        id: lockContext

        // Typing means the screen is awake, whatever happened to the wake hook
        onCurrentTextChanged: {
            if (lockContext.currentText.length > 0)
                root.clearSleepShade("typing");
        }

        Connections {
            target: GlobalStates
            function onScreenLockedChanged() {
                if (GlobalStates.screenLocked) {
                    exitGuard.stop();
                    if (GlobalStates.overlayOpen) {
                        GlobalStates.overlayOpen = false;
                    }
                    lockContext.reset();
                    lockContext.tryFingerUnlock();
                }
            }
        }

        onUnlocked: targetAction => {
            // Perform the target action if it's not just unlocking
            if (targetAction == LockContext.ActionEnum.Poweroff) {
                Session.poweroff();
                return;
            } else if (targetAction == LockContext.ActionEnum.Reboot) {
                Session.reboot();
                return;
            }

            // Unlock the keyring if configured to do so
            if (Config.options.lock.security.unlockKeyring)
                root.unlockKeyring(); // Async

            // Unlock the screen before exiting, or the compositor will display a
            // fallback lock you can't interact with.
            // Suppress workspace numbers before screenLocked changes so the
            // temporary lock workspace ID cannot flash during unlock.
            GlobalStates.workspaceRestoreInProgress = true;
            if (root.animateLockEdges && GlobalStates.lockEdgeProgress > exitGuard.releaseProgress)
                exitGuard.start();
            GlobalStates.screenLocked = false;
            root.clearSleepShade("unlock");

            // Reset
            lockContext.reset();

            // Post-unlock actions
            if (lockContext.alsoInhibitIdle) {
                lockContext.alsoInhibitIdle = false;
                Idle.toggleInhibit(true);
            }
        }
    }

    // Wayland destroys the lock surface synchronously on release. Keep it
    // non-interactive after authentication until even the sliding islands
    // are outside the screen. A stalled animation must never block release.
    Timer {
        id: exitGuard
        // LockEdgeMotion's longer path (slide) finishes at 76% away.
        readonly property real releaseProgress: 0.24
        interval: GlobalStates.lockEdgeDuration + 50
    }
    Connections {
        target: GlobalStates
        function onLockEdgeProgressChanged() {
            if (exitGuard.running && GlobalStates.lockEdgeProgress <= exitGuard.releaseProgress)
                exitGuard.stop();
        }
    }

    WlSessionLock {
        id: lock
        locked: root.surfaceRequested
        surface: root.sessionLockSurface
        // logind's LockedHint is how anything outside the shell tells the session is locked.
        // `secure` rather than `locked`: true only once the compositor confirms every screen is
        // covered, false on unlock and when the compositor ends the lock itself.
        onSecureChanged: {
            if (lock.secure) {
                if (root.deferredWake)
                    root.clearSleepShade("confirmed compositor lock");
                Qt.callLater(root.commitLock);
            }
            lockedHintProc.exec(["busctl", "--system", "call", "org.freedesktop.login1", "/org/freedesktop/login1/session/auto", "org.freedesktop.login1.Session", "SetLockedHint", "b", lock.secure ? "true" : "false"]);
        }
    }

    Process {
        id: lockedHintProc
        stderr: StdioCollector {
            onStreamFinished: {
                if (text.length > 0)
                    console.warn(`[Lock] could not set logind's LockedHint: ${text.trim()}`);
            }
        }
    }

    // `immediate` skips the wait for the surface: a suspend must not race it.
    function lock(source, immediate = false) {
        GlobalStates.noteLock(source ?? "lock screen");
        if (Config.options.lock.useHyprlock) {
            Quickshell.execDetached(["bash", "-c", "pidof hyprlock || hyprlock"]);
            return;
        }
        if (immediate || GlobalStates.screenLocked || lock.secure || Appearance.reducedMotion) {
            root.lockPending = true;
            root.commitLock();
            return;
        }
        if (root.lockPending)
            return;
        root.lockPending = true;
        lockCommitGuard.start();
    }

    // Lock for suspend: no animations race the sleep, and the fingerprint prompt is
    // stopped in the same blocking call. Meant for hypridle's before_sleep_cmd.
    // The shade windows are raised first and the lock itself waits until they are mapped:
    // Wayland requests are handled in order, so the shade is presented before the session lock
    // and the workspace switch it triggers. Otherwise the windows vanish a frame or two before
    // the shade covers the wallpaper.
    property bool sleepLockPending: false
    function lockForSleep() {
        sleepShadeFallbackGuard.stop();
        sleepShadeNoLockGuard.stop();
        root.deferredWake = false;
        root.deferredWakeReason = "";
        console.info("[Lock] sleep shade raised");
        root.sleepShade = true;
        // Latches the inhibit, so the deferred lock won't re-arm the reader
        lockContext.suspendFingerUnlock();
        root.sleepLockPending = true;
        sleepLockFailsafeTimer.restart();
        root.tryCompleteSleepLock();
    }
    function tryCompleteSleepLock() {
        if (!root.sleepLockPending)
            return;
        if (!shadeVariants.instances.every(w => w.backingWindowVisible))
            return;
        root.completeSleepLock();
    }
    function completeSleepLock() {
        sleepLockFailsafeTimer.stop();
        root.sleepLockPending = false;
        root.lock("before sleep (hypridle)", true);
    }
    Timer {
        id: sleepLockFailsafeTimer
        interval: 150
        onTriggered: root.completeSleepLock()
    }

    IpcHandler {
        target: "lock"

        function activate(): void {
            root.lock("IPC lock activate (Super+L, a script, KDE Connect run command)");
        }
        function sleep(): void {
            root.lockForSleep();
        }
        function focus(): void {
            root.clearSleepShade("lock focus IPC");
            lockContext.shouldReFocus();
        }
        function fingerStop(): void {
            lockContext.suspendFingerUnlock();
        }
    }

    GlobalShortcut {
        name: "lock"
        description: "Locks the screen"

        onPressed: {
            root.lock("global shortcut quickshell:lock (hypridle lock_cmd after loginctl lock-session, or a keybind)");
        }
    }

    GlobalShortcut {
        name: "lockFingerStop"
        description: "Stops the lock screen's fingerprint prompt. Meant for hypridle's before_sleep_cmd:" + " suspending with a fingerprint operation in flight crashes some readers' drivers"

        onPressed: {
            lockContext.suspendFingerUnlock();
        }
    }

    GlobalShortcut {
        name: "lockFocus"
        description: "Re-focuses the lock screen. This is because Hyprland after waking up for whatever reason" + "decides to keyboard-unfocus the lock screen"

        onPressed: {
            root.clearSleepShade("lockFocus wake hook");
            lockContext.shouldReFocus();
        }
    }

    function initIfReady() {
        if (!Config.ready || !Persistent.ready)
            return;
        if (Config.options.lock.launchOnStartup && Persistent.isNewHyprlandInstance) {
            root.lock("launch on startup");
        } else {
            KeyringStorage.fetchKeyringData();
        }
    }

    Component.onCompleted: {
        GlobalStates.activeLockContext = lockContext;
        initIfReady();
    }
    Component.onDestruction: {
        if (GlobalStates.activeLockContext === lockContext)
            GlobalStates.activeLockContext = null;
    }

    Connections {
        target: Config
        function onReadyChanged() {
            root.initIfReady();
        }
    }
    Connections {
        target: Persistent
        function onReadyChanged() {
            root.initIfReady();
        }
    }
}
