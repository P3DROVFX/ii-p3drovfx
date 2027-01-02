// Not `ComponentBehavior: Bound`: the styles build Spatial, Effect and Tint from their own files,
// which Qt refuses for a bound inline component, and a Behavior then jumps without a word.
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.panels.lock
import qs.modules.common.widgets
import "../background/lockscreen"
import "../../common/functions/lock_faces.js" as LockFaces
import "../../common/functions/lock_layout.js" as LockLayout

/**
 * What the lock styles built around the big numerals share: the state of the password, the
 * chosen face, the way in and out, the status row and the notification list. A style places
 * them and draws the rest.
 *
 * The session, the password field and the filtered list stay LockSurface's. A style shows the
 * password by its length alone: the one TextInput sits in `fieldSlot`, transparent, always
 * mounted, so the key that wakes the Always On Display is already its first letter.
 */
Item {
    id: root

    required property Item surface
    readonly property var auth: root.surface.context
    readonly property bool live: root.surface.interactive && !root.surface.aodActive
    readonly property string screenName: root.surface.screenName || (GlobalStates.editModeMonitor ?? "")

    // ── What LockSurface asks of a style ────────────────────────────────────
    property alias fieldSlot: fieldSlot
    readonly property Item notificationSlot: null
    readonly property Item layoutButton: status.layoutButton
    // The style shows the password and its button itself.
    readonly property bool drawsField: true
    // The unlock wave starts at the field. A style that opens on its own goes without.
    property bool ripples: true
    function dismiss() {
        root.wantsInbox = false;
        status.open = false;
    }

    // ── Measures ────────────────────────────────────────────────────────────
    readonly property var metrics: LockLayout.metrics(root.surface.width, root.surface.height)
    readonly property real s: root.metrics.s
    readonly property bool tall: root.metrics.tall

    // ── State ───────────────────────────────────────────────────────────────
    readonly property int typed: root.auth.currentText.length
    readonly property bool checking: root.auth.unlockInProgress
    // Only for a moment. The words stay until something is typed.
    readonly property bool failed: root.surface.interactive ? GlobalStates.lockFailureShown : root.auth.showFailure
    // The symbols drawn: a deleted one stays until it has shrunk away.
    property int drawnSymbols: 0
    onTypedChanged: {
        if (root.typed >= root.drawnSymbols)
            root.drawnSymbols = root.typed;
        else
            symbolsLeave.restart();
    }
    Timer {
        id: symbolsLeave
        interval: Appearance.reducedMotion ? 0 : Appearance.animation.elementMoveFast.duration + 20
        onTriggered: root.drawnSymbols = root.typed
    }
    readonly property bool typing: root.typed > 0 || root.checking || root.failed
    readonly property var notifications: root.surface.notifications
    readonly property int notificationCount: root.notifications?.filtered.length ?? 0
    // What a button that is leaving still says.
    property int lastCount: 0
    onNotificationCountChanged: if (root.notificationCount > 0) root.lastCount = root.notificationCount
    // The apps behind them, newest first, as far as the privacy mode tells.
    readonly property var senders: {
        const seen = new Map();
        for (const item of root.notifications?.displayItems ?? []) {
            const entry = item.notif ?? item.group ?? null;
            if (entry && !seen.has(entry.appName))
                seen.set(entry.appName, entry);
        }
        return [...seen.values()].slice(0, 3);
    }
    property bool wantsInbox: false
    readonly property bool inboxOpen: root.wantsInbox && !root.typing && root.notificationCount > 0 && !root.surface.aodActive
    readonly property bool resting: !root.typing && !root.inboxOpen
    onTypingChanged: if (root.typing) root.dismiss()
    readonly property bool powerOff: root.auth.targetAction === LockContext.ActionEnum.Poweroff
    readonly property bool restart: root.auth.targetAction === LockContext.ActionEnum.Reboot
    readonly property bool forPower: root.powerOff || root.restart

    // ── Words ───────────────────────────────────────────────────────────────
    property string fingerNote: ""
    Connections {
        target: root.auth
        function onFingerprintFailed() {
            const left = root.auth.fingerprintTriesLeft;
            root.fingerNote = left > 0 ? Translation.tr("Fingerprint not recognized, %1 left").arg(left)
                : Translation.tr("Fingerprint not recognized");
            fingerTimer.restart();
        }
    }
    Timer {
        id: fingerTimer
        interval: 2500
        onTriggered: root.fingerNote = ""
    }
    readonly property string hint: root.checking ? Translation.tr("Checking…")
        : root.fingerNote || (root.auth.showFailure ? Translation.tr("Incorrect password")
        : root.powerOff ? Translation.tr("Password to shut down")
        : root.restart ? Translation.tr("Password to restart")
        : Translation.tr("Enter password"))
    readonly property string goSymbol: root.failed ? "close"
        : root.powerOff ? "power_settings_new"
        : root.restart ? "restart_alt"
        : root.typed > 0 || root.checking ? (root.surface.ctrlHeld ? "coffee" : "arrow_forward")
        : root.auth.fingerprintIndicatorVisible ? (root.auth.fingerprintUnavailable ? "fingerprint_off" : "fingerprint")
        : "lock"
    function submit() {
        if (!root.live || root.checking)
            return;
        if (root.typed > 0)
            root.auth.tryUnlock(root.surface.ctrlHeld);
        else
            root.surface.forceFieldFocus();
    }

    // ── The clock ───────────────────────────────────────────────────────────
    readonly property string face: !root.surface.interactive && GlobalStates.lockFaceTrial !== ""
        ? GlobalStates.lockFaceTrial : Config.options.lock.clockFace
    readonly property string time: LockFaces.timeDigits(DateTime.clock.date, DateTime.use12HourClock)

    // ── In and out ──────────────────────────────────────────────────────────
    // The edge clock that drains the surface runs both ways. The style is gone by 0.24, where
    // an unlock drops the surface. The Always On Display draws its own clock over it.
    readonly property real arrival: {
        const t = Math.max(0, Math.min(1, (root.surface.edgeProgress - 0.24) / 0.76));
        return t * t * (3 - 2 * t);
    }
    readonly property real reveal: root.arrival * (1 - root.surface.aodProgress)
    // The same, linear: every LockReveal shapes its own part of it.
    readonly property real exit: Math.max(0, Math.min(1, (root.surface.edgeProgress - 0.24) / 0.76)) * (1 - root.surface.aodProgress)

    // That clock is over before pieces that take turns could be seen arriving, so the entrance
    // has its own, counted in drawn frames: raising the lock can stall the shell.
    property bool begun: false
    readonly property real entry: Appearance.reducedMotion ? 1 : root.begun ? opening.fraction : 0
    function begin() {
        if (root.begun)
            return;
        root.begun = true;
        opening.begin();
        openingGuard.start();
    }
    FrameClock {
        id: opening
        duration: Math.round(1100 * Appearance.animMultiplier)
    }
    // Whatever happens to the frames, the lock ends up complete.
    Timer {
        id: openingGuard
        interval: opening.duration * 2 + 500
        onTriggered: {
            opening.stop();
            opening.spent = opening.duration;
        }
    }
    Connections {
        target: GlobalStates
        function onScreenLockedChanged() {
            if (GlobalStates.screenLocked)
                root.begin();
        }
    }

    component Spatial: NumberAnimation {
        duration: Appearance.animation.elementMove.duration
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
    }
    component Effect: NumberAnimation {
        duration: Appearance.animation.elementMoveFast.duration
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Appearance.animationCurves.expressiveEffects
    }
    component Tint: ColorAnimation {
        duration: Appearance.animation.elementMoveFast.duration
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Appearance.animationCurves.expressiveEffects
    }

    // Nothing moves while the style is being placed: the first sizes land as they are.
    property bool settled: false
    Component.onCompleted: {
        Qt.callLater(() => root.settled = true);
        // A preview plays it too, when its style is picked.
        if (!root.surface.interactive || GlobalStates.screenLocked)
            root.begin();
    }
    readonly property bool moves: root.settled && !Appearance.reducedMotion

    // ── Shared pieces ───────────────────────────────────────────────────────
    Item {
        id: fieldSlot
        objectName: "lockFieldSlot"
    }

    property real statusRight: 44 * root.s
    LockReveal {
        id: statusIn
        z: 5
        anchors.right: parent.right
        anchors.rightMargin: root.statusRight
        y: 40 * root.s
        width: status.width
        height: status.height
        entry: root.entry
        exit: root.exit
        delay: 0.12
        fromY: -56 * root.s
        LockStatusRow {
            id: status
            surface: root.surface
            s: root.s
            live: root.live
        }
    }

    property var inboxPlace: ({ "x": 0, "y": 0, "width": 0 })
    LockReveal {
        id: inboxIn
        z: 4
        x: root.inboxPlace.x
        y: root.inboxPlace.y
        width: root.inboxPlace.width
        height: inbox.height
        exit: root.exit
        shown: root.inboxOpen
        fromY: 48 * root.s
        shrink: 0.06
        Loader {
            id: inbox
            width: parent.width
            active: root.inboxOpen || inboxIn.presence > 0
            sourceComponent: LockInbox {
                objectName: "lockInbox"
                notifications: root.notifications
                s: root.s
                maxHeight: Math.max(0, root.height - root.inboxPlace.y - 48 * root.s)
            }
        }
    }
}
