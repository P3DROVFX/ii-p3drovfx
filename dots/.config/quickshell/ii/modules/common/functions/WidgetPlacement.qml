pragma Singleton
import Quickshell
import qs.modules.common

/**
 * Per-monitor placement of desktop widgets.
 *
 * An activeWidgets entry carries a legacy top-level x/y/scale plus an optional
 * `positions` map keyed by monitor name, and an optional `lockPositions` map
 * with the same shape for the lock screen:
 *
 *     { "id": "widget_clock_cookie_1", "x": 200, "y": 200, "scale": 1.25,
 *       "positions": { "DP-1": { "x": 640, "y": 80, "scale": 1.25 } },
 *       "lockPositions": { "DP-1": { "x": 640, "y": 300 } } }
 *
 * A monitor with an entry in a map owns its own placement; every other
 * monitor falls back to another fork or the legacy values. The first move
 * or resize on a monitor forks it into the map and updates the legacy values.
 * The lock map forks the same way from whatever the desktop
 * shows, and a lock surface without a fork follows the desktop. The lock map
 * is only read for a widget whose lockBehavior gives it a lock placement of
 * its own ("custom", or "lockOnly", which has no desktop one); "keep" always
 * follows the desktop, so a fork left behind by an earlier custom placement
 * waits there until the widget is made custom again. An older
 * shell keeps reading and writing the legacy values and carries both maps
 * along untouched (every writer clones the whole entry), so neither side
 * loses the other's layout.
 *
 * Entries are plain JS objects here: readers get them straight out of the
 * config list, writers get the JSON clone Config makes before reassigning.
 */
