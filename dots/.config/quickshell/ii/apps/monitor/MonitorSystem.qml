pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services
import "MonitorShapes.js" as Shapes

/**
 * What is read once, or when its page opens: the system's own data, its services, what starts with
 * it and who is logged in. Services and startup go through scripts/startup/ii-startup.py, the same
 * helper as the Settings page, so both agree and both ask for the password the same way.
 */
Singleton {
    id: root

    readonly property string _startup: `${Directories.scriptPath}/startup/ii-startup.py`
    readonly property bool fake: MonitorData.fixture.length > 0
    readonly property string page: MonitorStore.page
    readonly property string tab: MonitorStore.tab

    // ── The system, for the hardware page ───────────────────────────────

    /// "2.318 (rpm)", empty until counted.
    property string packages: root.fake ? MonitorData.machine?.packages ?? "" : ""
    property string compositor: ""
    readonly property var screens: Quickshell.screens
    readonly property int ageDays: {
        const born = MonitorData.machine?.installed;
        const now = root.fake ? (MonitorData.machine?.clock ?? 0) * 1000 : Date.now();
        return born ? Math.floor((now / 1000 - born) / 86400) : -1;
    }
    readonly property string bornText: MonitorData.machine?.installed ? MonitorFormat.locale.toString(new Date(MonitorData.machine.installed * 1000), "d MMM yyyy").replace(".", "") : ""
    readonly property string terminal: {
        if (root.fake)
            return MonitorData.machine?.terminal ?? "";
        const shell = String(Quickshell.env("SHELL") ?? "").split("/").pop(), term = String(Config.options?.apps?.terminal ?? "").trim().split(/\s+/)[0].split("/").pop();
        return term && shell ? Translation.tr("%1, with %2").arg(term).arg(shell) : term || shell;
    }
    /// Six {label, value} of the system card.
    readonly property var facts: {
        const m = MonitorData.machine;
        if (!m)
            return [];
        const f = (l, v) => ({ label: l, value: v || MonitorFormat.dash });
        return [f(Translation.tr("Kernel"), m.os.kernel), f(Translation.tr("Compositor"), root.compositor), f(Translation.tr("Packages"), root.packages), f(Translation.tr("Terminal"), root.terminal), f(Translation.tr("Motherboard"), m.board.product && m.kind === "notebook" ? m.board.product : m.board.name), f("BIOS", m.board.bios)];
    }
    /// {title, about, laptop (bool), count} of the screens, or null.
    readonly property var display: {
        if (root.fake)
            return MonitorData.machine?.display ?? null;
        const l = root.screens;
        if (!l.length)
            return null;
        const px = s => `${Math.round(s.width * s.devicePixelRatio)} × ${Math.round(s.height * s.devicePixelRatio)}`;
        const own = l.find(s => /^(eDP|LVDS|DSI)/.test(s.name));
        return { laptop: MonitorDevices.batteries.length > 0 && !!own, count: l.length, title: l.length > 1 ? Translation.tr("%1 screens").arg(l.length) : px(l[0]), about: l.length > 1 ? l.slice(0, 2).map(px).join(Translation.tr(" and ")) : l[0].model || l[0].name };
    }
    function summary(): string {
        const m = MonitorData.machine, D = MonitorDevices;
        return [m.host, m.os.name, `Kernel ${m.os.kernel}`, "ii-p3drovfx", ...D.cpus.map(x => x.name), ...D.gpus.map(x => x.name), ...D.memories.map(x => x.name), Translation.tr("Up for %1").arg(MonitorFormat.duration(MonitorData.tick?.uptime))].concat(root.ageDays >= 0 ? [Translation.tr("Installed %1 days ago").arg(root.ageDays)] : []).join("\n");
    }
    function copySummary(): void {
        Quickshell.clipboardText = root.summary();
        MonitorStore.say(Translation.tr("Summary copied"));
    }

    Process {
        running: root.page === "hw" && !root.fake && root.packages.length === 0
        command: ["sh", "-c", "if command -v rpm >/dev/null && [ -e /usr/lib/sysimage/rpm -o -e /var/lib/rpm ]; then echo \"$(rpm -qa | wc -l) rpm\"; elif command -v pacman >/dev/null; then echo \"$(pacman -Qq | wc -l) pacman\"; elif command -v dpkg-query >/dev/null; then echo \"$(dpkg-query -f '.\\n' -W | wc -l) dpkg\"; elif command -v qlist >/dev/null; then echo \"$(qlist -I | wc -l) portage\"; elif [ -e /run/current-system/sw ]; then echo \"$(nix-store -qR /run/current-system/sw | wc -l) nix\"; fi"]
        stdout: StdioCollector {
            onStreamFinished: {
                const w = text.trim().split(" ");
                if (w.length === 2)
                    root.packages = `${MonitorFormat.f0(Number(w[0]))} (${w[1]})`;
            }
        }
    }
    Process {
        running: root.page === "hw" && !root.fake && root.compositor.length === 0
        command: ["sh", "-c", "v=$(hyprctl version -j 2>/dev/null | sed -n 's/.*\"version\": *\"\\([^\"]*\\)\".*/\\1/p'); if [ -n \"$v\" ]; then echo \"Hyprland $v\"; else echo \"$XDG_CURRENT_DESKTOP\"; fi"]
        stdout: StdioCollector {
            onStreamFinished: root.compositor = text.trim()
        }
    }

    // ── Services ────────────────────────────────────────────────────────

    /// [{id, unit, scope, name, about, icon, state: on | off | fail, memory (bytes or null), enabled}]
    property var services: []
    property int active: 0
    /// Units that failed, both scopes. Known from the start: the rail shows it.
    property int failed: 0
    property bool busy: false

    readonly property var _icons: [[/docker|podman|containerd|libvirt/, "deployed_code_history"], [/pipewire|wireplumber|pulse|sound|alsa/, "volume_up"], [/network|wpa|iwd|resolved|dnsmasq/i, "wifi"], [/tailscale|vpn|wireguard|warp/, "vpn_lock"], [/bluetooth/, "bluetooth"], [/cups|print/, "print"], [/ssh/, "key"], [/sync/, "sync"], [/fstrim|clean|tmpfiles/, "cleaning_services"], [/ollama|llama|neur/, "neurology"], [/tlp|power|thermal|tuned/, "energy_savings_leaf"], [/time|chrony|ntp/, "schedule"], [/firewall|polkit|audit|apparmor|selinux/, "shield"], [/mysql|maria|postgres|redis|mongo/, "database"], [/dnf|packagekit|flatpak|apt|pacman|snap/, "package_2"], [/gdm|sddm|greetd|login/, "login"], [/disk|smart|udisks|mount/, "hard_drive"], [/fan|boost|sensor/, "mode_fan"], [/keyboard|input|mouse/, "keyboard"], [/quickshell|hypr/, "widgets"], [/mpd|music/, "music_note"], [/backup|snap|btrfs/, "backup"], [/web|nginx|apache|httpd|caddy/, "language"]]
    function iconFor(name: string): string {
        return root._icons.find(x => x[0].test(name))?.[1] ?? "settings_applications";
    }
    function shapeFor(i: int): string {
        return Shapes.SHAPES[Shapes.CYCLE[i % Shapes.CYCLE.length]];
    }

    property var _units: ({ user: [], system: [] })
    function reloadServices(): void {
        if (root.fake)
            return;
        for (const p of [userUnits, systemUnits])
            p.running = true;
    }
    component UnitsProcess: Process {
        id: up
        required property string scope
        command: ["python3", root._startup, "units", "--scope", up.scope]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const u = Object.assign({}, root._units);
                    u[up.scope] = JSON.parse(text).units;
                    root._units = u;
                    root._listServices();
                } catch (e) {
                    console.warn("[Monitor] units", up.scope, e);
                }
            }
        }
    }
    UnitsProcess {
        id: userUnits
        scope: "user"
    }
    UnitsProcess {
        id: systemUnits
        scope: "system"
    }
    property var _memory: ({})
    // Worth a row: failed, installed by hand, or a service someone chose to have on (or off).
    function _listServices(): void {
        const all = [];
        for (const scope of ["system", "user"])
            for (const u of root._units[scope])
                all.push(Object.assign({ scope: scope }, u));
        root.failed = all.filter(u => u.active === "failed").length;
        root.active = all.filter(u => u.active === "active" && u.type === "service").length;
        const show = all.filter(u => u.active === "failed" || u.mine || (u.type === "service" && u.active === "active" && u.fileState === "enabled") || (u.type === "timer" && u.fileState === "enabled") || root._touched.includes(`${u.scope}/${u.name}`));
        const order = u => u.active === "failed" ? 0 : u.active === "active" ? 1 : 2;
        show.sort((a, b) => order(a) - order(b) || a.name.localeCompare(b.name));
        root.services = show.map(u => {
            const plain = u.name.replace(/\.service$/, "");
            return { id: `${u.scope}/${u.name}`, unit: u.name, scope: u.scope, name: plain, about: u.active === "failed" ? Translation.tr("Failed to start") : u.description || (u.scope === "user" ? Translation.tr("Yours") : Translation.tr("From the system")), icon: root.iconFor(u.name), state: u.active === "failed" ? "fail" : u.active === "active" ? "on" : "off", enabled: u.fileState === "enabled", memory: root._memory[`${u.scope}/${u.name}`] ?? null };
        });
        root._listStartup();
        const on = root.services.filter(s => s.state === "on" && s.unit.endsWith(".service"));
        const asked = on.map(s => s.id).join();
        if (on.length && !memory.running && asked !== root._asked) {
            const names = scope => on.filter(s => s.scope === scope).map(s => `'${s.unit.replace(/'/g, "")}'`).join(" ");
            const ask = (flag, l) => l ? `systemctl ${flag} show -p Id -p MemoryCurrent ${l} | sed 's/^Id=/Id=${flag ? "user" : "system"}\\//'` : "true";
            memory.command = ["sh", "-c", `${ask("", names("system"))}; echo; ${ask("--user", names("user"))}`];
            root._asked = asked;
            memory.running = true;
        }
    }
    property string _asked: "" // the services whose memory was read last; empty reads it again
    property var _touched: [] // switched here: they stay in the list when they stop
    Process {
        id: memory
        stdout: StdioCollector {
            onStreamFinished: {
                const m = {};
                for (const block of text.split("\n\n")) {
                    const id = block.match(/^Id=(.*)$/m)?.[1], v = Number(block.match(/^MemoryCurrent=(\d+)$/m)?.[1] ?? NaN);
                    if (id && !isNaN(v) && v < 1e15)
                        m[id] = v;
                }
                root._memory = m;
                root._listServices();
            }
        }
    }

    /// start | stop | restart | enable | disable
    function act(service: var, verb: string): void {
        root._touched = root._touched.concat([`${service.scope}/${service.unit}`]);
        root._verb = { name: service.name, verb: verb };
        action.command = ["python3", root._startup, "action", "--scope", service.scope, "--unit", service.unit, "--verb", verb];
        action.running = true;
    }
    property var _verb: null
    Process {
        id: action
        stdout: StdioCollector {
            onStreamFinished: {
                let r = { ok: false };
                try {
                    r = JSON.parse(text);
                } catch (e) {}
                const words = { start: Translation.tr("%1 is running now"), stop: Translation.tr("%1 stopped"), restart: Translation.tr("%1 restarted"), enable: Translation.tr("%1 opens with the system"), disable: Translation.tr("%1 no longer opens with the system") };
                MonitorStore.say((r.ok ? words[root._verb.verb] : Translation.tr("%1 did not obey")).arg(root._verb.name));
                root._asked = "";
                root.reloadServices();
                root.reloadBoot();
            }
        }
    }

    // ── Startup ─────────────────────────────────────────────────────────

    /// Seconds of the last boot: [{id: firmware | loader | kernel | userspace, seconds}]
    property var bootParts: []
    readonly property real bootSeconds: root.bootParts.reduce((a, b) => a + b.seconds, 0)
    /// [{id, name, about, icon, enabled, seconds (or null: nobody measures it), entry | service}],
    /// slowest first. The seconds are systemd's own.
    property var startup: []
    property var _blame: []
    property var _entries: []

    function reloadBoot(): void {
        if (root.fake)
            return;
        times.running = true;
        entries.running = true;
    }
    Process {
        id: times
        command: ["sh", "-c", "systemd-analyze time 2>/dev/null | head -1; echo --; systemd-analyze blame --no-pager 2>/dev/null | grep '\\.service$' | head -60; echo --; systemd-analyze blame --user --no-pager 2>/dev/null | grep '\\.service$' | head -20"]
        stdout: StdioCollector {
            onStreamFinished: {
                const sec = s => (Number(s.match(/(\d+)min/)?.[1] ?? 0) * 60) + Number(s.match(/([\d.]+)s\b/)?.[1] ?? 0) + Number(s.match(/([\d.]+)ms/)?.[1] ?? 0) / 1000;
                const [time, system, user] = text.split("--\n");
                const part = {};
                for (const piece of (time ?? "").split(/ [+=] | in /)) {
                    const m = piece.match(/((?:\d+min )?[\d.]+m?s) \((\w+)\)/);
                    if (m)
                        part[m[2]] = sec(m[1]);
                }
                root.bootParts = [["firmware", part.firmware], ["loader", part.loader], ["kernel", (part.kernel ?? 0) + (part.initrd ?? 0)], ["userspace", part.userspace]].filter(x => x[1]).map(x => ({ id: x[0], seconds: x[1] }));
                const read = (t, scope) => (t ?? "").split("\n").map(l => l.trim().match(/^((?:\d+min )?[\d.]+m?s) (\S+)$/)).filter(m => m && m[2].endsWith(".service")).map(m => ({ scope: scope, unit: m[2], seconds: sec(m[1]) }));
                root._blame = read(system, "system").concat(read(user, "user"));
                root._listStartup();
            }
        }
    }
    Process {
        id: entries
        command: ["python3", root._startup, "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root._entries = JSON.parse(text).entries.filter(e => e.editable && e.atStart);
                } catch (e) {
                    root._entries = [];
                }
                root._listStartup();
            }
        }
    }
    function _listStartup(): void {
        const units = {};
        for (const scope of ["system", "user"])
            for (const u of root._units[scope])
                units[`${scope}/${u.name}`] = u;
        const weigh = s => s > 1 ? Translation.tr("Slows it down a lot") : s > 0.45 ? Translation.tr("Slows it down a little") : Translation.tr("Barely weighs");
        const out = [];
        for (const b of root._blame) {
            const u = units[`${b.scope}/${b.unit}`];
            // Only what can be turned off, and what ran at boot: a timer's job is not part of it.
            if (!u || u.fileState !== "enabled" || (b.scope === "system" && root.bootParts.length && b.seconds > (root.bootParts.find(x => x.id === "userspace")?.seconds ?? 1e9)))
                continue;
            const name = b.unit.replace(/\.service$/, "");
            out.push({ id: `${b.scope}/${b.unit}`, name: name, about: weigh(b.seconds), icon: root.iconFor(b.unit), enabled: true, seconds: b.seconds, service: { scope: b.scope, unit: b.unit, name: name } });
        }
        out.sort((a, b) => b.seconds - a.seconds);
        for (const e of root._entries)
            out.push({ id: `exec/${e.line}`, name: e.name || e.derivedName, about: e.enabled ? Translation.tr("Opens with the session") : Translation.tr("Turned off"), icon: MonitorNames._known[e.derivedName]?.[1] ?? "terminal", image: MonitorNames.imageOf(e.derivedName), enabled: e.enabled, seconds: null, entry: e });
        root.startup = out;
    }
    function setStartup(item: var, on: bool): void {
        if (item.service) {
            root.act(item.service, on ? "enable" : "disable");
            return;
        }
        toggle.command = ["python3", root._startup, "toggle", "--line", String(item.entry.line), "--hash", item.entry.hash, "--enabled", on ? "on" : "off"];
        toggle.running = true;
    }
    Process {
        id: toggle
        onExited: root.reloadBoot()
    }

    // ── Users ───────────────────────────────────────────────────────────

    /// [{name, uid, about, icon, me, session, cpu, mem}]
    property var _sessions: []
    readonly property var users: {
        MonitorData.beat;
        const sum = {};
        for (const pid in MonitorData.rows) {
            const p = MonitorData.info[pid];
            if (!p || p.group !== Number(pid))
                continue;
            const s = sum[p.uid] || (sum[p.uid] = { user: p.user, cpu: 0, mem: 0 });
            s.cpu += MonitorData.rows[pid][1];
            s.mem += MonitorData.rows[pid][2];
        }
        const out = root._sessions.map(s => Object.assign({ cpu: sum[s.uid]?.cpu ?? 0, mem: sum[s.uid]?.mem ?? 0 }, s));
        if (sum[0] && !out.some(u => u.uid === 0))
            out.splice(1, 0, { name: "root", uid: 0, about: Translation.tr("System"), icon: "shield_person", me: false, session: "", cpu: sum[0].cpu, mem: sum[0].mem });
        return out;
    }
    function reloadUsers(): void {
        if (!root.fake)
            sessions.running = true;
    }
    Process {
        id: sessions
        command: ["sh", "-c", "for s in $(loginctl list-sessions --no-legend | awk '{print $1}'); do loginctl show-session \"$s\" -p Id -p User -p Name -p Remote -p RemoteHost -p Type -p TTY -p Class; echo; done; echo \"me=$(id -u)\""]
        stdout: StdioCollector {
            onStreamFinished: {
                const me = Number(text.match(/^me=(\d+)$/m)?.[1] ?? -1);
                const fields = block => {
                    const o = {};
                    for (const l of block.trim().split("\n"))
                        o[l.slice(0, l.indexOf("="))] = l.slice(l.indexOf("=") + 1);
                    return o;
                };
                root._sessions = text.split("\n\n").map(fields).filter(s => s.Id && s.Class === "user").map(s => ({
                    name: s.Name, uid: Number(s.User), session: s.Id, me: Number(s.User) === me && s.Remote !== "yes",
                    about: s.Remote === "yes" ? Translation.tr("SSH from %1").arg(s.RemoteHost) : s.Type === "tty" ? Translation.tr("Text session · %1").arg(s.TTY) : Translation.tr("Graphical session · %1").arg(s.TTY),
                    icon: s.Remote === "yes" ? "lan" : "person"
                })).sort((a, b) => (b.me ? 1 : 0) - (a.me ? 1 : 0));
            }
        }
    }
    function endSession(user: var): void {
        Quickshell.execDetached(["loginctl", "terminate-session", user.session]);
        MonitorStore.say(Translation.tr("Asked %1 to leave").arg(user.name));
        again.start();
    }
    Timer {
        id: again
        interval: 1500
        onTriggered: root.reloadUsers()
    }

    // ── When ────────────────────────────────────────────────────────────

    onPageChanged: root._open()
    onTabChanged: root._open()
    function _open(): void {
        if (root.page !== "sys")
            return;
        root._asked = "";
        root.reloadServices();
        root.reloadBoot();
        root.reloadUsers();
    }
    // The number of failed units is on the rail from the start; one cheap question.
    Process {
        running: !root.fake
        command: ["sh", "-c", "a=$(systemctl list-units --state=failed --no-legend --plain | wc -l); b=$(systemctl --user list-units --state=failed --no-legend --plain | wc -l); echo $((a+b))"]
        stdout: StdioCollector {
            onStreamFinished: root.failed = Number(text.trim()) || 0
        }
    }

    // Fixtures bring these lists along.
    readonly property var _fakeSystem: root.fake ? MonitorData.machine?.system ?? null : null
    on_FakeSystemChanged: {
        const s = root._fakeSystem;
        if (!s)
            return;
        root.compositor = "Hyprland";
        root.services = s.services;
        root.active = s.active;
        root.failed = s.services.filter(x => x.state === "fail").length;
        root.bootParts = s.bootParts;
        root.startup = s.startup;
        root._sessions = s.sessions;
    }
}
