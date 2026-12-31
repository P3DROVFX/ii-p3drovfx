pragma ComponentBehavior: Bound
import QtQml
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services
import qs.music

QtObject {
    id: root

    property bool daemonReady: false
    property bool available: true
    property var missingDependencies: []
    // From scripts/ytmusic/mix_install.py: {distro, distroName, options: [{id, label, command, kind, extras}]}.
    property var installPlan: ({})
    property bool rechecking: false
    property var _recheckCb: null
    property bool rubberbandAvailable: false
    property bool closing: false
    property int _nextId: 1
    property var _pending: ({})

    property var catalog: null
    signal received(var message)
    signal disconnected()
    signal closed()                 // it ended after shutdown()

    // ── Daemon Process (lazy-started on first request) ───────────────────────
    readonly property Process daemon: Process {
        id: daemonProc
        command: {
            const cmd = ["python3", Directories.scriptPath + "/ytmusic/mix_daemon.py"];
            if (Quickshell.env("II_MUSIC_MIX_SILENT") === "1" || MusicStore.backend.fake.length > 0)
                cmd.push("--silent");
            return cmd;
        }
        stdinEnabled: true
        stdout: SplitParser { onRead: line => root._receive(line) }
        onStarted: {
            root.daemonReady = true;
            root.request({ op: "getCatalog" }, res => {
                if (res.ok && res.data?.schemaVersion === 2) root.catalog = res.data;
            });
            for (const id of Object.keys(root._pending)) root._send(id);
        }
        onExited: {
            root.daemonReady = false;
            if (root.closing) return root.closed();
            for (const id of Object.keys(root._pending)) {
                root._finish(id, { ok: false, error: "mix_daemon_exited" });
            }
            root._recheckDone();
            root.disconnected();
        }
    }

    function turnOff(): void {
        if (daemonProc.running) daemonProc.running = false;
    }

    function request(payload, cb): void {
        if (root.closing) {
            if (cb) cb({ ok: false, error: "closing" });
            return;
        }
        const id = root._nextId++;
        const req = Object.assign({}, payload, { id: id });
        root._pending[id] = { cb: cb || null, line: JSON.stringify(req) + "\n" };
        if (root.daemonReady) root._send(id);
        else if (!daemonProc.running) daemonProc.running = true;
    }

    function _send(id): void {
        const entry = root._pending[id];
        if (!entry || !entry.line) return;
        daemonProc.write(entry.line);
        entry.line = "";
    }

    function _finish(id, res): void {
        const entry = root._pending[id];
        if (!entry) return;
        delete root._pending[id];
        if (entry.cb) entry.cb(res);
    }

    function _receive(line: string): void {
        if (root.closing) return;
        let msg;
        try { msg = JSON.parse(line); } catch (_) { return; }
        if (!msg || typeof msg !== "object") return;

        if (msg.event) {
            root._handleEvent(msg);
            return;
        }
        if (typeof msg.id === "number" || typeof msg.id === "string") {
            if (msg.error || msg.result?.ok === false)
                root._finish(msg.id, { ok: false, error: String(msg.error || msg.result.reason || "mix_failed"), data: msg.result });
            else root._finish(msg.id, { ok: true, data: msg.result });
        }
    }

    function _applyDependencies(deps, availFlag): void {
        const isAvail = (availFlag !== undefined)
            ? Boolean(availFlag)
            : (deps && typeof deps === "object" && deps.available !== undefined ? Boolean(deps.available) : true);
        root.available = isAvail;
        if (deps && typeof deps === "object") {
            root.missingDependencies = Array.isArray(deps.missingRequired) ? deps.missingRequired.slice() : [];
            root.installPlan = deps.install && typeof deps.install === "object" ? deps.install : ({});
        }
    }

    function unavailableText(): string {
        const miss = Array.from(root.missingDependencies || []).map(String);
        return miss.length > 0
            ? Translation.tr("Mix needs %1 to work").arg(miss.join(", "))
            : Translation.tr("The mixer could not start");
    }

    function notifyUnavailable(): void {
        MusicStore.toast(root.unavailableText(), "warning", "info",
            Translation.tr("How to install"), () => {
                MusicStore.nowPlayingOpen = false;
                MusicNav.go("preferences", { tab: "audio" });
            });
    }

    function _handleEvent(msg): void {
        if (msg.event === "ready") {
            if (msg.dependencies || msg.available !== undefined)
                root._applyDependencies(msg.dependencies, msg.available);
            root._recheckDone();
            root.request({ op: "ping" }, res => {
                if (res.ok && res.data) {
                    root.rubberbandAvailable = !!res.data.rubberband;
                    if (res.data.dependencies || res.data.available !== undefined)
                        root._applyDependencies(res.data.dependencies, res.data.available);
                }
            });
        }
        root.received(msg);
    }

    // Looks for the packages again: the daemon starts over and reports through a new
    // "ready" event. cb(available).
    function recheck(cb): void {
        if (root.closing || root.rechecking) return;
        root.rechecking = true;
        root._recheckCb = cb || null;
        root.request({ op: root.available ? "ping" : "recheckDependencies" }, res => {
            if (res.ok && res.data?.restarting) return;
            if (res.ok && res.data) root._applyDependencies(res.data.dependencies, res.data.available);
            root._recheckDone();
        });
    }

    function _recheckDone(): void {
        if (!root.rechecking) return;
        root.rechecking = false;
        const cb = root._recheckCb;
        root._recheckCb = null;
        if (cb) cb(root.available);
    }

    function shutdown(): void {
        root.closing = true;
        root._pending = {};
        daemonProc.stdinEnabled = false;
    }
}