Singleton {
    id: root

    function _mapKey(lock) {
        return lock ? "lockPositions" : "positions";
    }

    // Whether `entry` places itself on the lock screen rather than following
    // the desktop there.
    function ownsLockPlacement(entry) {
        const behavior = entry ? (entry.lockBehavior || "hide") : "hide";
        return behavior === "custom" || behavior === "lockOnly";
    }

    function fork(entry, monitorName, lock = false) {
        if (!entry || !monitorName)
            return null;
        const map = entry[root._mapKey(lock)];
        if (!map || typeof map !== "object")
            return null;
        const forked = map[monitorName];
        return (forked && typeof forked === "object") ? forked : null;
    }

    // Fallback: If this monitor has no fork, check if any other monitor has a configured fork.
    function fallbackFork(entry, lock = false) {
        if (!entry)
            return null;
        const map = entry[root._mapKey(lock)];
        if (!map || typeof map !== "object")
            return null;
        const keys = Object.keys(map);
        for (let i = 0; i < keys.length; i++) {
            const f = map[keys[i]];
            if (f && typeof f === "object" && (f.x !== undefined || f.y !== undefined))
                return f;
        }
        return null;
    }

    // The logical size of a connected screen, or null. Writers only know the
    // monitor's name; without its size a fork seeded from resolve() skipped the
    // resolution adaptation and the widget jumped on its first move.
    function _screenSize(monitorName) {
        if (!monitorName)
            return null;
        const screen = Quickshell.screens.find(s => s.name === monitorName);
        return screen && screen.width > 0 && screen.height > 0
            ? { "width": screen.width, "height": screen.height } : null;
    }

    function _configReference() {
        const ref = (typeof Config !== "undefined" && Config.options && Config.options.background)
            ? Config.options.background.referenceResolution : null;
        return { "width": Number(ref?.width || 1920), "height": Number(ref?.height || 1080) };
    }

    // Writers (resize, lock, duplicate) need the same measurements as the delegate.
    readonly property var widgetSizes: ({})

    // How much a layout made on a refW x refH screen shrinks on a smaller one. Both
    // axes count: mapped at the same size, widgets stacked down a 1600 px column
    // overlap on 1080. Never above 1 - a bigger screen has room to spare, and a
    // widget at 100% must stay at 100%. A source beyond 16:9 is measured as 16:9,
    // or an ultrawide's empty middle would shrink its widgets to nothing.
    function fitFactor(refW, refH, screenW, screenH) {
        const wide = 16 / 9;
        return Math.min(1, screenW / Math.min(refW, refH * wide), screenH / Math.min(refH, refW * wide));
    }

    // Qt scales about the item center. Map the visible edge over the available
    // travel, then convert back to the unscaled item's origin. The widget may be
    // drawn smaller here (`scale`) than where it was placed (`sourceScale`).
    function mapAxis(pos, source, target, extent, sourceScale, scale) {
        const visual = extent * scale;
        const offset = (extent - visual) / 2;
        if (visual >= target)
            return (target - extent) / 2;
        if (source === target && sourceScale === scale)
            return Math.max(-offset, Math.min(target - visual - offset, pos));
        const sourceVisual = extent * sourceScale;
        const fraction = source > sourceVisual
            ? Math.max(0, Math.min(1, (pos + (extent - sourceVisual) / 2) / (source - sourceVisual))) : 0.5;
        return fraction * (target - visual) - offset;
    }

    function resolve(entry, monitorName, lock = false, screenW = 0, screenH = 0, item = null) {
        if (!entry)
            return { "x": 0, "y": 0, "scale": 1.0, "forked": false };
        if (!(screenW > 0 && screenH > 0)) {
            const size = root._screenSize(monitorName);
            if (size) {
                screenW = size.width;
                screenH = size.height;
            }
        }
        lock = lock && root.ownsLockPlacement(entry);
        const localDesktop = root.fork(entry, monitorName, false);
        const localLock = lock ? root.fork(entry, monitorName, true) : null;
        const hasLocalFork = (lock ? localLock : localDesktop) !== null;
        const desktop = localDesktop ?? root.fallbackFork(entry, false);
        const lockFork = lock ? (localLock ?? root.fallbackFork(entry, true)) : null;
        const src = lockFork ?? desktop ?? entry;
        const base = desktop ?? entry;
        let rawX = Number(src.x ?? base.x ?? entry.x ?? 0);
        let rawY = Number(src.y ?? base.y ?? entry.y ?? 0);
        let rawScale = Number(src.scale ?? base.scale ?? entry.scale ?? 1.0);
        // A lock without its own placement can inherit this monitor's desktop
        // coordinates. They are already local, even though hasLocalFork is false.
        // Only legacy or other-monitor coordinates need resolution adaptation,
        // plus a local fork that still carries a preset author's screen size.
        const inheritsLocalDesktop = lock && lockFork === null && localDesktop !== null;
        const local = hasLocalFork || inheritsLocalDesktop;
        let refW = Number(src.refWidth || 0);
        let refH = Number(src.refHeight || 0);
        if (!local && !(refW > 0 && refH > 0)) {
            const ref = root._configReference();
            refW = Number(entry.refWidth || ref.width);
            refH = Number(entry.refHeight || ref.height);
        }
        if (screenW > 0 && screenH > 0 && refW > 0 && refH > 0) {
            const size = item ?? root.widgetSizes[entry.id];
            const globalScale = typeof Config !== "undefined" ? (Config.options?.background?.widgets?.widgetsScale ?? 1) : 1;
            const sourceScale = rawScale * globalScale;
            rawScale *= root.fitFactor(refW, refH, screenW, screenH);
            rawX = root.mapAxis(rawX, refW, screenW, size?.width ?? 0, sourceScale, rawScale * globalScale);
            rawY = root.mapAxis(rawY, refH, screenH, size?.height ?? 0, sourceScale, rawScale * globalScale);
        }
        return {
            "x": rawX,
            "y": rawY,
            "scale": rawScale,
            "forked": hasLocalFork
        };
    }

    // ── Which monitors build a widget ──────────────────────────────────────
    // An entry may carry `monitors`: the screen names it is drawn on, or "*"
    // for every screen. Without it the widget lives on the primary monitor
    // only. Every screen used to build every widget, which on two monitors
    // paid each widget twice in RAM; a widget is now built only where it is
    // shown, so a second screen costs nothing until something is added there.
    // An entry whose monitors are all disconnected falls back to the primary
    // one rather than disappearing with the cable.

    readonly property var connectedScreens: Quickshell.screens.map(s => s.name)

    // targetMonitor when set and connected, else the first external screen
    // (a laptop on a desk shows its widgets on the big one), else the first.
    readonly property string primaryMonitor: {
        const names = root.connectedScreens;
        const target = Config.options?.background?.widgets?.targetMonitor ?? "";
        if (target !== "" && names.includes(target))
            return target;
        const external = names.find(n => !/^(eDP|LVDS|DSI)/.test(n));
        return external ?? names[0] ?? "";
    }

    // LocalPreferences can restore a target that is no longer plugged in.
    // The window and its delegates must agree on the same connected output.
    readonly property string singleMonitor: {
        const cfg = Config.options?.background?.widgets;
        return cfg?.showOnlyOnSingleMonitor && cfg.targetMonitor ? root.primaryMonitor : "";
    }

    function monitorsOf(entry) {
        // Read back from Config's list<var>, the nested array is a QML sequence
        // wrapper, not a JS Array: Array.isArray rejects it, so take any array-like.
        const m = entry?.monitors;
        if (!m || typeof m === "string" || typeof m.length !== "number")
            return [];
        return Array.from(m).filter(n => typeof n === "string" && n !== "");
    }

    function showsOn(entry, monitorName) {
        if (!entry)
            return false;
        if (!monitorName)
            return true;
        if (root.singleMonitor !== "")
            return monitorName === root.singleMonitor;
        const own = root.monitorsOf(entry);
        if (own.includes("*") || own.includes(monitorName))
            return true;
        if (own.some(n => root.connectedScreens.includes(n)))
            return false;
        return monitorName === root.primaryMonitor;
    }

    function showsOnAll(entry) {
        return root.monitorsOf(entry).includes("*");
    }

    // Writers mutate `entry` in place (callers pass a clone).
    function setShownOn(entry, monitorName, shown) {
        if (!entry || !monitorName)
            return;
        let own = root.monitorsOf(entry).filter(n => n !== "*");
        if (own.length === 0 || root.showsOnAll(entry))
            own = root.showsOnAll(entry) ? root.connectedScreens.slice() : [root.primaryMonitor];
        own = own.filter(n => n !== monitorName);
        if (shown)
            own.push(monitorName);
        entry.monitors = own;
    }

    function setShownOnAll(entry, all, monitorName) {
        if (!entry)
            return;
        entry.monitors = all ? ["*"] : [monitorName || root.primaryMonitor];
    }

    function findEntry(list, instanceId) {
        const entries = list || [];
        for (let i = 0; i < entries.length; i++) {
            if (entries[i].id === instanceId)
                return entries[i];
        }
        return null;
    }

    function resolveIn(list, instanceId, monitorName, lock = false, screenW = 0, screenH = 0) {
        return root.resolve(root.findEntry(list, instanceId), monitorName, lock, screenW, screenH);
    }

    // The fork starts from whatever the surface currently shows, so forking
    // never moves anything.
    function _ensureFork(entry, monitorName, lock) {
        const key = root._mapKey(lock);
        if (!entry[key] || typeof entry[key] !== "object")
            entry[key] = {};
        let forked = entry[key][monitorName];
        if (!forked || typeof forked !== "object") {
            const current = root.resolve(entry, monitorName, lock);
            forked = { "x": current.x, "y": current.y };
            // Preserve a size inherited from another monitor.
            if (entry.scale !== undefined || current.scale !== 1)
                forked.scale = current.scale;
            entry[key][monitorName] = forked;
        }
        return forked;
    }

    // A fork still in a preset author's coordinates becomes this screen's
    // before anything is written into it: a move would otherwise land local
    // x/y next to the author's scale and stamp, mixing two resolutions.
    function _localizeFork(entry, monitorName, lock) {
        const forked = root.fork(entry, monitorName, lock);
        if (!forked || !(Number(forked.refWidth) > 0))
            return;
        const shown = root.resolve(entry, monitorName, lock);
        forked.x = shown.x;
        forked.y = shown.y;
        if (forked.scale !== undefined || entry.scale !== undefined || shown.scale !== 1)
            forked.scale = shown.scale;
        delete forked.refWidth;
        delete forked.refHeight;
    }

    // Newly dropped and duplicated widgets already use local screen coordinates.
    function setDesktopOrigin(entry, monitorName, x, y) {
        entry.x = x;
        entry.y = y;
        const size = root._screenSize(monitorName);
        if (size) {
            entry.refWidth = size.width;
            entry.refHeight = size.height;
        }
    }

    // Writers mutate `entry` in place; callers pass a clone. Without a monitor
    // name the legacy values are written, which is what every pre-fork caller
    // did and what a monitor without a fork follows.
    function setPosition(entry, monitorName, x, y, lock = false) {
        if (!entry)
            return;
        root._localizeFork(entry, monitorName, lock);
        if (!lock)
            root.setDesktopOrigin(entry, monitorName, x, y);
        if (!monitorName)
            return;
        const forked = root._ensureFork(entry, monitorName, lock);
        forked.x = x;
        forked.y = y;
    }

    function setScale(entry, monitorName, scale, lock = false) {
        if (!entry)
            return;
        root._localizeFork(entry, monitorName, lock);
        // Resolve the old visual position before changing the inherited scale.
        const forked = monitorName ? root._ensureFork(entry, monitorName, lock) : null;
        if (forked)
            forked.scale = scale;
        if (lock)
            return;
        entry.scale = scale;
        // The size is this screen's now, so the origin and the reference beside it
        // must be too, or another monitor would shrink it by the author's screen.
        if (forked && root._screenSize(monitorName))
            root.setDesktopOrigin(entry, monitorName, forked.x, forked.y);
    }

    // Moving or resizing a widget on the lock surface gives it a lock
    // placement of its own: a "keep" or "center" widget turns "custom", its
    // fork on this monitor seeded from what the desktop shows so claiming
    // never moves anything (a stale fork from an earlier custom placement is
    // replaced). The caller writes the new position or scale right after.
    function claimLockPlacement(entry, monitorName) {
        if (!entry || root.ownsLockPlacement(entry))
            return;
        entry.lockBehavior = "custom";
        if (!monitorName)
            return;
        const desktop = root.resolve(entry, monitorName, false);
        const forked = { "x": desktop.x, "y": desktop.y };
        if (entry.scale !== undefined || root.fork(entry, monitorName, false)?.scale !== undefined
                || desktop.scale !== 1)
            forked.scale = desktop.scale;
        if (!entry.lockPositions || typeof entry.lockPositions !== "object")
            entry.lockPositions = {};
        entry.lockPositions[monitorName] = forked;
    }

    // Drops the monitor's fork so it follows the legacy values (or, for the
    // lock surface, the desktop) again. Returns whether anything changed.
    function clearFork(entry, monitorName, lock = false) {
        if (!root.fork(entry, monitorName, lock))
            return false;
        const key = root._mapKey(lock);
        delete entry[key][monitorName];
        if (Object.keys(entry[key]).length === 0)
            delete entry[key];
        return true;
    }
}
