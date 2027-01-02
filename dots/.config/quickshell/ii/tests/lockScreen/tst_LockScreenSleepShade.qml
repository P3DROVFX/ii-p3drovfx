import QtQuick
import QtTest
import qs
import Quickshell.Wayland
import qs.modules.common.panels.lock

Item {
    id: harness
    width: 200
    height: 200

    Component {
        id: dummyLockSurface
        Item {}
    }

    LockScreen {
        id: lockScreen
        lockSurface: dummyLockSurface
        sleepShadeNoLockTimeoutMs: 120
    }

    TestCase {
        name: "LockScreenSleepShade"

        function resetAll() {
            WaylandTestHook.rejectLocks = false;
            WaylandTestHook.createSurfaces = true;
            WaylandTestHook.autoSecure = false;
            GlobalStates.screenLocked = false;
            lockScreen.clearSleepShade("unlock");
            lockScreen.sleepShade = false;
            lockScreen.deferredWake = false;
            lockScreen.deferredWakeReason = "";
            lockScreen.sleepLockPending = false;
            lockScreen.lockPending = false;
            lockScreen.sleepShadeNoLockTimeoutMs = 120;
            if (WaylandTestHook.lastLock) {
                WaylandTestHook.lastLock.destroySurfaces();
                WaylandTestHook.lastLock.secure = false;
                WaylandTestHook.lastLock.locked = Qt.binding(() => lockScreen.surfaceRequested);
            }
            wait(70);
        }

        function test_rejected_or_inactive_session_lock_lowers_shade_after_last_resort_timeout() {
            resetAll();
            // Simulate compositor rejecting the lock (e.g. another locker already owns ext-session-lock).
            WaylandTestHook.rejectLocks = true;
            WaylandTestHook.createSurfaces = false;

            lockScreen.lockForSleep();
            verify(lockScreen.sleepShade, "sleep shade is raised on lockForSleep");
            tryCompare(lockScreen, "sleepLockPending", false, 400);
            compare(WaylandTestHook.lastLock.locked, false, "compositor rejected session lock");
            compare(lockScreen.activeLockSurfaces, 0, "no active lock surfaces created");
            verify(lockScreen.noActiveSessionLock, "noActiveSessionLock is true once lock is rejected");
            verify(!lockScreen.lockReadyForShadeFallback);

            // Wake arrives while no lock is active: shade defers first, then drops after last-resort timeout.
            lockScreen.clearSleepShade("lockFocus wake hook");
            verify(lockScreen.sleepShade, "shade stays up immediately on wake before last-resort timeout");
            verify(lockScreen.deferredWake);

            tryCompare(lockScreen, "sleepShade", false, 600,
                "last-resort timeout lowers shade when no session lock is active");
            verify(!lockScreen.deferredWake);
        }

        function test_active_lock_without_surfaces_never_triggers_no_lock_timeout() {
            resetAll();
            // Lock is active on Wayland, but surfaces have not attached yet and secure is false.
            WaylandTestHook.rejectLocks = false;
            WaylandTestHook.createSurfaces = false;
            WaylandTestHook.autoSecure = false;

            lockScreen.lockForSleep();
            tryCompare(lockScreen, "sleepLockPending", false, 400);
            verify(WaylandTestHook.lastLock.locked, "session lock is active on Wayland");
            compare(lockScreen.activeLockSurfaces, 0);
            verify(!lockScreen.noActiveSessionLock, "noActiveSessionLock must stay false while lock.locked is true");
            verify(!lockScreen.lockReadyForShadeFallback);

            lockScreen.clearSleepShade("lockFocus wake hook");
            verify(lockScreen.sleepShade);

            // Wait well past sleepShadeNoLockTimeoutMs (120 ms) and lockCommitGuard (400 ms).
            wait(550);
            verify(lockScreen.sleepShade, "shade MUST NOT drop while session lock is active without surfaces/secure");
            verify(lockScreen.deferredWake);

            // Once compositor confirms secure, shade lowers immediately.
            WaylandTestHook.lastLock.secure = true;
            tryCompare(lockScreen, "sleepShade", false, 200, "confirmed secure lock lowers shade");
        }

        function test_active_lock_with_surface_uses_existing_fallback_without_secure() {
            resetAll();
            WaylandTestHook.rejectLocks = false;
            WaylandTestHook.createSurfaces = true;
            WaylandTestHook.autoSecure = false;
            lockScreen.sleepShadeNoLockTimeoutMs = 2000;

            lockScreen.lockForSleep();
            tryCompare(lockScreen, "sleepLockPending", false, 400);
            verify(WaylandTestHook.lastLock.locked);
            verify(lockScreen.activeLockSurfaces > 0, "lock surface is active");
            verify(lockScreen.lockReadyForShadeFallback);
            verify(!lockScreen.noActiveSessionLock);

            lockScreen.clearSleepShade("lockFocus wake hook");
            verify(lockScreen.sleepShade, "shade waits for lockCommitGuard interval before unsecured fallback");

            // Existing 400 ms fallback lowers shade well before the 2000 ms no-lock timeout.
            tryCompare(lockScreen, "sleepShade", false, 800,
                "active lock with live surface still uses the 400 ms fallback");
        }

        function test_lock_becoming_active_cancels_no_lock_timeout() {
            resetAll();
            WaylandTestHook.rejectLocks = true;
            WaylandTestHook.createSurfaces = false;
            lockScreen.sleepShadeNoLockTimeoutMs = 220;

            lockScreen.lockForSleep();
            tryCompare(lockScreen, "sleepLockPending", false, 400);
            verify(lockScreen.noActiveSessionLock);

            lockScreen.clearSleepShade("lockFocus wake hook");
            verify(lockScreen.sleepShade);

            // Before the 220 ms timeout expires, session lock becomes active (no surface/secure yet).
            wait(60);
            WaylandTestHook.rejectLocks = false;
            WaylandTestHook.lastLock.locked = true;
            verify(!lockScreen.noActiveSessionLock);

            // Wait past the original 220 ms timeout: timer was cancelled and shade remains up.
            wait(300);
            verify(lockScreen.sleepShade, "activating lock cancels the last-resort no-lock timer");
        }
    }
}
