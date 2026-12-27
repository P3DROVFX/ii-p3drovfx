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
    property string dependencyMessage: ""
    property string dependencyInstallHint: ""
    property bool rubberbandAvailable: false
    property bool closing: false
    property int _nextId: 1
    property var _pending: ({})

    property var catalog: null
    signal received(var message)
    signal disconnected()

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
            if (root.closing) return;
            for (const id of Object.keys(root._pending)) {
                root._finish(id, { ok: false, error: "mix_daemon_exited" });
            }
            root.disconnected();
        }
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
            root.dependencyMessage = String(deps.message || "");
            root.dependencyInstallHint = String(deps.installHint || "");
        } else if (!isAvail) {
            root.dependencyMessage = Translation.tr("Mixer disabled: missing optional dependencies (numpy, scipy, ffmpeg).");
        }
    }

    function notifyUnavailable(): void {
        const miss = Array.from(root.missingDependencies || []).map(String);
        const msg = miss.length > 0
            ? Translation.tr("Mix needs %1 to work").arg(miss.join(", "))
            : Translation.tr("The mixer could not start");
        MusicStore.toast(msg, "warning", "info", "", null);
    }

    function _handleEvent(msg): void {
        if (msg.event === "ready") {
            if (msg.dependencies || msg.available !== undefined)
                root._applyDependencies(msg.dependencies, msg.available);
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

    function reprobe(cb): void {
        if (root.closing) {
            if (cb) cb({ ok: false, error: "closing" });
            return;
        }
        root.request({ op: "ping" }, res => {
            if (res.ok && res.data) {
                root.rubberbandAvailable = !!res.data.rubberband;
                if (res.data.dependencies || res.data.available !== undefined)
                    root._applyDependencies(res.data.dependencies, res.data.available);
            }
            if (cb) cb(res);
        });
    }

    function shutdown(): void {
        root.closing = true;
        root._pending = {};
        daemonProc.stdinEnabled = false;
    }
}
