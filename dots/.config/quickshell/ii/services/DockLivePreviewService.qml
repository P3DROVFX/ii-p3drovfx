pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs
import qs.modules.common
import qs.services

// Runtime coordinator for the Dock Live Preview widget. Configuration keeps
// only the application identity; Toplevel objects are deliberately never
// serialized because they are compositor-owned and short-lived.
Singleton {
    id: root

    readonly property string preferredAppId: String(Config.options?.dock?.livePreviewAppId ?? "").trim()
    readonly property string normalizedPreferredAppId: TaskbarApps.normalizeAppId(root.preferredAppId)
    readonly property bool followActiveWindow: Config.options?.dock?.livePreviewFollowActiveWindow ?? true

    // A specific window selected from the picker is a runtime-only lock.
    property var lockedToplevel: null
    property int resolutionRevision: 0

    // Only the focused monitor owns a live stream. This also prevents the
    // same selected window from being captured once per visible dock.
    property string activeCaptureScreenName: ""
    signal captureArbitrationChanged()

    readonly property var resolvedApp: {
        const normalized = root.normalizedPreferredAppId;
        if (!normalized)
            return null;

        const apps = TaskbarApps.apps ?? [];
        return apps.find(app => TaskbarApps.normalizeAppId(app?.appId) === normalized) ?? null;
    }

    readonly property var candidateToplevels: {
        const app = root.resolvedApp;
        if (!app)
            return [];

        const values = app.toplevels ?? [];
        return values.filter(toplevel => root.isValidCandidate(toplevel));
    }

    readonly property var desktopEntry: root.preferredAppId
        ? TaskbarApps.getCachedDesktopEntry(root.preferredAppId)
        : null

    readonly property string appName: root.desktopEntry?.name
        || root.preferredAppId
        || Translation.tr("Choose an app")

    function isToplevelPresent(toplevel) {
        if (!toplevel)
            return false;
        return (ToplevelManager.toplevels?.values ?? []).includes(toplevel);
    }

    function isValidCandidate(toplevel) {
        return root.isToplevelPresent(toplevel)
            && TaskbarApps.normalizeAppId(toplevel.appId) === root.normalizedPreferredAppId;
    }

    function windowOnScreen(toplevel, screen) {
        if (!screen || !toplevel)
            return false;
        return (toplevel.screens ?? []).some(candidate => candidate?.name === screen.name);
    }

    function selectedToplevelFor(screen) {
        const candidates = root.candidateToplevels;
        if (candidates.length === 0)
            return null;

        if (!root.followActiveWindow && root.isValidCandidate(root.lockedToplevel))
            return root.lockedToplevel;

        // Prefer a window currently presented on this dock's monitor. The
        // activated window remains the fallback for windows spanning screens.
        const onScreen = candidates.find(toplevel => root.windowOnScreen(toplevel, screen));
        if (onScreen && onScreen.activated)
            return onScreen;

        const active = candidates.find(toplevel => toplevel.activated);
        if (active)
            return active;

        return onScreen ?? candidates[0] ?? null;
    }

    function setPreferredApp(appId) {
        const value = String(appId ?? "").trim();
        Config.options.dock.livePreviewAppId = value;
        root.lockedToplevel = null;
        root.resolutionRevision++;
    }

    function selectApp(appId) {
        Config.options.dock.livePreviewFollowActiveWindow = true;
        root.setPreferredApp(appId);
    }

    function selectWindow(toplevel) {
        if (!root.isToplevelPresent(toplevel) || !toplevel.appId)
            return;
        Config.options.dock.livePreviewFollowActiveWindow = false;
        Config.options.dock.livePreviewAppId = String(toplevel.appId);
        root.lockedToplevel = toplevel;
        root.resolutionRevision++;
    }

    function followActive() {
        root.lockedToplevel = null;
        Config.options.dock.livePreviewFollowActiveWindow = true;
        root.resolutionRevision++;
    }

    function clearSelection() {
        root.lockedToplevel = null;
        Config.options.dock.livePreviewAppId = "";
        root.resolutionRevision++;
    }

    // ── Framing: which part of the app's window the dock shows ───────────────
    // Fractions of the window, so it holds across window sizes.
    readonly property real maxZoom: 6
    readonly property var frame: {
        const saved = Array.from(Config.options?.dock?.livePreviewFrames ?? [])
            .find(entry => TaskbarApps.normalizeAppId(entry?.appId) === root.normalizedPreferredAppId);
        return {
            "x": Math.max(0, Math.min(1, Number(saved?.x ?? 0.5))),
            "y": Math.max(0, Math.min(1, Number(saved?.y ?? 0.5))),
            "zoom": Math.max(1, Math.min(root.maxZoom, Number(saved?.zoom ?? 1)))
        };
    }
    function setFrame(x, y, zoom) {
        if (!root.preferredAppId)
            return;
        const others = Array.from(Config.options.dock.livePreviewFrames ?? [])
            .filter(entry => TaskbarApps.normalizeAppId(entry?.appId) !== root.normalizedPreferredAppId)
            .map(entry => ({ "appId": String(entry.appId), "x": Number(entry.x), "y": Number(entry.y), "zoom": Number(entry.zoom) }));
        const plain = Math.abs(x - 0.5) < 0.001 && Math.abs(y - 0.5) < 0.001 && zoom < 1.01;
        const round = value => Math.round(value * 1000) / 1000;
        Config.options.dock.livePreviewFrames = plain ? others
            : others.concat([{ "appId": root.preferredAppId, "x": round(x), "y": round(y), "zoom": round(zoom) }]);
    }

    function launchPreferredApp() {
        if (root.desktopEntry)
            GlobalStates.launchDesktopEntry(root.desktopEntry);
    }

    function activate(toplevel) {
        if (root.isValidCandidate(toplevel)) {
            toplevel.activate();
            return true;
        }
        root.launchPreferredApp();
        return false;
    }

    function canCapture(screen) {
        const screenName = screen?.name ?? String(screen ?? "");
        const focusedName = Hyprland.focusedMonitor?.name ?? "";

        if (!screenName)
            return false;
        if (focusedName && focusedName !== screenName)
            return false;
        return root.activeCaptureScreenName === ""
            || root.activeCaptureScreenName === screenName;
    }

    function requestCapture(screen) {
        const screenName = screen?.name ?? String(screen ?? "");
        if (!root.canCapture(screenName))
            return false;

        if (root.activeCaptureScreenName !== screenName) {
            root.activeCaptureScreenName = screenName;
            root.captureArbitrationChanged();
        }
        return true;
    }

    function releaseCapture(screen) {
        const screenName = screen?.name ?? String(screen ?? "");
        if (root.activeCaptureScreenName !== screenName)
            return;
        root.activeCaptureScreenName = "";
        root.captureArbitrationChanged();
    }

    function releaseIfNotFocused() {
        const focusedName = Hyprland.focusedMonitor?.name ?? "";
        if (root.activeCaptureScreenName && focusedName
                && root.activeCaptureScreenName !== focusedName) {
            root.activeCaptureScreenName = "";
            root.captureArbitrationChanged();
        }
    }

    Connections {
        target: ToplevelManager

        function onActiveToplevelChanged() {
            root.resolutionRevision++;
            root.captureArbitrationChanged();
        }
    }

    Connections {
        target: TaskbarApps

        function onAppsChanged() {
            root.resolutionRevision++;
            root.captureArbitrationChanged();
        }
    }

    Connections {
        target: Hyprland

        function onFocusedMonitorChanged() {
            root.releaseIfNotFocused();
            root.captureArbitrationChanged();
        }
    }

    Connections {
        target: root.lockedToplevel

        function onClosed() {
            root.lockedToplevel = null;
            Config.options.dock.livePreviewFollowActiveWindow = true;
            root.resolutionRevision++;
            root.captureArbitrationChanged();
        }
    }
}
