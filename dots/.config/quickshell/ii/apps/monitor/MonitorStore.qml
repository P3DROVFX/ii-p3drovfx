pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services

/// Where the person is in the app, what they chose, and what they asked for.
Singleton {
    id: root

    // ── Place ───────────────────────────────────────────────────────────

    /// home | proc | cpu | mem | gpu | npu | disk | net | bat | hw | sys
    property string page: "home"
    /// 1m | 1h | 24h
    property string range: "1m"
    /// "" | settings | task
    property string sheet: ""
    /// The program whose sheet is open on the process page, or 0.
    property int selected: 0
    /// The disk page shows the grid of every disk.
    property bool showAll: false
    /// services | startup | users
    property string tab: "services"
    property bool compact: false
    property var _chosen: ({}) // kind → device id

    readonly property var parts: MonitorDevices.list(root.page)
    /// The part on screen. Falls back to the first when the chosen one is unplugged.
    readonly property var part: root.parts.find(d => d.id === root._chosen[root.page]) ?? root.parts[0] ?? null
    readonly property bool isPart: MonitorDevices.kinds.includes(root.page)
    readonly property bool railOpen: settings.rail && !(root.sheet.length && (root.page === "home" || root.page === "hw"))

    function go(page: string): void {
        root.page = page;
        root.sheet = "";
        root.selected = 0;
        root.showAll = false;
    }
    function choose(part: var): void {
        const c = Object.assign({}, root._chosen);
        c[part.kind] = part.id;
        root._chosen = c;
        root.showAll = false;
        if (root.page !== part.kind)
            root.go(part.kind);
    }
    function openProcess(pid: int, metric: string): void {
        root.go("proc");
        MonitorProcesses.filter = "all";
        MonitorProcesses.query = "";
        if (metric.length && MonitorProcesses.metrics.includes(metric)) {
            MonitorProcesses.sort = metric;
            MonitorProcesses.descending = true;
        }
        root.selected = pid;
    }
    function toggleSheet(name: string): void {
        root.sheet = root.sheet === name ? "" : name;
        root.selected = 0;
    }
    function closeSheet(): void {
        root.sheet = "";
        root.selected = 0;
    }
    onPageChanged: {
        if (!MonitorDevices.kinds.includes(root.page) || root.page === "bat")
            root.range = "1m";
        // The day's totals, the week and the battery's past come with it.
        if (["disk", "net", "bat"].includes(root.page))
            MonitorData.askHistory("1h");
        if (root.page === "bat")
            MonitorData.askAccessories();
    }
    onRangeChanged: MonitorData.askHistory(root.range)
    // Later: while the lists are being rebuilt one of them can be empty for a moment.
    onPartsChanged: Qt.callLater(root._leaveGone)
    function _leaveGone(): void {
        // The last device of a kind is gone: so is its page.
        if (root.isPart && MonitorData.machine && root.parts.length === 0)
            root.go("home");
        if (root.showAll && root.parts.length < 5)
            root.showAll = false;
    }
    Timer {
        interval: 60000
        repeat: true
        running: root.range !== "1m" || ["disk", "net", "bat"].includes(root.page)
        onTriggered: MonitorData.askHistory(root.range === "1m" ? "1h" : root.range)
    }
    Timer { // sound starting or stopping only shows in what was recorded
        interval: 5000
        repeat: true
        running: root.page === "bat" && MonitorData.live && root.parts.some(d => d.accessory)
        onTriggered: MonitorData.askAccessories()
    }
    Binding {
        target: MonitorData
        property: "wantProcesses"
        value: root.page === "proc" || (root.page === "sys" && root.tab === "users")
    }
    Binding {
        target: MonitorData
        property: "wantLatency"
        value: root.page === "net"
    }
    // Asked again as long as a sheet is open: its chart moves.
    Connections {
        target: MonitorData
        function onStatusChanged() {
            if (MonitorData.status !== "running" || MonitorData.fixture.length)
                return;
            if (root.range !== "1m" || ["disk", "net", "bat"].includes(root.page))
                MonitorData.askHistory(root.range === "1m" ? "1h" : root.range);
            if (root.page === "bat")
                MonitorData.askAccessories();
        }
        function onBeatChanged() {
            if (root.selected)
                MonitorData.askDetail(root.selected);
        }
    }
    onSelectedChanged: {
        if (root.selected)
            MonitorData.askDetail(root.selected);
        if (root.selected)
            root.sheet = "";
    }

    // ── Header ──────────────────────────────────────────────────────────

    readonly property string title: {
        const n = root.parts.length, d = root.part;
        switch (root.page) {
        case "home": return Translation.tr("Overview");
        case "proc": return Translation.tr("Processes");
        case "cpu": return n > 1 ? Translation.tr("Processors") : Translation.tr("Processor");
        case "mem": return Translation.tr("Memory");
        case "gpu": return n > 1 ? Translation.tr("Graphics cards") : d?.integrated ? Translation.tr("Integrated graphics") : Translation.tr("Graphics card");
        case "npu": return "NPU";
        case "disk": return Translation.tr("Disks");
        case "net": return Translation.tr("Network");
        case "bat": return d?.accessory ? Translation.tr("Accessories") : MonitorDevices.batteries.length > 1 ? Translation.tr("Batteries") : Translation.tr("Battery");
        case "hw": return Translation.tr("Hardware");
        }
        return Translation.tr("Services");
    }
    readonly property string subtitle: {
        const n = root.parts.length, d = root.part, F = MonitorFormat, t = MonitorData.tick, m = MonitorData.machine;
        const now = d ? MonitorDevices.now(d) : null;
        switch (root.page) {
        case "home": return m ? `${m.host} · ${Translation.tr("up for %1").arg(F.duration(t?.uptime))}` : "";
        case "proc": return Translation.tr("%1 running").arg(t?.count ?? 0) + ` · ${Translation.tr("%1 of the CPU").arg(F.text("cpu", MonitorData.ready ? t.cpuAll : null))} · ${F.text("mem", t?.mem.used)}`;
        case "gpu": return n > 1 ? `${d?.label} · ${Translation.tr("%1 graphics cards").arg(n)}` : d?.name ?? "";
        case "cpu": return n > 1 ? Translation.tr("%1 of %2").arg(d?.label).arg(n) : d?.name ?? "";
        case "disk": return root.showAll ? Translation.tr("%1 disks, %2 volumes").arg(n).arg(MonitorDevices.volumes.length) : n > 1 ? `${d?.label} · ${Translation.tr("%1 disks").arg(n)}` : d ? `${d.label} · ${d.name}` : "";
        case "net": {
            if (!MonitorDevices.connected)
                return Translation.tr("No connection");
            if (d?.type === "wifi" && now?.ssid)
                return now.ssid + (now.wifi ? ` · Wi-Fi ${now.wifi}` : "");
            return now?.state === "up" && d?.type === "cable" ? Translation.tr("Connected by cable") : d?.name ?? "";
        }
        case "bat": {
            if (!d || d.accessory)
                return d?.link ?? "";
            const mode = ({ battery: Translation.tr("On battery"), charging: Translation.tr("Charging"), held: Translation.tr("Plugged in") })[MonitorDevices.batteryMode];
            return MonitorDevices.batteries.length > 1 ? `${mode} · ${d.label}` : `${mode} · ${Translation.tr("%1 profile").arg(root.profiles.find(p => p.id === root.profile)?.name.toLowerCase() ?? "")}`;
        }
        case "hw": return m ? `${m.host} · ${root.machineKind}` : "";
        case "sys": return ({ services: "systemd", startup: Translation.tr("What opens together with the system"), users: Translation.tr("Who is connected") })[root.tab];
        }
        return d?.name ?? "";
    }
    readonly property string machineKind: ({ notebook: Translation.tr("Laptop"), desktop: Translation.tr("Desktop computer"), server: Translation.tr("Server"), vm: Translation.tr("Virtual machine") })[MonitorData.machine?.kind] ?? ""
    /// A chart with a past is on screen.
    readonly property bool hasRange: ["cpu", "mem", "gpu", "npu", "disk", "net"].includes(root.page) && !root.showAll && ["ok", "fail"].includes(MonitorDevices.state(root.part))

    /// The rail, in its three groups: [{id, label, icon, value}].
    readonly property var rail: {
        const F = MonitorFormat, D = MonitorDevices, t = MonitorData.tick, b = D.batteries.length > 0;
        const bad = MonitorSystem.failed;
        const item = (id, label, icon, value) => ({ id: id, label: label, icon: icon, value: value });
        const one = [item("cpu", Translation.tr("Processor"), "memory", F.text("cpu", MonitorData.ready ? t.cpuAll : null)), item("mem", Translation.tr("Memory"), "memory_alt", F.percent(D.value(D.memories[0])))];
        if (D.gpus.length)
            one.push(item("gpu", Translation.tr("GPU"), "view_in_ar", D.busiestGpu ? F.text("gpu", D.busiestGpu.value) : F.dash));
        if (D.npus.length)
            one.push(item("npu", "NPU", "neurology", D.state(D.npus[0]) === "ok" ? F.percent(D.value(D.npus[0])) : F.dash));
        if (D.disks.length)
            one.push(item("disk", Translation.tr("Disks"), "hard_drive", D.volumes.length ? (D.volumes.find(v => v.mount === "/") ?? D.volumes[0]).used + "%" : ""));
        if (D.nets.length)
            one.push(item("net", Translation.tr("Network"), "swap_vert", D.connected ? F.text("net", root.netRate("rx") + root.netRate("tx")) : Translation.tr("No network")));
        if (D.bats.length)
            one.push(item("bat", b ? Translation.tr("Battery") : Translation.tr("Accessories"), !b ? D.bats[0].icon : D.batteryMode === "charging" ? "battery_charging_full" : "battery_5_bar", F.percent(b ? D.batteryPercent : D.value(D.bats[0]))));
        return [
            [item("home", Translation.tr("Overview"), "dashboard", ""), item("proc", Translation.tr("Processes"), "table_rows", String(t?.count ?? ""))],
            one,
            [item("hw", Translation.tr("Hardware"), "developer_board", ""), item("sys", Translation.tr("Services"), "manufacturing", bad ? String(bad) : "")]
        ];
    }
    /// Bytes per second of the whole machine, "rx" or "tx".
    function netRate(way: string): real {
        const r = MonitorData.ring("net:" + way);
        return r.length ? r[r.length - 1] ?? 0 : 0;
    }

    // ── Doing ───────────────────────────────────────────────────────────

    /// {text, icon, action (label or ""), run}
    property var notice: null
    function say(text: string, action: string, run: var): void {
        root.notice = { text: text, action: action ?? "", run: run ?? null };
        hide.restart();
    }
    Timer {
        id: hide
        interval: 6000
        onTriggered: root.notice = null
    }

    property int _ending: 0
    function endProcess(pid: int, force: bool): void {
        const who = MonitorNames.of(pid);
        root._acting = { name: who.name, entry: who.entry, verb: force ? "KILL" : "TERM", pids: MonitorData.groupPids(pid) };
        MonitorData.signalGroup(root._acting.verb, pid);
        root.selected = 0;
    }
    function suspendProcess(pid: int, on: bool): void {
        root._acting = { name: MonitorNames.of(pid).name, verb: on ? "STOP" : "CONT", pids: MonitorData.groupPids(pid) };
        MonitorData.signalGroup(root._acting.verb, pid);
    }
    /// low | normal | high
    function setPriority(pid: int, level: string): void {
        const v = { low: 10, normal: 0, high: -5 }[level];
        root._acting = { name: MonitorNames.of(pid).name, verb: "nice", value: v, pids: MonitorData.groupPids(pid) };
        MonitorData.reniceGroup(v, pid);
    }
    function priorityOf(nice: int): string {
        return nice > 4 ? "low" : nice < 0 ? "high" : "normal";
    }
    property var _acting: null
    Connections {
        target: MonitorData
        function onAnswered(r) {
            if (r.action === "eject") {
                const d = MonitorDevices.disks.find(x => x.id === r.arg);
                root.say(r.ok ? Translation.tr("%1: safe to remove").arg(d?.label ?? r.arg) : Translation.tr("%1 is still in use").arg(d?.label ?? r.arg));
                return;
            }
            const a = root._acting;
            if (!a)
                return;
            // Someone else's process: the system asks for the password, not this app.
            if (r.refused.length) {
                asRoot.command = r.action === "nice" ? ["pkexec", "renice", "-n", String(a.value), "-p"].concat(r.refused.map(String)) : ["pkexec", "kill", "-s", a.verb].concat(r.refused.map(String));
                asRoot.running = true;
                return;
            }
            root._done(r.ok);
        }
        function onAlerted(a) {
            if (settings.alert)
                Quickshell.execDetached(["notify-send", "-a", "ii System Monitor", "-i", "utilities-system-monitor", Translation.tr("The processor is at %1%").arg(a.value), a.who ? Translation.tr("%1 is using the most").arg(a.who) : ""]);
        }
        function onHardwareSwapped(before, after) {
            for (const k of ["disk", "net"]) {
                const old = before[k].map(x => x.id), now = after[k].map(x => x.id);
                const added = now.find(x => !old.includes(x)), gone = old.find(x => !now.includes(x));
                if (added) {
                    const d = MonitorDevices.list(k).find(x => x.id === added);
                    if (d && d.type !== "vpn")
                        root.say(Translation.tr("%1 plugged in").arg(d.label), Translation.tr("See"), () => root.choose(d));
                } else if (gone && root._labels[gone])
                    root.say(Translation.tr("%1 removed").arg(root._labels[gone]));
            }
            root._remember();
        }
    }
    property var _labels: ({})
    function _remember(): void {
        const l = {};
        for (const d of MonitorDevices.disks.concat(MonitorDevices.nets.filter(x => x.type !== "vpn")))
            l[d.id] = d.label;
        root._labels = l;
    }
    Connections {
        target: MonitorDevices
        function onDisksChanged() {
            if (!Object.keys(root._labels).length)
                root._remember();
        }
    }
    Process {
        id: asRoot
        onExited: code => {
            if (code === 126 || code === 127)
                root._acting = null; // the password was not given
            else
                root._done(code === 0);
        }
    }
    function _done(ok: bool): void {
        const a = root._acting;
        root._acting = null;
        if (!a)
            return;
        if (!ok) {
            root.say(Translation.tr("%1 did not obey").arg(a.name));
            return;
        }
        if (a.verb === "TERM" || a.verb === "KILL")
            root.say(Translation.tr("%1 closed").arg(a.name), a.entry ? Translation.tr("Reopen") : "", a.entry ? () => a.entry.execute() : null);
    }

    function eject(disk: var): void {
        MonitorData.eject(disk.id);
    }
    /// Runs a command line as the person typed it.
    function runTask(line: string, asAdmin: bool): void {
        const c = line.trim();
        if (!c.length)
            return;
        Quickshell.execDetached(asAdmin ? ["pkexec", "sh", "-c", `cd "$1" && exec sh -c "$2"`, "sh", String(Quickshell.env("HOME")), c] : ["sh", "-c", `cd "$HOME" && exec sh -c "$1"`, "sh", c]);
        settings.recent = [c].concat(settings.recent.filter(x => x !== c)).slice(0, 4);
        root.go("proc");
        root.say(Translation.tr("%1 is running now").arg(c.split(/\s+/)[0].split("/").pop()));
    }
    function openNetworks(): void {
        Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "sidebarRight", "open"]);
    }

    // ── Power profiles ──────────────────────────────────────────────────

    readonly property string profile: MonitorData.tick?.profile ?? "bal"
    /// [{id, name, icon, seconds}]: how long the battery lasts in each, from what each one was
    /// recorded drawing here; null until it has been used on battery for a while.
    readonly property var profiles: {
        const draw = MonitorData.history["1h"]?.draw ?? {};
        const left = id => MonitorDevices.batteryMode !== "battery" ? null : id === root.profile ? MonitorDevices.batteryLeft : draw[id] ? MonitorDevices.secondsLeft(draw[id]) : null;
        return [{ id: "eco", name: Translation.tr("Saver"), icon: "energy_savings_leaf" }, { id: "bal", name: Translation.tr("Balanced"), icon: "balance" }, { id: "perf", name: Translation.tr("Performance"), icon: "bolt" }].map(p => Object.assign(p, { seconds: left(p.id) }));
    }
    function setProfile(id: string): void {
        Quickshell.execDetached(["powerprofilesctl", "set", { eco: "power-saver", bal: "balanced", perf: "performance" }[id]]);
    }

    // ── Settings ────────────────────────────────────────────────────────

    readonly property alias settings: settings
    FileView {
        id: file
        path: `${Directories.appsState}/monitor.json`
        printErrors: false
        atomicWrites: true
        blockLoading: true
        onAdapterUpdated: if (!MonitorData.fixture.length) writeAdapter()
        JsonAdapter {
            id: settings
            property int interval: 1000
            property bool fahrenheit: false
            property bool alert: true
            property bool confirm: true
            property bool rail: true
            property bool tree: false
            property list<string> recent: []
        }
    }
    Binding {
        target: MonitorData
        property: "interval"
        value: settings.interval
    }
    Binding {
        target: MonitorProcesses
        property: "tree"
        value: settings.tree
    }
    Binding {
        target: MonitorFormat
        property: "fahrenheit"
        value: settings.fahrenheit
    }
}
