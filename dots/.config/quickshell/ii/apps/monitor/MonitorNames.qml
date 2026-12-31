pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.modules.common
import "MonitorShapes.js" as Shapes

/// Who a process is, for a person: a name, its own icon, and a Material symbol and a shape for when it has none.
Singleton {
    id: root

    // Programs without a menu entry, or whose entry says less than its symbol should.
    readonly property var _known: ({
        "firefox": ["Firefox", "language"], "zen": ["Zen", "language"], "chrome": ["Chrome", "language"], "chromium": ["Chromium", "language"], "brave": ["Brave", "language"],
        "code": ["", "code"], "code-oss": ["", "code"], "zed-editor": ["Zed", "code"], "zeditor": ["Zed", "code"], "cursor": ["Cursor", "code"], "nvim": ["Neovim", "code"],
        "blender": ["Blender", "deployed_code"], "cargo": ["cargo", "build"], "rustc": ["rustc", "build"], "make": ["make", "build"], "ninja": ["ninja", "build"], "cc1plus": ["g++", "build"], "node": ["Node.js", "code_blocks"], "python3": ["Python", "code_blocks"],
        "obs": ["OBS Studio", "videocam"], "mpv": ["mpv", "movie"], "vlc": ["VLC", "movie"], "spotify": ["Spotify", "music_note"], "mpd": ["mpd", "music_note"],
        "qs": ["Quickshell", "widgets"], "quickshell": ["Quickshell", "widgets"], "Hyprland": ["Hyprland", "select_window"], "hyprland": ["Hyprland", "select_window"], "Xwayland": ["Xwayland", "select_window"],
        "vesktop": ["Vesktop", "forum"], "discord": ["Discord", "forum"], "Discord": ["Discord", "forum"], "telegram-deskto": ["Telegram", "send"], "telegram-desktop": ["Telegram", "send"], "signal-desktop": ["Signal", "forum"], "slack": ["Slack", "forum"],
        "steam": ["Steam", "sports_esports"], "steamwebhelper": ["Steam", "sports_esports"], "gamescope": ["gamescope", "sports_esports"],
        "dockerd": ["dockerd", "deployed_code_history"], "containerd": ["containerd", "deployed_code_history"], "podman": ["podman", "deployed_code_history"], "postgres": ["postgres", "database"], "redis-server": ["redis", "database"],
        "easyeffects": ["EasyEffects", "graphic_eq"], "pipewire": ["pipewire", "volume_up"], "pipewire-pulse": ["pipewire-pulse", "volume_up"], "wireplumber": ["wireplumber", "volume_up"],
        "kitty": ["kitty", "terminal"], "foot": ["foot", "terminal"], "alacritty": ["Alacritty", "terminal"], "ghostty": ["Ghostty", "terminal"], "fish": ["fish", "terminal"], "zsh": ["zsh", "terminal"], "bash": ["bash", "terminal"],
        "syncthing": ["Syncthing", "sync"], "nautilus": ["", "folder"], "dolphin": ["Dolphin", "folder"], "ollama": ["ollama", "neurology"], "claude": ["Claude Code", "neurology"],
        "systemd": ["systemd", "account_tree"], "systemd-journal": ["journald", "article"], "systemd-journald": ["journald", "article"], "systemd-logind": ["logind", "person"], "systemd-resolved": ["resolved", "dns"], "systemd-oomd": ["oomd", "memory_alt"], "systemd-udevd": ["udevd", "usb"],
        "NetworkManager": ["NetworkManager", "wifi"], "wpa_supplicant": ["wpa_supplicant", "wifi"], "iwd": ["iwd", "wifi"], "tailscaled": ["Tailscale", "vpn_lock"], "bluetoothd": ["bluetoothd", "bluetooth"], "sshd": ["sshd", "key"], "cupsd": ["cupsd", "print"],
        "dbus-broker": ["dbus-broker", "hub"], "dbus-daemon": ["dbus-daemon", "hub"], "polkitd": ["polkitd", "shield_person"], "udisksd": ["udisksd", "hard_drive"], "upowerd": ["upowerd", "battery_5_bar"], "gdm": ["gdm", "login"], "packagekitd": ["PackageKit", "package_2"], "dnf": ["dnf", "package_2"], "dnf5": ["dnf", "package_2"], "pacman": ["pacman", "package_2"], "sysmon": ["ii System Monitor", "monitoring"]
    })
    readonly property var _categories: [["Game", "sports_esports"], ["WebBrowser", "language"], ["TerminalEmulator", "terminal"], ["FileManager", "folder"], ["InstantMessaging", "forum"], ["Chat", "forum"], ["Email", "mail"], ["IDE", "code"], ["Development", "code"], ["AudioVideo", "play_circle"], ["Audio", "music_note"], ["Video", "movie"], ["Graphics", "palette"], ["Office", "description"], ["Science", "science"], ["Education", "school"], ["Network", "public"], ["Settings", "settings"], ["System", "settings_applications"], ["Utility", "construction"]]
    // Interpreters: what they run says more than what they are.
    readonly property var _hosts: ["qs", "quickshell", "python3", "python", "node", "bash", "sh", "bun", "deno", "perl", "ruby", "java", "electron"]

    property var _cache: ({})
    Connections {
        target: DesktopEntries.applications
        function onValuesChanged() {
            root._cache = {};
        }
    }

    function _hash(s: string): int {
        let h = 7;
        for (let i = 0; i < s.length; i++)
            h = (h * 31 + s.charCodeAt(i)) % 65521;
        return h;
    }
    function _base(path: string): string {
        return path.slice(path.lastIndexOf("/") + 1);
    }

    // The theme's icon of the first name it knows, or "".
    function _themed(names: var): string {
        for (const n of names) {
            if (!n)
                continue;
            const path = n.startsWith("/") ? `file://${n}` : Quickshell.iconPath(n, true);
            if (path.length)
                return path;
        }
        return "";
    }
    /// The icon of a program that may not be running, by its name.
    function imageOf(name: string): string {
        const entry = name ? DesktopEntries.heuristicLookup(name) : null;
        return entry || root._known[name] ? root._themed([entry?.icon, name]) : "";
    }
    // The shell and its apps are all one program, `qs`; what they were started with tells them apart.
    readonly property var _apps: ({ "calculator": "calculate", "calendar": "calendar_month", "camera": "photo_camera", "clock": "schedule", "email": "mail", "filemanager": "folder", "gallery": "photo_library", "iitools": "phonelink_ring", "monitor": "monitoring", "music": "music_note", "notes": "sticky_note_2", "programs": "apps", "settings": "settings", "texteditor": "edit_note", "vitals": "cardiology", "weather": "partly_cloudy_day" })
    readonly property var _drawn: ["calculator", "calendar", "camera", "clock", "email", "filemanager", "gallery", "iitools", "monitor", "music", "notes", "programs", "texteditor", "weather"]
    function _quickshell(cmd: string): var {
        const file = cmd.match(/([^\/\s]+)\/([^\/\s]+)\.qml(?:\s|$)/), shape = s => Shapes.SHAPES[Shapes.CYCLE[root._hash(s) % Shapes.CYCLE.length]];
        const id = file && file[2] !== "shell" ? file[2].replace(/-picker$/, "") : "";
        if (id && (id in root._apps || file[1] === "apps"))
            return { name: "ii " + (id === "filemanager" ? "Files" : id === "texteditor" ? "Text Editor" : id === "monitor" ? "System Monitor" : id === "iitools" ? "tools" : id[0].toUpperCase() + id.slice(1)), icon: root._apps[id] ?? "widgets", image: root._drawn.includes(id) ? `file://${Directories.assetsPath}/icons/ii-${id}.svg` : "", shape: shape(id), entry: null };
        const config = (cmd.match(/\s(?:-c|--config)[ =](\S+)/)?.[1] ?? (file?.[2] === "shell" ? file[1] : cmd.match(/\s(?:-p|--path)[ =]\S*?([^\/\s]+)\/?(?:\s|$)/)?.[1] ?? ""));
        if (config === "ii" || config === "")
            return { name: "ii Shell", icon: "widgets", image: `file://${Directories.assetsPath}/icons/ii-p3drovfx.png`, shape: shape("shell"), entry: null };
        return { name: `Quickshell (${config.replace(/\.qml$/, "")})`, icon: "widgets", image: "", shape: shape(config), entry: null };
    }

    /// {name, image (its own icon's address, or ""), icon (a symbol), shape (SVG path), entry (its menu entry, or null)}
    function of(pid: int): var {
        const p = MonitorData.info[pid];
        if (!p)
            return { name: "", image: "", icon: "help", shape: Shapes.SHAPES.circle, entry: null };
        const fixed = MonitorData.fixtureNames[pid];
        if (fixed)
            return { name: fixed[0], image: "", icon: fixed[1], shape: Shapes.SHAPES[fixed[2]], entry: null };
        const key = p.exe + "|" + p.comm + "|" + (root._hosts.includes(root._base(p.exe)) ? p.cmd : "");
        return root._cache[key] || (root._cache[key] = root._describe(p));
    }

    function _describe(p: var): var {
        const base = root._base(p.exe);
        const shape = s => Shapes.SHAPES[Shapes.CYCLE[root._hash(s) % Shapes.CYCLE.length]];
        if (p.kernel)
            return { name: p.comm, image: "", icon: "memory", shape: shape(p.comm.split("/")[0]), entry: null };
        if (base === "qs" || base === "quickshell")
            return root._quickshell(p.cmd);
        if (root._hosts.includes(base)) {
            const script = p.cmd.split(" ").slice(1).find(x => x.length && !x.startsWith("-"));
            const host = root._known[base];
            const name = script ? root._base(script) : base;
            const known = root._known[name.replace(/\.(py|js|sh)$/, "")];
            return { name: known?.[0] || name || base, image: root._themed([script ? "" : base]), icon: known?.[1] ?? host?.[1] ?? "terminal", shape: shape(name), entry: null };
        }
        const known = root._known[p.comm] ?? root._known[base];
        const entry = p.uid >= 1000 ? DesktopEntries.heuristicLookup(base || p.comm) ?? null : null;
        let icon = known?.[1] ?? "";
        if (!icon && entry)
            icon = root._categories.find(c => entry.categories.includes(c[0]))?.[1] ?? "apps";
        if (!icon)
            icon = p.uid === 0 ? "settings" : "terminal";
        // comm is cut at 15 characters; the file's name is whole.
        const plain = base && base.startsWith(p.comm) ? base : p.comm;
        // Themes also have icons called "exec" or "system": without a menu entry only a known program may use its name.
        const id = String(entry?.id ?? "").replace(/\.desktop$/, ""), icons = entry ? [String(entry.icon ?? "").startsWith("/") ? id : "", entry.icon, id, base, plain] : known ? [base, plain, base.toLowerCase()] : [];
        return { name: known?.[0] || entry?.name || plain, image: root._themed(icons), icon: icon, shape: shape(entry?.id ?? plain), entry: entry };
    }

    /// The helper processes of a browser or an Electron app say what they are in their arguments.
    function child(pid: int): string {
        const p = MonitorData.info[pid];
        if (!p)
            return "";
        const fixed = MonitorData.fixtureNames[pid];
        if (fixed)
            return fixed[0];
        const type = p.cmd.match(/--type=([a-z-]+)/)?.[1] ?? p.cmd.match(/-contentproc .*? (tab|gpu|rdd|socket|utility|web)$/)?.[1];
        return type ? `${root.of(pid).name} · ${type}` : p.comm;
    }
}
