pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common
import qs.modules.common.functions
import "vitals/VitalsLogic.js" as Logic

/**
 * Standalone VitalsService for apps/vitals.qml.
 *
 * Lazy by default (`activate()` is only called by apps/vitals.qml, so zero cost for
 * Clock, Notes, Calendar, Email, Gallery or Files). Reads the same disk store under
 * `~/.local/state/quickshell/user/vitals/` maintained by the shell's VitalsService
 * via FileView (watchChanges: true), and forwards live actions and status queries to
 * the shell via `qs -c ii ipc call vitals ...` without booting IiLinkService.
 */
Singleton {
    id: root

    property bool _active: false

    function activate(): void {
        if (root._active)
            return;
        root._active = true;
        root.refreshStatus();
    }

    readonly property bool enabled: Config.options?.iiTools?.vitals?.enable ?? false
    readonly property string stepsFrom: Config.options?.vitals?.stepsFrom ?? "auto"
    readonly property int retentionDays: Config.options?.vitals?.retentionDays ?? 0
    readonly property string storeDir: FileUtils.trimFileProtocol(`${Directories.state}/user/vitals`)

    readonly property bool linked: root.enabled && root._linked
    readonly property string state: {
        if (!root.enabled)
            return "off";
        if (root.syncing)
            return "syncing";
        if (root.dates.length > 0)
            return "ready";
        if (!root._hasPeers && !IiLinkService.hasPeers)
            return "notPaired";
        if (!root._phoneConnected)
            return "offline";
        if (!root.linked || root.lastError !== "")
            return "noFeature";
        return "empty";
    }
    readonly property var meta: root._meta
    readonly property var index: root._data.index
    readonly property var dates: root._data.dates
    readonly property var present: root._data.present
    readonly property real lastSync: root._lastSync
    readonly property bool syncing: root._syncing
    readonly property real progress: root._progress
    readonly property int dataVersion: root._data.version
    readonly property string lastError: root._lastError
    readonly property bool loaded: !root._active || (root._indexRead && root._syncRead && root._metaRead)

    signal dayLoaded(string date)
    signal routeLoaded(string id)

    property var _meta: null
    property var _data: ({ index: {}, dates: [], present: {}, version: 0 })
    property real _lastSync: 0
    property var _routes: ({})
    property bool _linked: false
    property bool _phoneConnected: false
    property bool _hasPeers: false
    property bool _syncing: false
    property real _progress: 0
    property string _lastError: ""
    property bool _indexRead: false
    property bool _syncRead: false
    property bool _metaRead: false

    function _today(): string {
        return Qt.formatDate(new Date(), "yyyy-MM-dd");
    }

    function _setIndex(nextIndex: var): void {
        const sortedDates = Object.keys(nextIndex).sort();
        const present = Logic.presentSet(nextIndex);
        root._data = {
            index: nextIndex,
            dates: sortedDates,
            present: present,
            version: root._data.version + 1
        };
    }

    // ── Reads ───────────────────────────────────────────────────────────

    function summary(date: string): var {
        return root._data.index[date] ?? null;
    }

    function series(key: string, fromDate, toDate): var {
        return Logic.series(root._data.index, root._data.dates, key, fromDate ?? "", toDate ?? "");
    }

    function latest(key: string): var {
        return Logic.latest(root._data.index, root._data.dates, key);
    }

    function day(date: string): var {
        const cached = root._dayCache[date];
        if (cached !== undefined) {
            root._touch(date);
            return cached;
        }
        if (root._data.index[date] !== undefined)
            root._read("day", date);
        return null;
    }

    function sleepFor(date: string): var {
        const s = root._data.index[date];
        if (!s?.sleep)
            return null;
        const d = root._dayCache[date];
        if (d === undefined)
            root._read("day", date);
        return Logic.sleepFor(s, d ?? null);
    }

    function age(): int {
        return Logic.age(root._meta?.profile?.birthDate ?? "", root._today());
    }

    function hrZones(): var {
        return Logic.hrZones(root.age());
    }

    function route(id: string): var {
        const cached = root._routeCache[id];
        if (cached !== undefined)
            return cached;
        if (root._routes[id] === 1) {
            root._read("route", id);
        } else if (root._routes[id] === undefined && /^[0-9a-f]{16}$/.test(id) && root._meta?.routes === true) {
            Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "vitals", "requestRoute", id]);
        }
        return null;
    }

    // ── Forwarded actions & config mutations ────────────────────────────

    function setConfig(dottedPath: string, value): void {
        const path = String(dottedPath ?? "").trim();
        if (!path)
            return;
        const keys = path.split(".");
        let cursor = Config.options;
        for (let i = 0; i < keys.length - 1; i++) {
            if (!cursor || typeof cursor[keys[i]] !== "object" || cursor[keys[i]] === null)
                cursor[keys[i]] = {};
            cursor = cursor[keys[i]];
        }
        cursor[keys[keys.length - 1]] = value;
        Config.optionsChanged();
        Quickshell.execDetached([
            "qs", "-c", "ii", "ipc", "call", "vitals", "setConfig",
            path, JSON.stringify(value)
        ]);
        Qt.callLater(root.refreshStatus);
    }

    function syncNow(): void {
        if (!root.enabled)
            return;
        Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "vitals", "syncNow"]);
        statusKick.restart();
    }

    function setStepsFrom(v: string): void {
        if (!["auto", "health", "phone"].includes(v) || v === root.stepsFrom)
            return;
        root.setConfig("vitals.stepsFrom", v);
        statusKick.restart();
    }

    function setRetention(days: int): void {
        if (![0, 365, 90].includes(days) || days === root.retentionDays)
            return;
        root.setConfig("vitals.retentionDays", days);
    }

    function deleteLocalCopy(): void {
        root._meta = null;
        root._lastSync = 0;
        root._routes = ({});
        root._routeCache = ({});
        root._dayCache = ({});
        root._dayOrder = [];
        root._setIndex({});
        Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "vitals", "deleteLocalCopy"]);
        statusKick.restart();
    }

    onEnabledChanged: {
        if (!root.enabled) {
            root._meta = null;
            root._lastSync = 0;
            root._routes = ({});
            root._routeCache = ({});
            root._dayCache = ({});
            root._dayOrder = [];
            root._indexRead = root._syncRead = root._metaRead = false;
            root._syncing = false;
            root._progress = 0;
            root._linked = false;
            root._lastError = "";
            root._setIndex({});
        } else if (root._active) {
            root.refreshStatus();
        }
    }

    // ── Live status from shell via IPC ──────────────────────────────────

    function refreshStatus(): void {
        if (!root._active || statusProc.running)
            return;
        statusProc.running = true;
    }

    Timer {
        id: statusKick
        interval: 250
        repeat: false
        onTriggered: root.refreshStatus()
    }

    Timer {
        id: statusPoll
        running: root._active
        interval: root._syncing ? 1000 : 5000
        repeat: true
        onTriggered: root.refreshStatus()
    }

    Process {
        id: statusProc
        command: ["qs", "-c", "ii", "ipc", "call", "vitals", "status"]
        stdout: StdioCollector {
            id: statusOut
            onStreamFinished: {
                const raw = statusOut.text.trim();
                if (!raw)
                    return;
                try {
                    const parsed = JSON.parse(raw);
                    root._linked = Boolean(parsed.linked);
                    root._phoneConnected = Boolean(parsed.phoneConnected);
                    root._hasPeers = Boolean(parsed.hasPeers);
                    root._syncing = Boolean(parsed.syncing);
                    root._progress = Number(parsed.progress) || 0;
                    root._lastError = String(parsed.lastError ?? "");
                } catch (e) {}
            }
        }
    }

    // ── Disk store watchers ─────────────────────────────────────────────

    FileView {
        id: indexFile
        path: (root._active && root.enabled) ? `${root.storeDir}/index.json` : ""
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const parsed = JSON.parse(indexFile.text());
                const days = (parsed?.days && typeof parsed.days === "object") ? parsed.days : {};
                // Invalidate cached day entries whose hash changed after a sync.
                for (const d of Object.keys(root._dayCache)) {
                    if (!days[d] || root._dayCache[d]?.hash !== days[d]?.hash)
                        delete root._dayCache[d];
                }
                root._setIndex(days);
            } catch (e) {
                // Shell may be mid-write; next fileChanged will bring the full file.
            }
            root._indexRead = true;
        }
        onLoadFailed: {
            root._setIndex({});
            root._indexRead = true;
        }
    }

    FileView {
        id: syncFile
        path: (root._active && root.enabled) ? `${root.storeDir}/sync.json` : ""
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const s = JSON.parse(syncFile.text());
                root._lastSync = Number(s?.lastSync) || 0;
                const prevRoutes = root._routes;
                const nextRoutes = (s?.routes && typeof s.routes === "object") ? s.routes : ({});
                root._routes = nextRoutes;
                // If a newly fetched route just appeared on disk, load it if requested.
                for (const id of Object.keys(nextRoutes)) {
                    if (nextRoutes[id] === 1 && prevRoutes[id] !== 1 && root._routeCache[id] === undefined)
                        root._read("route", id);
                }
            } catch (e) {}
            root._syncRead = true;
            root.refreshStatus();
        }
        onLoadFailed: {
            root._syncRead = true;
        }
    }

    FileView {
        id: metaFile
        path: (root._active && root.enabled) ? `${root.storeDir}/meta.json` : ""
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const m = JSON.parse(metaFile.text());
                if (Logic.metaError(m) === "")
                    root._meta = m;
            } catch (e) {}
            root._metaRead = true;
        }
        onLoadFailed: {
            root._metaRead = true;
        }
    }

    // ── Lazy day/route reader with bounded LRU cache ────────────────────

    readonly property int _cacheSize: 14
    property var _dayCache: ({})
    property var _dayOrder: []
    property var _routeCache: ({})
    property var _readQueue: []
    property var _reading: null

    function _touch(date: string): void {
        root._dayOrder = root._dayOrder.filter(x => x !== date).concat([date]);
    }

    function _cache(date: string, d: var): void {
        root._dayCache[date] = d;
        root._touch(date);
        while (root._dayOrder.length > root._cacheSize) {
            delete root._dayCache[root._dayOrder[0]];
            root._dayOrder = root._dayOrder.slice(1);
        }
    }

    function _read(kind: string, key: string): void {
        if (root._readQueue.some(j => j.kind === kind && j.key === key)
            || (root._reading?.kind === kind && root._reading?.key === key))
            return;
        root._readQueue = root._readQueue.concat([{ kind: kind, key: key }]);
        root._readNext();
    }

    function _readNext(): void {
        if (root._reading !== null || root._readQueue.length === 0)
            return;
        const job = root._readQueue[0];
        root._readQueue = root._readQueue.slice(1);
        root._reading = job;
        const path = `${root.storeDir}/${job.kind === "day" ? "days" : "routes"}/${job.key}.json`;
        if (reader.path === path)
            reader.reload();
        else
            reader.path = path;
    }

    function _readDone(text: var): void {
        const job = root._reading;
        root._reading = null;
        if (job !== null && text !== null) {
            let parsed = null;
            try {
                parsed = JSON.parse(text);
            } catch (e) {}
            if (job.kind === "day") {
                const want = root._data.index[job.key];
                if (Logic.dayError(parsed) === "" && parsed.date === job.key
                    && want !== undefined && parsed.hash === want.hash) {
                    root._cache(job.key, parsed);
                    root.dayLoaded(job.key);
                }
            } else {
                const points = Logic.routePoints(parsed?.points);
                if (points !== null) {
                    root._routeCache[job.key] = points;
                    root.routeLoaded(job.key);
                }
            }
        }
        Qt.callLater(root._readNext);
    }

    FileView {
        id: reader
        printErrors: false
        onLoaded: root._readDone(reader.text())
        onLoadFailed: root._readDone(null)
    }
}
