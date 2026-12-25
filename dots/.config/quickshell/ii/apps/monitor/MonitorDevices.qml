pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Services.UPower
import qs.modules.common
import qs.services

/**
 * The parts of the machine as the app shows them.
 *
 * A part is a plain object that only changes when the hardware does:
 *   { kind, id, key, label, name, about, art, icon, ... } — label is the short word for a block,
 *   name the big one of its card, about the line below it, art a drawing of MonitorArt.
 * What moves every second is asked with the functions below (state, value, facts...), which read
 * the last tick, so a binding on them follows it.
 */
Singleton {
    id: root

    readonly property var machine: MonitorData.machine
    readonly property var kinds: ["cpu", "mem", "gpu", "npu", "disk", "net", "bat"]
    readonly property bool virtual: root.machine?.kind === "vm"
    readonly property bool desktop: root.machine?.kind === "desktop" || root.machine?.kind === "server"

    readonly property var parts: ({ cpu: root.cpus, mem: root.memories, gpu: root.gpus, npu: root.npus, disk: root.disks, net: root.nets, bat: root.bats })
    function list(kind: string): var {
        return root.parts[kind] ?? [];
    }

    function _plural(n: int, one: string, many: string): string {
        return (n === 1 ? one : many).arg(n);
    }
    function _numbered(items: var): var {
        const total = {}, seen = {};
        for (const x of items)
            total[x.label] = (total[x.label] ?? 0) + 1;
        for (const x of items)
            if (total[x.label] > 1) {
                seen[x.label] = (seen[x.label] ?? 0) + 1;
                x.label += " " + seen[x.label];
            }
        return items;
    }
    // A fixture carries the prototype's own words, so a picture of a page can be laid over it.
    function _part(kind: string, raw: var, o: var): var {
        return Object.assign({ kind: kind, id: raw.id ?? kind, key: raw.id ?? kind }, o, MonitorData.fixture.length ? raw.shown ?? {} : {});
    }

    // ── Processor ───────────────────────────────────────────────────────

    function _cpuName(model: string): string {
        return model.replace(/\((R|TM|r|tm)\)/g, "").replace(/^\d+th Gen /, "").replace(/^(AMD|Intel) /, "").replace(/ (CPU|Processor)\b.*$/, "").replace(/ \d+-Core.*$/, "").replace(/ with .*$/, "").replace(/ w\/.*$/, "").replace(/ @.*$/, "").replace(/\s+/g, " ").trim();
    }
    readonly property var cpus: {
        const l = root.machine?.cpu ?? [];
        return l.map((c, i) => {
            const cores = root._plural(c.cores, Translation.tr("%1 core"), Translation.tr("%1 cores"));
            const kinds = c.groups.length === 2 ? " " + Translation.tr("of two kinds") : c.groups.length > 2 ? " " + Translation.tr("of three kinds") : "";
            const top = c.maxMhz ? ", " + Translation.tr("up to %1").arg(MonitorFormat.hertz(c.maxMhz)) : "";
            const threads = Translation.tr("%1 threads").arg(c.threads);
            return root._part("cpu", c, {
                label: l.length > 1 ? Translation.tr("CPU %1").arg(i + 1) : Translation.tr("CPU"),
                key: l.length > 1 ? c.id : "cpu",
                index: i, icon: "memory", art: c.threads > 64 ? "cpuw" : "cpu",
                name: root.virtual ? Translation.tr("%1 vCPUs").arg(c.threads) : root._cpuName(c.model),
                about: root.virtual ? Translation.tr("Processor lent by the real computer") : l.length > 1 ? `${Translation.tr("Socket %1").arg(i + 1)}, ${cores}, ${threads}` : `${cores}${kinds}, ${threads}${top}`,
                threads: c.threads, cores: c.cores, cpus: c.cpus, maxMhz: c.maxMhz,
                groups: c.groups.map(g => ({ kind: g.kind, name: ({ performance: Translation.tr("Performance"), efficiency: Translation.tr("Efficiency"), lowpower: Translation.tr("Low power"), compact: Translation.tr("Compact") })[g.kind] ?? g.kind, cpus: g.cpus }))
            });
        });
    }

    // ── Memory ──────────────────────────────────────────────────────────

    readonly property var memories: {
        const m = root.machine?.mem;
        if (!m)
            return [];
        const mods = m.modules, first = mods[0];
        const total = mods.length ? mods.reduce((a, b) => a + b.size, 0) : Math.round(m.total / 1073741824 + 0.4) * 1073741824;
        const soldered = mods.some(x => /row of chips|bga|die/i.test(x.form)) || /LPDDR/i.test(first?.type ?? "");
        const channels = ["", Translation.tr("a single module"), Translation.tr("in dual channel"), Translation.tr("three modules"), Translation.tr("four modules")];
        const speed = first?.mts ? `${first.mts} MT/s` : "";
        const about = root.virtual ? Translation.tr("Reserved by the virtual machine") : soldered ? [speed, Translation.tr("soldered to the board")].filter(x => x).join(", ") : mods.length === 2 ? [speed, channels[2]].filter(x => x).join(" ") : [speed, channels[mods.length] ?? root._plural(mods.length, "%1", Translation.tr("%1 modules"))].filter(x => x).join(", ");
        return [root._part("mem", m, {
            id: "mem", key: "mem", label: Translation.tr("RAM"), icon: "memory_alt",
            art: soldered ? "rams" : mods.length > 2 ? "ram8" : mods.length === 1 ? "ram1" : "ram2",
            name: MonitorFormat.gib(total) + (first?.type ? " " + first.type : ""),
            about: about, soldered: soldered, slots: m.slots, filled: mods.length, total: m.total, swap: m.swap, modules: mods
        })];
    }

    // ── Graphics and NPU ────────────────────────────────────────────────

    function _gpuName(name: string): string {
        return name.replace(/^(NVIDIA|AMD|Advanced Micro Devices.*?\]) ?/, "").replace(/ ?\d+ ?GB\b/, "").replace(/ Laptop GPU$/, "").replace(/ \/ .*$/, "").replace(/^.*(UHD Graphics|Iris Xe)/, "$1").trim();
    }
    readonly property var gpus: {
        const l = root.machine?.gpu ?? [];
        return root._numbered(l.map(g => {
            const name = root._gpuName(g.name);
            const vram = root._vram[g.id] ?? 0;
            const driver = Translation.tr("driver %1").arg(g.driver);
            return root._part("gpu", g, {
                label: name.replace(/^(GeForce|Radeon|Intel) (?=.*\d)/, ""), name: name,
                icon: g.integrated ? "memory" : "view_in_ar", integrated: g.integrated,
                art: g.integrated ? "igpu" : root.desktop && vram >= 12e9 ? "gpu3" : "gpu2",
                about: g.integrated ? `${Translation.tr("Built into the processor")}, ${driver}` : [vram ? MonitorFormat.gib(vram) : "", Translation.tr("dedicated"), driver].filter(x => x).join(", "),
                driver: g.driver, vendor: g.vendor, maxMhz: g.maxMhz,
                link: g.linkWidth ? `PCIe ${g.linkGen}.0 ×${g.linkWidth}` : ""
            });
        }));
    }
    // Total video memory: only known once the card has been read, and it does not change.
    property var _vram: ({})
    readonly property string _vramNow: (MonitorData.tick?.gpu ?? []).filter(g => g.vramTotal).map(g => `${g.id}=${g.vramTotal}`).join()
    on_VramNowChanged: {
        if (!root._vramNow.length)
            return;
        const v = Object.assign({}, root._vram);
        for (const x of root._vramNow.split(","))
            v[x.split("=")[0]] = Number(x.split("=")[1]);
        if (JSON.stringify(v) !== JSON.stringify(root._vram))
            root._vram = v;
    }

    readonly property var npus: (root.machine?.npu ?? []).map(n => root._part("npu", n, {
        label: "NPU", icon: "neurology", art: "npu", name: n.name, about: Translation.tr("driver %1").arg(n.driver), driver: n.driver, maxMhz: n.maxMhz
    }))

    // ── Disks ───────────────────────────────────────────────────────────

    function _volumeName(v: var): string {
        if (v.mount === "/")
            return Translation.tr("System");
        if (v.mount === "/home")
            return Translation.tr("Personal");
        if (v.label)
            return v.label;
        const base = v.mount.split("/").pop();
        // An automatic folder named after the file system's number says nothing.
        return /^[0-9A-Fa-f-]{8,}$/.test(base) ? Translation.tr("Data") : base[0].toUpperCase() + base.slice(1);
    }
    readonly property var disks: {
        const words = {
            nvme: ["SSD", "ssd", "hard_drive", "NVMe"], ssd: ["SSD", "sata", "hard_drive", "SATA"], hdd: [Translation.tr("HDD"), "hdd", "album", ""],
            usb: [Translation.tr("USB stick"), "usb", "usb", ""], sd: [Translation.tr("SD card"), "sd", "sd_card", ""], virtual: [Translation.tr("Virtual disk"), "ssd", "hard_drive", ""]
        };
        return root._numbered((root.machine?.disk ?? []).map(d => {
            const w = words[d.kind] ?? words.ssd, s = d.smart;
            const health = s.known && s.life !== null ? Translation.tr("%1% health").arg(Math.round(s.life)) : "";
            const place = d.kind === "virtual" ? d.model : d.usb ? (d.kind === "usb" ? Translation.tr("Connected by USB") : Translation.tr("External, by USB")) : d.kind === "sd" ? Translation.tr("In the card reader") : Translation.tr("Internal");
            return root._part("disk", d, {
                label: w[0], art: w[1], icon: w[2], name: [MonitorFormat.capacity(d.size), w[3]].filter(x => x).join(" "),
                about: s.failing ? Translation.tr("It is failing. Copy the files and replace the disk.") : [place, d.rpm ? Translation.tr("%1 rpm").arg(d.rpm) : "", health].filter(x => x).join(", "),
                model: d.model, size: d.size, removable: d.removable, usb: d.usb, failing: s.failing, badSectors: s.badSectors, life: s.life, hours: s.hours,
                volumes: d.volumes.map(v => ({ name: v.shown ?? root._volumeName(v), mount: v.mount, fs: v.fs, total: v.total, free: v.free, used: v.total > 0 ? Math.round((1 - v.free / v.total) * 100) : 0 }))
            });
        }));
    }
    /// Every volume once, as {name, mount, used, free, total, disk}.
    readonly property var volumes: {
        const seen = {}, out = [];
        for (const d of root.disks)
            for (const v of d.volumes)
                if (!seen[v.mount]) {
                    seen[v.mount] = true;
                    out.push(Object.assign({ disk: d.id }, v));
                }
        return out;
    }

    // ── Network ─────────────────────────────────────────────────────────

    readonly property var nets: {
        const words = { wifi: ["Wi-Fi", "wifi", "wifi"], cable: [Translation.tr("Cable"), "eth", "settings_ethernet"], mobile: [Translation.tr("Mobile"), "wifi", "cell_tower"], vpn: ["VPN", "vpn", "vpn_lock"] };
        return root._numbered((root.machine?.net ?? []).map(n => {
            const w = words[n.kind] ?? words.cable;
            const vendor = n.vendor.replace(/,? (Inc\.?|Corporation|Corp\.?|Co\.,? Ltd\.?|Semiconductor.*|Technology.*)/g, "").trim();
            const model = n.model.replace(/ (Chipset Family|Network Adapter|Ethernet Controller|Wireless Network Adapter).*$/, "").trim();
            return root._part("net", n, {
                label: n.virtual ? Translation.tr("Network") : w[0], art: w[1], icon: w[2],
                name: n.kind === "vpn" ? (n.id.startsWith("tailscale") ? "Tailscale" : n.id) : n.virtual ? Translation.tr("Virtual card") : model || w[0],
                about: n.kind === "vpn" ? Translation.tr("Tunnel over another connection") : [vendor, n.driver ? Translation.tr("driver %1").arg(n.driver) : "", n.usb ? Translation.tr("by USB") : ""].filter(x => x).join(", "),
                type: n.kind
            });
        }));
    }

    // ── Batteries and accessories ───────────────────────────────────────

    // Only what the system does not already count as its own power: mice, headsets, phones.
    readonly property var _accessories: {
        if (MonitorData.fixture.length)
            return root.machine?.accessories ?? [];
        const T = UPowerDeviceType;
        const words = new Map([[T.Mouse, [Translation.tr("Mouse"), "mouse", "mouse"]], [T.Keyboard, [Translation.tr("Keyboard"), "", "keyboard"]], [T.Headset, [Translation.tr("Headset"), "fone", "headset_mic"]], [T.Headphones, [Translation.tr("Headphones"), "fone", "headphones"]], [T.Speakers, [Translation.tr("Speaker"), "", "speaker"]], [T.GamingInput, [Translation.tr("Controller"), "", "sports_esports"]], [T.Phone, [Translation.tr("Phone"), "", "smartphone"]], [T.Tablet, [Translation.tr("Tablet"), "", "tablet"]], [T.Pen, [Translation.tr("Pen"), "", "stylus"]], [T.Touchpad, [Translation.tr("Touchpad"), "", "touchpad_mouse"]], [T.Wearable, [Translation.tr("Watch"), "", "watch"]], [T.BluetoothGeneric, [Translation.tr("Accessory"), "", "bluetooth"]]]);
        return UPower.devices.values.filter(d => d.ready && !d.isLaptopBattery && !d.powerSupply && words.has(d.type)).map(d => {
            const w = words.get(d.type), bt = /bluez|_dev_/.test(d.nativePath);
            return { id: d.nativePath, label: w[0], art: w[1], icon: w[2], name: d.model || w[0], percent: Math.round(d.percentage * (d.percentage <= 1 ? 100 : 1)), link: bt ? "Bluetooth" : Translation.tr("USB receiver") };
        });
    }
    /// What the backend recorded of an accessory (MonitorData.accessories), or null.
    function record(d: var): var {
        if (!d?.accessory)
            return null;
        const id = String(d.id).toUpperCase();
        return MonitorData.accessories.find(a => d.id === a.id || id.endsWith("DEV_" + a.id.replace(/:/g, "_"))) ?? null;
    }
    readonly property var batteries: root.bats.filter(b => !b.accessory)
    readonly property var bats: {
        const own = root._numbered((root.machine?.bat ?? []).map((b, i) => root._part("bat", b, {
            label: Translation.tr("Battery"), icon: "battery_5_bar", art: i ? "batx" : "bat", accessory: false,
            name: Translation.tr("%1 Wh").arg(MonitorFormat.f0(b.energyDesign ?? b.energyFull ?? 0)),
            about: b.energyFull ? Translation.tr("Holds up to %1 Wh today").arg(MonitorFormat.f0(b.energyFull)) : b.model,
            health: b.energyDesign && b.energyFull ? Math.min(100, Math.round(b.energyFull / b.energyDesign * 100)) : null, cycles: b.cycles, limit: b.limit ?? 100
        })));
        return own.concat(root._accessories.map(a => Object.assign({ kind: "bat", key: a.id, accessory: true, about: Translation.tr("Measured by the device itself") }, a)));
    }

    // ── Readings ────────────────────────────────────────────────────────

    /// The device's entry in the last tick, or null.
    function now(d: var): var {
        const t = MonitorData.tick;
        if (!t || !d)
            return null;
        if (d.kind === "cpu")
            return t.cpu[d.index] ?? null;
        if (d.kind === "mem")
            return t.mem;
        return (t[d.kind] ?? []).find(x => x.id === d.id) ?? null;
    }
    /// ok | loading | sleep | noread | off | nocable | fail
    function state(d: var): string {
        const r = root.now(d);
        if (!d || d.kind === "mem" || d.accessory)
            return "ok";
        if (d.kind === "disk" && d.failing)
            return "fail";
        if (d.kind === "net" && r)
            return r.state !== "up" ? r.state : MonitorData.ready ? "ok" : "loading";
        if ((d.kind === "gpu" || d.kind === "npu") && r)
            return r.state === "reading" ? "loading" : r.state;
        return MonitorData.ready || d.kind === "bat" ? "ok" : "loading";
    }
    /// The state in a word, for a block; empty while there is a number to show instead.
    function stateWord(d: var): string {
        return ({ sleep: Translation.tr("Sleeping"), noread: Translation.tr("No reading"), off: Translation.tr("Disconnected"), nocable: Translation.tr("No cable"), fail: Translation.tr("Failing") })[root.state(d)] ?? "";
    }
    /// The one number of a part: percent for most, bytes per second for a network card.
    function value(d: var): var {
        const r = root.now(d);
        if (!d)
            return null;
        if (d.accessory)
            return d.percent;
        if (d.kind === "disk")
            return d.volumes.length ? Math.max(...d.volumes.map(v => v.used)) : null;
        if (!r)
            return null;
        if (d.kind === "mem")
            return r.used / d.total * 100;
        return d.kind === "net" ? r.rx + r.tx : d.kind === "bat" ? r.percent : r.usage;
    }
    /// {n, u} of value(), ready for a big number.
    function valueParts(d: var): var {
        const v = root.value(d);
        return d?.kind === "net" ? MonitorFormat.parts("net", v) : { n: v === null || v === undefined ? MonitorFormat.dash : MonitorFormat.f0(v), u: v === null || v === undefined ? "" : "%" };
    }

    /// Programs using a part most, as [{pid, value, text}].
    function top(d: var, count: int): var {
        const t = MonitorData.tick;
        if (!t || !d)
            return [];
        const m = d.kind;
        let l = m === "cpu" ? (root.cpus.length > 1 ? t.top.socket?.[d.index] ?? [] : t.top.cpu) : m === "mem" ? t.top.mem : m === "disk" ? t.top.disk : m === "bat" ? root._energy : root.now(d)?.top ?? [];
        if (!MonitorData.ready && m !== "mem")
            l = [];
        return l.map(x => ({ pid: x[0], value: x[1], text: m === "npu" && x[1] < 1048576 ? "" : MonitorFormat.text(m === "bat" ? "cpu" : m === "npu" ? "mem" : m, x[1]) })).filter(x => x.text !== MonitorFormat.dash).slice(0, count);
    }
    // Share of the work, which is what a program costs a battery: there is no meter per program.
    readonly property var _energy: {
        const t = MonitorData.tick, sum = {};
        if (!t)
            return [];
        for (const x of t.top.cpu)
            sum[x[0]] = (sum[x[0]] ?? 0) + x[1] * 0.55;
        for (const g of t.gpu)
            for (const x of g.top)
                sum[x[0]] = (sum[x[0]] ?? 0) + x[1] * 0.35;
        const total = Object.values(sum).reduce((a, b) => a + b, 0) || 1;
        return Object.entries(sum).map(x => [Number(x[0]), x[1] / total * 100]).sort((a, b) => b[1] - a[1]);
    }

    /// Up to five {label, value} for the card of a part.
    function facts(d: var): var {
        const F = MonitorFormat, r = root.now(d), st = root.state(d), t = MonitorData.tick;
        if (!d)
            return [];
        const f = (label, value) => ({ label: label, value: value });
        const spent = ms => ms ? F.duration(ms / 1000) : F.dash;
        if (st === "sleep")
            return [f(Translation.tr("Awake for"), spent(r.activeMs)), f(Translation.tr("Asleep for"), spent(r.suspendedMs)), f(Translation.tr("Consumption"), "0 W")].concat(d.link ? [f(Translation.tr("Connection"), d.link)] : []);
        if (st === "noread")
            return (r.temp !== null && r.temp !== undefined ? [f(Translation.tr("Temperature"), F.temperature(r.temp))] : d.kind === "npu" ? [f(Translation.tr("State"), Translation.tr("On"))] : []).concat([f(Translation.tr("Driver"), d.driver)], d.link ? [f(Translation.tr("Connection"), d.link)] : [], d.maxMhz ? [f(Translation.tr("Frequency"), Translation.tr("up to %1").arg(F.hertz(d.maxMhz)))] : []);
        if (st === "off" || st === "nocable")
            return [f(Translation.tr("State"), root.stateWord(d)), f(Translation.tr("Today"), r && r.totalRx + r.totalTx > 0 ? F.size(r.totalRx + r.totalTx) : Translation.tr("nothing yet")), f(Translation.tr("Local IP"), F.dash)];
        switch (d.kind) {
        case "cpu":
            return (root.virtual ? [] : [f(Translation.tr("Temperature"), F.temperature(r?.temp))]).concat([f(Translation.tr("Frequency"), F.hertz(r?.mhz)), f(Translation.tr("Processes"), F.f0(t?.count ?? 0)), f(Translation.tr("Up for"), F.duration(t?.uptime))]);
        case "mem":
            return [f(Translation.tr("Available"), F.text("mem", r?.available)), f(Translation.tr("Cached"), F.text("mem", r?.cache)), f("Swap", d.swap ? Translation.tr("%1 of %2").arg(F.f1((r?.swapUsed ?? 0) / 1073741824)).arg(F.gib(d.swap)) : Translation.tr("None"))].concat(d.soldered ? [f(Translation.tr("Expansion"), Translation.tr("Soldered"))] : root.virtual ? [f(Translation.tr("Type"), Translation.tr("Virtual"))] : d.slots ? [f(Translation.tr("Memory modules"), Translation.tr("%1 of %2").arg(d.filled).arg(d.slots))] : []);
        case "gpu": {
            const temp = f(Translation.tr("Temperature"), F.temperature(r?.temp ?? (d.integrated ? t?.cpu[0]?.temp : null))), power = f(Translation.tr("Consumption"), F.watts(r?.power)), clock = f(Translation.tr("Frequency"), F.hertz(r?.mhz));
            if (d.integrated)
                return (r?.power !== null && r?.power !== undefined ? [power] : []).concat([clock, f(Translation.tr("Memory"), Translation.tr("from RAM")), temp]);
            const fan = r?.fanRpm ? Math.round(r.fanRpm) + " rpm" : r?.fanPct !== null && r?.fanPct !== undefined ? F.f0(r.fanPct) + "%" : "";
            return [temp, power, clock].concat(fan ? [f(Translation.tr("Fan"), fan)] : d.link ? [f(Translation.tr("Connection"), d.link)] : []);
        }
        case "npu":
            return [f(Translation.tr("Frequency"), F.hertz(r?.mhz)), f(Translation.tr("Memory"), F.text("mem", r?.memory) === F.dash ? "0 MB" : F.text("mem", r?.memory)), f(Translation.tr("On for"), spent(r?.activeMs)), f(Translation.tr("Saving power"), spent(r?.suspendedMs))];
        case "disk": {
            const day = MonitorData.history["1h"]?.today?.[d.id];
            const first = r?.temp !== null && r?.temp !== undefined ? f(Translation.tr("Temperature"), F.temperature(r.temp)) : f(Translation.tr("Connection"), d.usb ? "USB" : root.virtual ? Translation.tr("Virtual") : "SATA");
            const second = d.failing && d.badSectors ? f(Translation.tr("Bad sectors"), F.f0(d.badSectors)) : f(Translation.tr("Active time"), F.percent(r?.busy));
            return [first, second, f(Translation.tr("Response"), r?.latency === null || r?.latency === undefined ? F.dash : (r.latency < 10 ? F.f1(r.latency) : F.f0(r.latency)) + " ms"), f(Translation.tr("Read today"), day ? F.size(day[0]) : F.dash)].concat(d.failing ? [] : [f(Translation.tr("Written today"), day ? F.size(day[1]) : F.dash)]);
        }
        case "net": {
            const s = r?.signal, words = [Translation.tr("Excellent"), Translation.tr("Good"), Translation.tr("Fair"), Translation.tr("Weak")];
            const first = d.type === "wifi" ? f(Translation.tr("Signal"), s === null || s === undefined ? F.dash : words[s >= -55 ? 0 : s >= -67 ? 1 : s >= -75 ? 2 : 3]) : d.type === "vpn" ? f(Translation.tr("Tunnel"), Translation.tr("Tunnel open")) : f(Translation.tr("Cable"), Translation.tr("Connected"));
            const l = [first];
            if (d.type !== "vpn")
                l.push(f(Translation.tr("Latency"), r?.latency === null || r?.latency === undefined ? F.dash : F.f0(Math.max(1, r.latency)) + " ms"), f(Translation.tr("Speed"), F.bitrate(r?.speed)));
            else
                l.push(f(Translation.tr("Received"), F.size(r?.totalRx)), f(Translation.tr("Sent"), F.size(r?.totalTx)));
            l.push(f(d.type === "vpn" ? Translation.tr("IP in the tunnel") : Translation.tr("Local IP"), r?.ip || F.dash));
            return l;
        }
        case "bat":
            if (d.accessory) {
                const seen = root.record(d), charge = seen?.cycles[seen.cycles.length - 1];
                if (!charge)
                    return [f(Translation.tr("Charge"), d.percent + "%"), f(Translation.tr("Connected by"), d.link)];
                return (seen.icon.startsWith("audio-") ? [f(Translation.tr("Time playing"), F.duration(charge.played))] : []).concat([f(Translation.tr("Turned on"), F.duration(charge.connected)), f(Translation.tr("Spent"), Math.max(0, charge.from - d.percent) + "%"), f(Translation.tr("A full charge"), seen.life ? F.duration(seen.life) : Translation.tr("Measuring"))]);
            }
            return (r?.temp !== null && r?.temp !== undefined ? [f(Translation.tr("Temperature"), F.temperature(r.temp))] : []).concat([f(r?.status === "Charging" ? Translation.tr("Charger") : Translation.tr("Consumption"), F.watts(r?.power)), f(Translation.tr("Health"), d.health === null ? F.dash : d.health + "%"), f(Translation.tr("Cycles"), d.cycles ? F.f0(d.cycles) : F.dash)]);
        }
        return [];
    }

    /// Why there is no chart: {icon, title, text, shape} for the states that have a panel instead.
    function notice(d: var): var {
        switch (root.state(d)) {
        case "sleep":
            return { icon: "bedtime", shape: "cookie9", title: Translation.tr("Sleeping"), text: Translation.tr("It wakes up when an app asks and goes back to sleep afterwards. The monitor does not wake it just to measure.") };
        case "noread":
            return { icon: "visibility_off", shape: "flower", title: Translation.tr("The driver does not show the usage"), text: d.driver === "nouveau" ? Translation.tr("nouveau only reports the temperature. With NVIDIA's driver, the charts show up here.") : Translation.tr("This version of the %1 driver does not say how busy it is. When it does, the chart shows up here.").arg(d.driver) };
        case "off":
            return { icon: "wifi_off", shape: "cookie7", title: Translation.tr("No connection"), text: Translation.tr("The chart comes back by itself when a network connects."), networks: true };
        case "nocable":
            return { icon: "cable", shape: "clover", title: Translation.tr("No cable"), text: Translation.tr("The port is ready. Plug a cable in and the chart starts.") };
        }
        return null;
    }
    /// How loaded a percentage is, in a word.
    function word(percent: var): string {
        return percent === null || percent === undefined ? Translation.tr("Measuring") : percent < 25 ? Translation.tr("Light load") : percent < 70 ? Translation.tr("Steady load") : percent < 90 ? Translation.tr("Heavy load") : Translation.tr("At the limit");
    }

    // ── The machine at a glance ─────────────────────────────────────────

    /// The card that is working the most: what the rail and the overview show.
    readonly property var busiestGpu: {
        let best = null;
        for (const g of root.gpus) {
            const v = root.value(g);
            if (v !== null && v !== undefined && (!best || v > best.value))
                best = { part: g, value: v };
        }
        return best;
    }
    readonly property bool connected: (MonitorData.tick?.net ?? []).some(n => n.state === "up")

    // Power of the whole machine. All batteries together.
    readonly property real batteryPercent: {
        const b = MonitorData.tick?.bat ?? [];
        const full = b.reduce((a, x) => a + (x.energyFull ?? 0), 0);
        return !b.length ? 0 : full > 0 ? Math.min(100, b.reduce((a, x) => a + (x.energyNow ?? 0), 0) / full * 100) : b.reduce((a, x) => a + x.percent, 0) / b.length;
    }
    /// battery | charging | held (plugged in, not charging)
    readonly property string batteryMode: {
        const b = MonitorData.tick?.bat ?? [];
        if (b.some(x => x.status === "Charging" && !x.held))
            return "charging";
        return MonitorData.tick?.ac ? "held" : "battery";
    }
    readonly property int chargeLimit: root.batteries.length ? Math.min(...root.batteries.map(b => b.limit)) : 100
    // Averaged: the draw of one second would make the time left jump by hours.
    property real drawWatts: 0
    property string _drawMode: ""
    Connections {
        target: MonitorData
        function onBeatChanged() {
            const w = (MonitorData.tick?.bat ?? []).reduce((a, x) => a + (x.power ?? 0), 0);
            if (root._drawMode !== root.batteryMode || root.drawWatts <= 0) {
                root._drawMode = root.batteryMode;
                root.drawWatts = w;
            } else
                root.drawWatts = root.drawWatts * 0.95 + w * 0.05;
        }
    }
    /// Seconds until empty, or until the charge limit while charging; null when it does not apply.
    readonly property var batteryLeft: root.secondsLeft(root.drawWatts)
    function secondsLeft(watts: real): var {
        const b = MonitorData.tick?.bat ?? [];
        if (!b.length || !(watts > 0.3) || root.batteryMode === "held")
            return null;
        const now = b.reduce((a, x) => a + (x.energyNow ?? 0), 0), full = b.reduce((a, x) => a + (x.energyFull ?? 0), 0);
        const wh = root.batteryMode === "charging" ? full * root.chargeLimit / 100 - now : now;
        return wh > 0 ? wh / watts * 3600 : null;
    }
    /// 24 hours of today: {hour, value (percent or null), when: past | now | next}. The past was
    /// recorded, the rest is what the present draw leads to.
    function batteryHours(d: var): var {
        const now = MonitorData.fixture.length && root.machine.clock ? new Date(root.machine.clock * 1000) : new Date();
        const h0 = now.getHours(), seen = MonitorData.history["1h"]?.battery ?? [], out = [];
        const pct = d?.accessory ? d.percent : root.batteryPercent, left = root.batteryLeft, own = root.record(d);
        for (let h = 0; h < 24; h++) {
            let v = null;
            if (h < h0)
                v = (d?.accessory ? own?.hours[h] : seen[h]) ?? null;
            else if (h === h0)
                v = pct;
            else {
                const ahead = (h - h0 - now.getMinutes() / 60) * 3600;
                if (d?.accessory)
                    v = own?.left ? Math.max(0, pct * (1 - ahead / own.left)) : null;
                else if (root.batteryMode === "held")
                    v = pct;
                else if (left)
                    v = root.batteryMode === "charging" ? Math.min(root.chargeLimit, pct + (root.chargeLimit - pct) * ahead / left) : Math.max(0, pct * (1 - ahead / left));
            }
            out.push({ hour: h, value: v, when: h < h0 ? "past" : h === h0 ? "now" : "next" });
        }
        return out;
    }
    /// The battery page's headline: {title, text}.
    function batteryWords(d: var): var {
        const F = MonitorFormat;
        if (d?.accessory) {
            const seen = root.record(d);
            return { title: d.percent < 20 ? Translation.tr("Low charge") : seen?.playing ? Translation.tr("Playing now") : Translation.tr("In use"), text: seen?.left ? Translation.tr("About %1 left at this pace").arg(F.duration(seen.left)) : Translation.tr("Measured by the device itself") };
        }
        if (root.batteryMode === "held")
            return root.chargeLimit < 100 ? { title: Translation.tr("Stopped at %1%").arg(Math.round(root.batteryPercent)), text: Translation.tr("The charge limit makes the battery last more years") } : { title: root.batteryPercent >= 99 ? Translation.tr("Battery full") : Translation.tr("Plugged in"), text: Translation.tr("The computer is running on the charger") };
        const left = root.batteryLeft;
        if (!left)
            return { title: Translation.tr("Measuring"), text: Translation.tr("The time left takes a few seconds") };
        const at = F.clock(new Date((MonitorData.fixture.length && root.machine.clock ? root.machine.clock * 1000 : Date.now()) + left * 1000));
        return { title: F.duration(left), text: root.batteryMode === "charging" ? Translation.tr("Full at around %1").arg(at) : root.batteries.length > 1 ? Translation.tr("Adding both up, until %1").arg(at) : Translation.tr("Runs out at around %1").arg(at) };
    }
    /// Traffic of the last seven days, today last: [{day, bytes, today}].
    function week(d: var): var {
        const v = MonitorData.history["1h"]?.week?.[d?.id] ?? null, out = [];
        for (let i = 6; i >= 0; i--) {
            out.push({ day: root.dayName(i), bytes: v?.[6 - i] || null, today: i === 0 });
        }
        return out;
    }
    readonly property var _now: MonitorData.fixture.length && root.machine?.clock ? new Date(root.machine.clock * 1000) : null
    /// "Today", or the short name of the day that many days ago.
    function dayName(ago: int): string {
        if (ago === 0)
            return Translation.tr("Today");
        const now = root._now ?? new Date();
        const w = MonitorFormat.locale.dayName(new Date(now.getFullYear(), now.getMonth(), now.getDate() - ago).getDay(), Locale.ShortFormat).replace(".", "");
        return w[0].toUpperCase() + w.slice(1, 3);
    }
    /// "Dec 22, 14:10"
    function date(seconds: real): string {
        const t = new Date(seconds * 1000);
        return `${t.toLocaleDateString(MonitorFormat.locale, Translation.tr("MMM d")).replace(".", "")}, ${MonitorFormat.clock(t)}`;
    }
    /// The line under an accessory's name: when it was last charged, as far as anyone saw.
    function chargedText(d: var): string {
        const seen = root.record(d), n = seen?.cycles.length ?? 0;
        return !n ? d?.about ?? "" : n > 1 ? Translation.tr("Last charged on %1").arg(root.date(seen.cycles[n - 1].since)) : Translation.tr("Followed since %1").arg(root.date(seen.since));
    }
}
