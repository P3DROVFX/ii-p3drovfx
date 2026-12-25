pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

/**
 * The line to the backend (scripts/sysmon/sysmon.cpp): what it says, kept as it says it, plus the
 * last minute of every reading. Nothing here knows about pages; see MonitorDevices for the parts
 * of the machine as the app shows them and MonitorProcesses for the list.
 *
 * II_MONITOR_FIXTURE=<file> replays recorded messages (one JSON per line) instead of running it.
 */
Singleton {
    id: root

    readonly property string fixture: Quickshell.env("II_MONITOR_FIXTURE") ?? ""
    readonly property string launcher: `${Directories.scriptPath}/sysmon/run.sh`
    readonly property string stateDir: `${Directories.appsState}/../sysmon`

    property var machine: null
    property var tick: null
    property int beat: 0
    /// The first comparison has been made: before it, rates and percentages do not exist.
    readonly property bool ready: root.tick?.ready ?? false
    property bool live: true
    property int interval: 1000
    /// starting | fetch | build | running | failed
    property string status: "starting"
    property string diagnostic: ""
    property bool _retried: false

    /// pid → {pid, comm, exe, cmd, user, uid, ppid, group, start, kernel}
    property var info: ({})
    /// Latest rows of the list while someone wants them: group pid → [cpu, mem, gpu, disk, net, threads, state, n]
    property var rows: ({})
    property var kids: ({})
    /// pid → [pid, cpu, mem, gpu, disk, net, processes in its branch, then the five of the whole branch], parents
    /// first; null while nobody asks for it.
    property var tree: null
    property var detail: null
    /// range → the message, for "1h" and "24h"
    property var history: ({})
    /// What was recorded of each Bluetooth device: its charge, use and past charges.
    property var accessories: []
    /// Fixtures may name programs that are not installed here.
    property var fixtureNames: ({})

    /// Fresh numbers of the list between two ticks.
    signal listed
    signal answered(var result)
    signal alerted(var alert)
    signal hardwareSwapped(var before, var after)

    // ── What the pages need ─────────────────────────────────────────────

    readonly property int span: 60
    property var _rings: ({})

    function _push(key: string, value: var): void {
        const r = root._rings[key] || (root._rings[key] = []);
        r.push(value === undefined ? null : value);
        if (r.length > root.span + 9)
            r.shift();
    }

    /// Buffered charts request eight extra readings for offscreen pairs and spline support.
    /// `span + 1` samples of a reading, oldest first and the current one last; null where there is
    /// none. Keys: cpu, cpu0, mem, cache, <gpu id>, <npu id>, <disk>:r, <disk>:w, <nic>:rx, <nic>:tx,
    /// and disk:r, disk:w, net:rx, net:tx for the sums. Depends on `beat`, so a binding follows it.
    function samples(key: string, range: string, buffered: bool): var {
        root.beat;
        const ring = root._rings[key] || [];
        const n = root.span + (buffered ? 9 : 1);
        if (!range || range === "1m") {
            const out = ring.slice(-n);
            while (out.length < n)
                out.unshift(null);
            return out;
        }
        const h = root.history[range];
        const now = ring.length ? ring[ring.length - 1] : null;
        let v = null;
        if (h) {
            const at = key.lastIndexOf(":");
            const id = at > 0 ? key.slice(0, at) : key, way = at > 0 ? (key.slice(at + 1) === "r" || key.slice(at + 1) === "rx" ? 0 : 1) : -1;
            if (key.startsWith("cpu"))
                v = h.cpu;
            else if (key === "mem")
                v = h.mem;
            else if (way >= 0)
                v = h.disk[id]?.[way] ?? h.net[id]?.[way] ?? null;
            else
                v = h.gpu[key] ?? (root.machine?.npu?.some(x => x.id === key) ? h.npu : null);
        }
        const out = v ? Array.from(v) : new Array(root.span).fill(null);
        out.push(now);
        return out;
    }
    /// The last raw readings of the ring, without padding.
    function ring(key: string): var {
        root.beat;
        return root._rings[key] || [];
    }

    // ── Asking ──────────────────────────────────────────────────────────

    property bool wantProcesses: false
    property bool wantTree: false
    property bool wantLatency: false
    property var expanded: []
    onWantProcessesChanged: root._want()
    onWantTreeChanged: root._want()
    onWantLatencyChanged: root._want()
    onExpandedChanged: root.send("expand " + (root.expanded.join(",") || "0"))
    onIntervalChanged: root.send("interval " + root.interval)
    onLiveChanged: root.send(root.live ? "resume" : "pause")

    function _want(): void {
        const w = ["net"];
        if (root.wantProcesses)
            w.push("procs");
        if (root.wantProcesses && root.wantTree)
            w.push("tree");
        if (root.wantLatency)
            w.push("ping");
        root.send("want " + w.join(","));
    }
    function send(line: string): void {
        if (helper.running && root.status === "running")
            helper.write(line + "\n");
    }
    function askHistory(range: string): void {
        if (range && range !== "1m")
            root.send("history " + range);
    }
    function askAccessories(): void {
        root.send("accessories");
    }
    function askDetail(pid: int): void {
        root.send("detail " + pid);
    }
    /// A signal to every process of a group: TERM, KILL, STOP or CONT.
    function signalGroup(name: string, pid: int): void {
        root.send(`signal ${name} ${root._targets(pid)}`);
    }
    function reniceGroup(value: int, pid: int): void {
        root.send(`nice ${value} ${root._targets(pid)}`);
    }
    function eject(disk: string): void {
        root.send("eject " + disk);
    }
    function groupPids(pid: int): var {
        return Object.values(root.info).filter(p => p.group === pid).map(p => p.pid);
    }
    function _targets(pid: int): string {
        return Object.values(root.info).filter(p => p.group === pid).map(p => `${p.pid}:${p.start}`).join(",");
    }

    // ── Listening ───────────────────────────────────────────────────────

    function handle(line: string): void {
        let m;
        try {
            m = JSON.parse(line);
        } catch (e) {
            console.warn("[Monitor] unreadable message:", line.slice(0, 120));
            return;
        }
        if (m.type === "tick")
            root._tick(m);
        else if (m.type === "rows") {
            root._rows(m);
            root.listed();
        } else if (m.type === "accessories")
            root.accessories = m.list;
        else if (m.type === "machine") {
            const before = root.machine;
            root.machine = m;
            if (!root.fixture.length && root.status !== "running") {
                root.status = "running";
                root._want();
                root.send("interval " + root.interval);
                if (root.expanded.length)
                    root.send("expand " + root.expanded.join(","));
                if (!root.live)
                    root.send("pause");
            }
            if (before)
                root.hardwareSwapped(before, m);
        } else if (m.type === "history") {
            const h = Object.assign({}, root.history);
            h[m.range] = m;
            root.history = h;
        } else if (m.type === "detail")
            root.detail = m;
        else if (m.type === "result")
            root.answered(m);
        else if (m.type === "alert")
            root.alerted(m);
        else if (m.type === "names")
            root.fixtureNames = m.names;
    }

    function _rows(m: var): void {
        const rows = {}, kids = {};
        for (const r of m.rows)
            rows[r[0]] = r;
        for (const g in m.kids) {
            kids[g] = m.kids[g];
            for (const r of m.kids[g])
                if (r[0] !== Number(g))
                    rows[r[0]] = r;
        }
        root.rows = rows;
        root.kids = kids;
        root.tree = m.tree ? new Map(m.tree.map(r => [r[0], r])) : null;
    }
    function _tick(m: var): void {
        for (const i of m.info)
            root.info[i[0]] = { pid: i[0], comm: i[1], exe: i[2], cmd: i[3], user: i[4], uid: i[5], ppid: i[6], group: i[7], start: i[8], kernel: i[9] };
        for (const pid of m.gone)
            delete root.info[pid];
        if (m.rows)
            root._rows(m);
        if (m.ready) {
            root._push("cpu", m.cpuAll);
            m.cpu.forEach((c, i) => root._push("cpu" + (root.machine?.cpu?.[i]?.id ?? `cpu${i}`).replace("cpu", ""), c.usage));
            for (const g of m.gpu)
                root._push(g.id, g.usage);
            for (const n of m.npu)
                root._push(n.id, n.usage);
            const sum = [0, 0, 0, 0];
            for (const d of m.disk) {
                root._push(d.id + ":r", d.read);
                root._push(d.id + ":w", d.write);
                sum[0] += d.read;
                sum[1] += d.write;
            }
            for (const n of m.net) {
                root._push(n.id + ":rx", n.rx);
                root._push(n.id + ":tx", n.tx);
                // A tunnel's traffic already went through the card that carries it.
                if (root.machine?.net?.find(x => x.id === n.id)?.kind !== "vpn") {
                    sum[2] += n.rx;
                    sum[3] += n.tx;
                }
            }
            root._push("disk:r", sum[0]);
            root._push("disk:w", sum[1]);
            root._push("net:rx", sum[2]);
            root._push("net:tx", sum[3]);
        }
        root._push("mem", m.mem.used);
        root._push("cache", m.mem.cache);
        root.tick = m;
        root.beat++;
    }

    Component.onCompleted: if (!root.fixture.length) root.start("auto")

    function start(action: string): void {
        if (helper.running || root.fixture.length)
            return;
        if (action !== "run")
            root._retried = false;
        root.status = "starting";
        root.diagnostic = "";
        root.info = {};
        root._rings = {};
        helper.command = ["bash", root.launcher, action, "live", "--state", root.stateDir, "--interval", String(root.interval)];
        helper.running = true;
    }

    Process {
        id: helper
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => root.handle(line)
        }
        stderr: SplitParser {
            onRead: line => {
                if (line === "sysmon-setup:build" || line === "sysmon-setup:fetch") {
                    root.status = line.slice("sysmon-setup:".length);
                    return;
                }
                console.warn("[Monitor]", line);
                root.diagnostic = (root.diagnostic + line + "\n").slice(-1200);
            }
        }
        onExited: {
            if (root.status === "running" && !root._retried) {
                root._retried = true;
                root.status = "starting";
                again.start();
            } else {
                root.status = "failed";
            }
        }
    }
    Timer {
        id: again
        interval: 1500
        onTriggered: root.start("run")
    }

    FileView {
        path: root.fixture
        blockLoading: true
        onLoaded: {
            for (const line of text().split("\n"))
                if (line.trim().length)
                    root.handle(line);
            root.status = "running";
        }
    }
}
