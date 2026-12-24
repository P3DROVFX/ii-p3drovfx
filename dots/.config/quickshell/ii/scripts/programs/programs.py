#!/usr/bin/env python3
"""Installed programs for the Programs app: what is here, where it came from, how it leaves.

Only programs with a visible .desktop entry are ever listed. Packages without one, and
everything the desktop itself runs on, stay out.

    programs.py list                     two JSON lines: the programs, then slow folder sizes
    programs.py plan <key>               one JSON object: exactly what removing it would do
    programs.py uninstall <key> --token T [--leftover PATH]...
                                         JSON lines: step / done

`plan` simulates the removal with the package manager itself, without root. `uninstall`
simulates again and refuses when the result differs from the plan the user confirmed (`token`).
Files in the home folder go to the trash; only caches and root-owned files are deleted.
"""
import argparse
import configparser
import functools
import glob
import hashlib
import json
import os
import re
import shlex
import shutil
import signal
import subprocess
import sys
from pathlib import Path

HOME = Path.home()
ENV = {**os.environ, "LC_ALL": "C", "LANG": "C", "NO_COLOR": "1"}


def _xdg(name, default):
    return Path(os.environ.get(name) or HOME / default)


DATA_HOME = _xdg("XDG_DATA_HOME", ".local/share")
CONFIG_HOME = _xdg("XDG_CONFIG_HOME", ".config")
CACHE_HOME = _xdg("XDG_CACHE_HOME", ".cache")
STATE_HOME = _xdg("XDG_STATE_HOME", ".local/state")
LOCAL_APPS = DATA_HOME / "applications"

# The desktop runs on these (sdata/dist-*): removing one breaks the shell or the session.
PROTECTED = {
    "kitty", "mpv", "mpvpaper", "dolphin", "pavucontrol", "pavucontrol-qt", "systemsettings",
    "plasma-systemsettings", "plasma-systemmonitor", "plasma-nm", "bluedevil", "kdeconnect",
    "kde-connect", "kdeconnectd", "scrcpy", "kdialog", "swappy", "fish", "songrec", "qalculate",
    "libqalculate", "qt5ct", "qt6ct", "kvantum", "kde-material-you-colors", "uwsm", "gjs", "fuzzel", "cmake", "cava", "wlogout", "ydotool", "gnome-keyring",
    "polkit-kde", "polkit-kde-agent", "polkit-kde-agent-1", "polkit", "breeze", "darkly", "darkly-bin",
    "networkmanager", "network-manager", "gnome-shell", "plasma-desktop", "plasma-workspace",
    "sddm", "gdm", "gdm3", "lightdm", "greetd", "bash", "zsh", "sudo", "systemd", "systemd-udev",
    "glibc", "libc6", "filesystem", "base", "base-files", "setup", "shadow", "coreutils", "util-linux",
    "dbus", "dbus-broker", "mesa", "pipewire", "wireplumber", "python", "python3", "glib2",
    "flatpak", "snapd", "nix", "portage", "pacman", "rpm", "dnf", "dnf5", "apt", "dpkg", "zypper",
    "kernel", "kernel-core", "linux", "linux-lts", "linux-zen", "linux-hardened", "linux-cachyos",
    "wayland", "libwayland-client", "xorg-x11-server-xwayland", "xorg-xwayland", "xwayland",
}
PROTECTED_PREFIXES = ("hypr", "quickshell", "illogical-impulse", "xdg-desktop-portal", "qt6-qtbase",
                      "qt6-qtdeclarative", "qt6-base", "qt6-declarative", "grub", "shim")

# A program run by one of these is not the program itself.
HOSTS = {"sh", "bash", "zsh", "fish", "dash", "env", "python", "python2", "python3", "perl", "ruby", "node",
         "java", "wine", "wine64", "wine-stable", "mono", "xdg-open", "gio", "gtk-launch", "flatpak", "snap",
         "steam", "lutris", "heroic", "bottles-cli", "distrobox", "distrobox-enter", "toolbox", "podman",
         "docker", "waydroid", "systemd-run", "setsid", "nohup", "sudo", "pkexec", "qs", "quickshell",
         "electron", "umu-run", "gamescope", "hyprctl"}

# Folders many programs share: never removed whole, never treated as a program's own folder.
SHARED_HOME = {"", ".local", ".local/bin", ".local/share", ".local/lib", ".local/state", ".local/opt",
               ".config", ".cache", ".var", ".var/app", "bin", "opt", "apps", "Apps", "Applications",
               "applications", "AppImages", "appimages", "Programs", "programs", "Games", "games", "Downloads",
               "Documents", "Desktop", "Pictures", "Music", "Videos", "Projects", "projects", "src", "dev",
               "git", ".cargo", ".cargo/bin", ".npm-global", ".bun", ".deno", "go", "go/bin", ".nix-profile",
               "snap", ".steam", ".wine"}

# Per-user folders whose name matches a program but hold far more than its settings.
NEVER_LEFTOVER = {"applications", "icons", "fonts", "themes", "mime", "systemd", "autostart", "menus", "dconf",
                  "gtk-2.0", "gtk-3.0", "gtk-4.0", "pulse", "pipewire", "keyrings", "trash", "flatpak",
                  "steam", "lutris", "heroic", "wine", "bottles", "docker", "containers", "ssh", "gnupg", "local",
                  "config", "cache", "var", "nix", "hypr", "quickshell", "matugen", "kde", "kde4", "qt5ct",
                  "qt6ct", "kvantum", "fontconfig", "environment.d", "bash", "zsh", "fish", "git", "npm", "cargo",
                  "rustup", "java", "python", "node", "applets", "backgrounds", "sounds", "user", "data",
                  "bin", "app", "apps", "desktop", "code-oss", "wayland", "shell", "browser", "music", "games"}

# Programs whose data does not sit in a folder called like them.
KNOWN_DATA = {
    "firefox": [(".mozilla/firefox", "data"), (".config/mozilla/firefox", "data"), (".cache/mozilla/firefox", "cache")],
    "thunderbird": [(".thunderbird", "data"), (".cache/thunderbird", "cache")],
    "brave-browser": [(".config/BraveSoftware/Brave-Browser", "config"), (".cache/BraveSoftware/Brave-Browser", "cache")],
    "visual-studio-code-bin": [(".config/Code", "config"), (".vscode", "data")],
    "code": [(".config/Code", "config"), (".vscode", "data")],
}

OWNERS_CACHE = CACHE_HOME / "quickshell" / "programs-owners.json"
LOG_PATH = STATE_HOME / "quickshell" / "user" / "apps" / "programs-last.log"


def run(cmd, timeout=60):
    """(exit code, stdout, stderr); a missing tool is 127 and never raises."""
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, errors="replace", env=ENV,
                           stdin=subprocess.DEVNULL, timeout=timeout)
        return p.returncode, p.stdout, p.stderr
    except FileNotFoundError:
        return 127, "", f"{cmd[0]}: not found"
    except subprocess.TimeoutExpired:
        return 124, "", f"{cmd[0]}: timed out"


def emit(obj):
    print(json.dumps(obj, ensure_ascii=False), flush=True)


def norm(text):
    return re.sub(r"[^a-z0-9]", "", str(text).lower())


def bare(package):
    """'media-video/mpv' and 'mpv:amd64' are both mpv."""
    return package.rsplit("/", 1)[-1].split(":", 1)[0].lower()


def is_protected(package):
    name = bare(package)
    return name in PROTECTED or name.startswith(PROTECTED_PREFIXES)


def within(path, parent):
    path, parent = os.path.normpath(str(path)), os.path.normpath(str(parent))
    return path != parent and path.startswith(parent.rstrip("/") + "/")


def disk_usage(path):
    """Bytes on disk, never following links or crossing into another filesystem."""
    try:
        st = os.lstat(path)
    except OSError:
        return 0
    if not os.path.isdir(path) or os.path.islink(path):
        return st.st_size
    code, out, _ = run(["du", "-skx", "--", str(path)], timeout=90)
    try:
        return int(out.split()[0]) * 1024
    except (IndexError, ValueError):
        return 0


# ── Desktop entries ──────────────────────────────────────────────────────────────

class Entry:
    def __init__(self, path, desktop_id, section):
        self.path = path
        self.id = desktop_id
        self.s = section
        self.shadows = []       # the same id further down XDG_DATA_DIRS
        self.args = parse_exec(section.get("Exec", ""))
        self.exe = resolve_exe(self.args[0]) if self.args else ""

    def get(self, key):
        return unescape(self.s.get(key, ""))

    def local(self, key):
        lang = (os.environ.get("II_PROGRAMS_LANG") or "").replace("-", "_").split(".")[0]
        for suffix in (f"[{lang}]", f"[{lang.split('_')[0]}]", ""):
            value = self.s.get(key + suffix)
            if value:
                return unescape(value)
        return ""

    def flag(self, key):
        return self.s.get(key, "").strip().lower() == "true"


def unescape(value):
    return re.sub(r"\\(.)", lambda m: {"s": " ", "n": "\n", "t": "\t", "r": ""}.get(m[1], m[1]), value)


def parse_exec(line):
    """The command without environment assignments and field codes."""
    line = line.replace("\\\\", "\\")
    try:
        parts = shlex.split(line)
    except ValueError:
        parts = line.split()
    parts = [p for p in parts if not re.fullmatch(r"%[a-zA-Z]", p) and p not in ("@@", "@@u")]
    while parts and (os.path.basename(parts[0]) == "env" or re.match(r"[A-Za-z_]\w*=", parts[0])):
        parts.pop(0)
        while parts and parts[0].startswith("-"):
            parts.pop(0)
    return parts


@functools.lru_cache(None)
def resolve_exe(cmd):
    if cmd.startswith("~/"):
        cmd = str(HOME / cmd[2:])
    if "/" in cmd:
        return os.path.normpath(cmd)
    return shutil.which(cmd) or ""


def data_dirs():
    dirs = [str(DATA_HOME)]
    dirs += [d for d in (os.environ.get("XDG_DATA_DIRS") or "").split(":") if d]
    dirs += [str(DATA_HOME / "flatpak/exports/share"), "/var/lib/flatpak/exports/share",
             "/usr/local/share", "/usr/share", "/var/lib/snapd/desktop",
             str(HOME / ".nix-profile/share"), f"/etc/profiles/per-user/{os.environ.get('USER', '')}/share",
             "/run/current-system/sw/share"]
    seen, out = set(), []
    for d in dirs:
        real = os.path.realpath(d)
        if real not in seen and os.path.isdir(os.path.join(d, "applications")):
            seen.add(real)
            out.append(d)
    return out


def scan_entries():
    """Every desktop entry by id, the user's own copy first, as the launcher sees them."""
    entries = {}
    for base in data_dirs():
        root = os.path.join(base, "applications")
        for folder, _, names in os.walk(root, followlinks=False):
            for name in sorted(names):
                if not name.endswith(".desktop"):
                    continue
                path = os.path.join(folder, name)
                parser = configparser.RawConfigParser(strict=False, delimiters=("=",),
                                                      comment_prefixes=("#",), allow_no_value=True)
                parser.optionxform = str
                try:
                    with open(path, encoding="utf-8", errors="replace") as fh:
                        parser.read_file(fh)
                    section = {k: v or "" for k, v in parser["Desktop Entry"].items()}
                except (OSError, KeyError, configparser.Error):
                    continue
                desktop_id = os.path.relpath(path, root).replace("/", "-")[:-len(".desktop")]
                entry = Entry(path, desktop_id, section)
                if desktop_id in entries:
                    entries[desktop_id].shadows.append(entry)
                else:
                    entries[desktop_id] = entry
    return entries


def is_visible(entry):
    if entry.s.get("Type", "Application").strip() != "Application" or not entry.args:
        return False
    if entry.flag("NoDisplay") or entry.flag("Hidden"):
        return False
    desktops = {d for d in (os.environ.get("XDG_CURRENT_DESKTOP") or "Hyprland").split(":") if d}
    only = {d for d in entry.get("OnlyShowIn").split(";") if d}
    never = {d for d in entry.get("NotShowIn").split(";") if d}
    if (only and not only & desktops) or never & desktops:
        return False
    # The shell's own apps are switched off in Settings, not uninstalled.
    return not (re.match(r"ii-", entry.id) or "quickshell/ii" in entry.s.get("Exec", ""))


# ── Package managers ─────────────────────────────────────────────────────────────
#
# owners(paths)   {path: package} for the paths some package owns
# info(packages)  {package: {version, size, installed}}
# stamp()         changes whenever a package comes or goes
# simulate(pkg)   {"removes": [...]} or {"blocked": reason, "detail": text or list}
# command(pkg)    the real removal, run through pkexec

class Rpm:
    kind = "rpm"

    def __init__(self):
        self.tool = next((t for t in ("dnf5", "dnf", "zypper", "yum") if shutil.which(t)), "")
        self.ostree = os.path.exists("/run/ostree-booted")

    def owners(self, paths):
        found = {}

        def query(chunk):
            lines = run(["rpm", "-qf", "--qf", "%{NAME}\n", "--"] + chunk)[1].splitlines()
            # A file two packages share prints two lines and shifts the rest: narrow it down.
            if len(lines) != len(chunk) and len(chunk) > 1:
                half = len(chunk) // 2
                query(chunk[:half])
                query(chunk[half:])
                return
            found.update({p: line for p, line in zip(chunk, lines) if line and " " not in line})

        paths = [p for p in paths if os.path.lexists(p)]
        for i in range(0, len(paths), 200):
            query(paths[i:i + 200])
        return found

    def info(self, packages):
        fmt = "%{NAME}\t%{VERSION}\t%{LONGSIZE}\t%{INSTALLTIME}\n"
        out = {}
        for line in run(["rpm", "-q", "--qf", fmt, "--"] + list(packages))[1].splitlines():
            parts = line.split("\t")
            if len(parts) == 4:
                out[parts[0]] = {"version": parts[1], "size": int(parts[2]), "installed": int(parts[3])}
        return out

    def layered(self):
        """Packages the user layered on an image-based Fedora; the image's own cannot leave."""
        try:
            status = json.loads(run(["rpm-ostree", "status", "--json"])[1])
            booted = next(d for d in status["deployments"] if d.get("booted"))
            return set(booted.get("requested-packages") or booted.get("packages") or [])
        except (ValueError, KeyError, StopIteration):
            return set()

    def stamp(self):
        return [mtime(f"{base}/rpmdb.sqlite{end}") for base in ("/usr/lib/sysimage/rpm", "/var/lib/rpm")
                for end in ("", "-wal")]

    def locked(self, package):
        return "image" if self.ostree and package not in self.layered() else ""

    def simulate(self, package):
        if self.ostree:
            return {"removes": [package]}
        if self.tool in ("dnf", "dnf5", "yum"):
            _, out, err = run([self.tool, "remove", "-C", "--assumeno", "--", package], timeout=120)
            removes = parse_dnf(out)
            if package in removes:
                return {"removes": removes}
            return {"blocked": "error", "detail": tail(err or out)}
        # zypper cannot simulate without root; rpm still knows who needs the package.
        code, out, err = run(["rpm", "-e", "--test", "--", package])
        if code:
            needed = sorted(set(re.findall(r"is needed by \(installed\) (\S+)", out + err)))
            return {"blocked": "needed", "detail": needed} if needed else {"blocked": "error", "detail": tail(err)}
        return {"removes": [package]}

    def command(self, package):
        if self.ostree:
            return ["rpm-ostree", "uninstall", package]
        if self.tool == "zypper":
            return ["zypper", "--non-interactive", "remove", "--clean-deps", package]
        return [self.tool, "remove", "-y", package]


def parse_dnf(text):
    """Package names in the "Removing…" tables of dnf4 and dnf5."""
    names, inside = [], False
    for line in text.splitlines():
        if re.match(r"\s*(Transaction Summary|After this operation)", line):
            break
        if re.match(r"\s*Removing\b.*:\s*$", line):
            inside = True
        elif re.match(r"\S.*:\s*$", line):
            inside = False
        elif inside:
            m = re.match(r"\s+(\S+)\s+(x86_64|i[3-6]86|noarch|aarch64|armv7hl|ppc64le|s390x|riscv64)\s", line)
            if m and m[1] not in names:
                names.append(m[1])
    return names


class Pacman:
    kind = "pacman"
    db = Path("/var/lib/pacman/local")

    @functools.cached_property
    def packages(self):
        out = {}
        for desc in self.db.glob("*/desc"):
            fields, key = {}, None
            for line in desc.read_text(errors="replace").splitlines():
                if line.startswith("%") and line.endswith("%"):
                    key = line.strip("%")
                elif line and key:
                    fields.setdefault(key, line)
            if "NAME" in fields:
                out[fields["NAME"]] = fields
        return out

    @functools.cached_property
    def foreign(self):
        return set(run(["pacman", "-Qmq"])[1].split())

    def owners(self, paths):
        out = run(["pacman", "-Qo", "--"] + list(paths))[1] if paths else ""
        return {m[1]: m[2] for m in re.finditer(r"^(.+) is owned by (\S+) \S+$", out, re.M)}

    def info(self, packages):
        return {p: {"version": f.get("VERSION", ""), "size": int(f.get("SIZE", 0)),
                    "installed": int(f.get("INSTALLDATE", 0)), "aur": p in self.foreign}
                for p, f in self.packages.items() if p in packages}

    def stamp(self):
        return [mtime(self.db)]

    def locked(self, package):
        return ""

    def simulate(self, package):
        # --nosave (-n) conflicts with --print and only affects backup files during removal.
        code, out, err = run(["pacman", "-Rs", "--print", "--print-format", "%n", "--", package])
        if code:
            needed = sorted(set(re.findall(r"required by (\S+)", out + err)))
            return {"blocked": "needed", "detail": needed} if needed else {"blocked": "error", "detail": tail(err)}
        return {"removes": out.split()}

    def command(self, package):
        return ["pacman", "-Rns", "--noconfirm", package]


class Apt:
    kind = "apt"

    def owners(self, paths):
        out = run(["dpkg", "-S", "--"] + list(paths))[1] if paths else ""
        found = {}
        for line in out.splitlines():
            names, sep, path = line.partition(": /")
            if sep and not line.startswith("diversion"):
                found["/" + path] = names.split(",")[0].split(":")[0].strip()
        return found

    def info(self, packages):
        fmt = "${Package}\t${Version}\t${Installed-Size}\n"
        out = {}
        for line in run(["dpkg-query", "-W", "-f", fmt, "--"] + list(packages))[1].splitlines():
            name, version, size = (line.split("\t") + ["", ""])[:3]
            stamps = glob.glob(f"/var/lib/dpkg/info/{glob.escape(name)}.list") \
                + glob.glob(f"/var/lib/dpkg/info/{glob.escape(name)}:*.list")
            out[name] = {"version": version, "size": int(size or 0) * 1024,
                         "installed": int(os.path.getmtime(stamps[0])) if stamps else 0}
        return out

    def stamp(self):
        return [mtime("/var/lib/dpkg/status"), mtime("/var/lib/apt/extended_states")]

    def locked(self, package):
        return ""

    def simulate(self, package):
        code, out, err = run(["apt-get", "-s", "purge", "--auto-remove", "--", package])
        removes = list(dict.fromkeys(bare(m) for m in re.findall(r"^(?:Purg|Remv) (\S+)", out, re.M)))
        if code or package not in removes:
            return {"blocked": "error", "detail": tail(err or out)}
        return {"removes": removes}

    def command(self, package):
        return ["env", "DEBIAN_FRONTEND=noninteractive", "apt-get", "purge", "--auto-remove", "-y", package]


class Portage:
    kind = "portage"
    db = Path("/var/db/pkg")

    @functools.cached_property
    def files(self):
        """Owned paths a program can be recognised by; CONTENTS lists far more."""
        wanted = re.compile(r"^(?:obj|sym) (/(?:usr/share/applications|usr/(?:local/)?bin|opt)/.*)$", re.M)
        out = {}
        for contents in self.db.glob("*/*/CONTENTS"):
            atom = re.sub(r"-\d[^/]*$", "", str(contents.parent.relative_to(self.db)))
            for m in wanted.finditer(contents.read_text(errors="replace")):
                path = m[1]
                path = path.split(" -> ")[0] if " -> " in path else path.rsplit(" ", 2)[0]
                out[path] = (atom, contents.parent)
        return out

    def owners(self, paths):
        return {p: self.files[p][0] for p in paths if p in self.files}

    def info(self, packages):
        out = {}
        for atom, folder in set(self.files.values()):
            if atom in packages:
                size = folder / "SIZE"
                out[atom] = {"version": folder.name[len(atom.split("/")[1]) + 1:],
                             "size": int(size.read_text().strip() or 0) if size.exists() else 0,
                             "installed": int(folder.stat().st_mtime)}
        return out

    def stamp(self):
        return [mtime(p) for p in (self.db, "/var/lib/portage/world", *sorted(self.db.glob("*")))]

    def locked(self, package):
        return ""

    def simulate(self, package):
        code, out, err = run(["emerge", "--color=n", "--pretend", "--verbose", "--depclean", package], timeout=180)
        if re.search(r"^\s*selected: (?!none)\S", out, re.M) and code == 0:
            return {"removes": [package]}
        needed = sorted(set(re.findall(r"^\s{4,}(\S+/\S+) requires", out, re.M)))
        return {"blocked": "needed", "detail": needed} if needed else {"blocked": "error", "detail": tail(err or out)}

    def command(self, package):
        return ["emerge", "--ask=n", "--color=n", "--depclean", package]


def mtime(path):
    try:
        return os.stat(path).st_mtime_ns
    except OSError:
        return 0


def native_manager():
    if Path("/var/lib/pacman/local").is_dir() and shutil.which("pacman"):
        return Pacman()
    if shutil.which("emerge") and Path("/var/db/pkg").is_dir():
        return Portage()
    if shutil.which("dpkg-query") and shutil.which("apt-get") and Path("/var/lib/dpkg/status").exists():
        return Apt()
    if shutil.which("rpm"):
        return Rpm()
    return None


def tail(text, lines=6):
    return "\n".join([l for l in text.strip().splitlines() if l.strip()][-lines:])


# ── Flatpak, Snap, Nix ───────────────────────────────────────────────────────────

def parse_size(text):
    m = re.match(r"([\d.,]+)\s*([kMGT]?)i?B?", text.replace("\u00a0", " ").strip())
    if not m:
        return 0
    return int(float(m[1].replace(",", ".")) * 1000 ** " kMGT".index(m[2] or " "))


@functools.lru_cache(None)
def flatpaks():
    if not shutil.which("flatpak"):
        return {}
    out = {}
    columns = "application,installation,version,size,origin"
    for line in run(["flatpak", "list", "--app", f"--columns={columns}"])[1].splitlines():
        app, scope, version, size, origin = (line.split("\t") + [""] * 5)[:5]
        if scope not in ("user", "system") or app in out:
            continue
        base = DATA_HOME / "flatpak" if scope == "user" else Path("/var/lib/flatpak")
        folder = base / "app" / app
        active = folder / "current" / "active"
        out[app] = {"scope": scope, "version": version, "size": parse_size(size), "origin": origin,
                    "path": str(folder),
                    "installed": int(os.lstat(active).st_mtime) if os.path.lexists(active) else 0}
    return out


@functools.lru_cache(None)
def nix_elements():
    """[(name to remove it by, store paths)] of the user's own profile."""
    manifest = HOME / ".nix-profile" / "manifest.json"
    if manifest.exists():
        try:
            elements = json.loads(manifest.read_text()).get("elements", [])
        except (OSError, ValueError):
            return ()
        if isinstance(elements, dict):
            return tuple(("profile", name, tuple(e.get("storePaths", []))) for name, e in elements.items())
        return tuple(("profile", str(i), tuple(e.get("storePaths", []))) for i, e in enumerate(elements))
    found = []
    for line in run(["nix-env", "-q", "--out-path"])[1].splitlines():
        name, _, paths = line.partition(" ")
        found.append(("env", name, tuple(p.split("=")[-1] for p in paths.strip().split(";") if p)))
    return tuple(found)


# ── What each entry is ───────────────────────────────────────────────────────────

def own_folder(exe, names):
    """The folder that is the program, or "" when only the file is.

    The folder has to be called like the program: ~/projects/bin/tool must never offer
    ~/projects.
    """
    keys = [k for k in (norm(n) for n in names) if len(k) >= 3]

    def matches(folder):
        name = norm(folder.name)
        return len(name) >= 3 and any(k in name or (len(name) >= 4 and name in k) for k in keys)

    exe = Path(exe)
    if within(exe, "/opt"):
        top = Path("/opt") / exe.relative_to("/opt").parts[0]
        return str(top) if top != exe and not top.is_symlink() else ""
    if not within(exe, HOME):
        return ""
    shared = {os.path.normpath(HOME / rel) for rel in SHARED_HOME}
    folder = exe.parent
    if folder.name in ("bin", "usr") and str(folder) not in shared:
        folder = folder.parent

    def usable(candidate):
        path = str(candidate)
        return (within(path, HOME) and path not in shared and matches(candidate)
                and not candidate.is_symlink() and not (candidate / ".git").exists()
                and not any(within(s, path) for s in shared))

    if not usable(folder):
        return ""
    # Archives unpack as name/name-1.2: take the outer one while it holds nothing else.
    while usable(folder.parent) and len(os.listdir(folder.parent)) == 1:
        folder = folder.parent
    return str(folder)


def host_arguments(entry):
    """What an entry passes to a program that is not its own: a URL, a web app id, a game."""
    return [a for a in entry.args[1:] if not a.startswith("-") or re.match(r"--(app|app-id|profile-directory)=", a)]


class Catalog:
    def __init__(self, cached=True):
        self.cached = cached    # a removal always asks the package manager again
        self.native = native_manager()
        self.entries = scan_entries()
        self.programs = {}
        self._classify()

    def _classify(self):
        every = [e for entry in self.entries.values() for e in (entry, *entry.shadows)]
        system_files = {e.path for e in every if not within(e.path, HOME) and "/flatpak/" not in e.path}
        exes = {p for e in every if e.exe for p in (e.exe, os.path.realpath(e.exe)) if not within(p, HOME)}
        self.owned = self._ownership(sorted(system_files | exes))
        self.shipped = {self.owned[p] for p in system_files if p in self.owned}

        for entry in self.entries.values():
            if not is_visible(entry):
                continue
            found = self._identify(entry)
            package = found.get("package", "")
            if package and found["kind"] == self.native_kind and is_protected(package):
                continue
            key = f"{found['kind']}:{found['id']}"
            program = self.programs.setdefault(key, {"key": key, "entries": [], **found})
            program["entries"].append(entry)

        packages = {p["package"] for p in self.programs.values() if p.get("package") and p["kind"] == self.native_kind}
        self.info = self.native.info(packages) if packages else {}
        for program in self.programs.values():
            self._describe(program)

    def _ownership(self, paths):
        """{path: package}, kept until a package changes."""
        if not self.native:
            return {}
        stamp = [self.native.kind, self.native.stamp(), paths]
        if self.cached:
            try:
                saved = json.loads(OWNERS_CACHE.read_text())
                if saved["stamp"] == stamp:
                    return saved["owned"]
            except (OSError, ValueError, KeyError, TypeError):
                pass
        owned = self.native.owners(paths)
        try:
            OWNERS_CACHE.parent.mkdir(parents=True, exist_ok=True)
            fresh = OWNERS_CACHE.with_suffix(f".{os.getpid()}")
            fresh.write_text(json.dumps({"stamp": stamp, "owned": owned}))
            os.replace(fresh, OWNERS_CACHE)
        except OSError:
            pass
        return owned

    @property
    def native_kind(self):
        return self.native.kind if self.native else ""

    def _owner(self, entry):
        """The package behind an entry, or "" when removing it would remove something else."""
        for e in (entry, *entry.shadows):
            if e.path in self.owned:
                return self.owned[e.path]
        name = os.path.basename(entry.args[0])
        if not entry.exe or name in HOSTS or host_arguments(entry):
            return ""
        real = os.path.realpath(entry.exe)
        package = self.owned.get(entry.exe) or self.owned.get(real, "")
        return package if package in self.shipped or within(real, "/opt") else ""

    def _identify(self, entry):
        stack = (entry, *entry.shadows)
        flat = entry.get("X-Flatpak")
        if not flat and entry.id in flatpaks() and any("/flatpak/exports/" in e.path for e in stack):
            flat = entry.id
        if flat in flatpaks():
            return {"kind": "flatpak", "id": flat, "package": flat}
        for e in stack:
            if e.path.startswith("/var/lib/snapd/"):
                snap = e.get("X-SnapInstanceName") or e.id.split("_")[0]
                return {"kind": "snap", "id": snap, "package": snap}

        package = self._owner(entry)
        if package:
            return {"kind": self.native_kind, "id": package, "package": package}

        for e in stack:
            for real in (os.path.realpath(e.path), os.path.realpath(e.exe) if e.exe else ""):
                m = re.match(r"/nix/store/[a-z0-9]{32}-([^/]+)", real)
                if m:
                    return {"kind": "nix", "id": m[1], "package": m[1], "store": m[0]}

        joined = " ".join(entry.args)
        game = re.search(r"steam://rungameid/(\d+)", joined)
        if game:
            return {"kind": "steam", "id": game[1]}
        web = re.search(r"--app(?:-id)?=(\S+)", joined)
        if web:
            return {"kind": "webapp", "id": web[1]}

        exe = entry.exe
        real = os.path.realpath(exe) if exe else ""
        if exe and os.path.isfile(real) and os.path.basename(exe) not in HOSTS and exe not in self.owned \
                and real not in self.owned:
            if real.lower().endswith(".appimage"):
                return {"kind": "appimage", "id": real}
            if any(within(real, base) for base in (HOME, "/opt", "/usr/local")):
                return {"kind": "manual", "id": real}
        return {"kind": "shortcut", "id": entry.id}

    def _describe(self, program):
        entries = program["entries"]
        package = norm(program.get("package", ""))
        # LibreOffice Writer also ships startcenter: the entry called like the package leads.
        entries.sort(key=lambda e: (norm(e.id) != package, package not in norm(e.id), len(e.local("Name")), e.id))
        lead = entries[0]
        kind = program["kind"]
        # A bundle of small tools (wine-desktop) is not any one of them.
        bundle = len(entries) > 2 and package not in norm(lead.id)
        info = {}
        path = lead.exe
        locked = ""
        if kind == self.native_kind:
            info = self.info.get(program["package"], {})
            locked = self.native.locked(program["package"])
            # `gapplication launch …` or a jar: the command belongs to something else.
            if self.owned.get(lead.exe, "") != program["package"] and not within(os.path.realpath(path), "/opt"):
                path = lead.path
        elif kind == "flatpak":
            info = flatpaks()[program["id"]]
            path = info["path"]
        elif kind == "snap":
            path = f"/snap/{program['id']}"
            blobs = sorted(glob.glob(f"/var/lib/snapd/snaps/{glob.escape(program['id'])}_*.snap"), key=os.path.getmtime)
            info = {"size": os.path.getsize(blobs[-1]), "installed": int(os.path.getmtime(blobs[-1]))} if blobs else {}
        elif kind == "nix":
            path = program["store"]
            if not any(program["store"] in paths for _, _, paths in nix_elements()):
                locked = "declared"
        elif kind == "appimage":
            path = program["id"]
            st = os.stat(path)
            info = {"size": st.st_size, "installed": int(st.st_mtime), "version": lead.get("X-AppImage-Version")}
        elif kind == "manual":
            names = [Path(program["id"]).stem, lead.local("Name")]
            path = own_folder(program["id"], names) or program["id"]
            info = {"installed": int(os.stat(path).st_mtime)}
            if os.path.isfile(path):
                info["size"] = os.path.getsize(path)
        else:
            path = lead.path
            info = {"installed": int(os.stat(path).st_mtime)}
        program.update(
            name=program["package"] if bundle and package else lead.local("Name") or lead.id, comment=lead.local("Comment") or lead.local("GenericName"),
            icon=lead.get("Icon"), version=str(info.get("version") or ""), size=int(info.get("size") or 0),
            installed=int(info.get("installed") or 0), path=path or lead.path, locked=locked,
            origin="aur" if info.get("aur") else info.get("origin", ""), scope=info.get("scope", ""))

    def public(self, program):
        hidden = {"entries", "id", "store"}
        return {**{k: v for k, v in program.items() if k not in hidden},
                "desktopIds": [e.id for e in program["entries"]],
                "also": [e.local("Name") for e in program["entries"] if e.local("Name") != program["name"]]}

    def find(self, key):
        program = self.programs.get(key)
        if not program:
            raise SystemExit(json.dumps({"type": "done", "ok": False, "blocked": "missing", "detail": key}))
        return program

    # ── Files ────────────────────────────────────────────────────────────────────

    def own_files(self, program):
        """Files that are the program, or that would leave a dead launcher behind."""
        files = []
        kind = program["kind"]
        for entry in program["entries"]:
            # A copy in the home folder outlives the package and keeps the icon in the launcher.
            files += [e.path for e in (entry, *entry.shadows) if within(e.path, HOME) and "/flatpak/" not in e.path]
            autostart = CONFIG_HOME / "autostart" / f"{entry.id}.desktop"
            if autostart.exists():
                files.append(str(autostart))
        if kind in ("appimage", "manual"):
            files.append(program["path"])
            for entry in program["entries"]:
                if entry.exe and os.path.islink(entry.exe) and not within(entry.exe, program["path"]):
                    files.append(entry.exe)
        if kind in ("appimage", "manual", "shortcut", "webapp"):
            files += [e.path for entry in program["entries"] for e in (entry, *entry.shadows)
                      if e.path not in self.owned and "/flatpak/" not in e.path]
            files += self._icons(program)
        return [f for f in dict.fromkeys(files) if os.path.lexists(f)]

    def _icons(self, program):
        mine = {e.get("Icon") for e in program["entries"]} - {""}
        others = {e.get("Icon") for e in self.entries.values() if e not in program["entries"]}
        found = []
        for icon in mine - others:
            if icon.startswith("/"):
                if within(icon, DATA_HOME / "icons") or within(icon, DATA_HOME / "pixmaps"):
                    found.append(icon)
                continue
            if "/" in icon:
                continue
            for pattern in ("icons/hicolor/*/apps", "icons", "pixmaps"):
                for ext in ("png", "svg", "xpm"):
                    found += glob.glob(str(DATA_HOME / pattern / f"{glob.escape(icon)}.{ext}"))
        return found

    def tokens(self, program):
        words = {program.get("package", "").rsplit("/", 1)[-1]}
        for entry in program["entries"]:
            words |= {entry.id, entry.local("Name"), entry.get("Name"), entry.get("StartupWMClass")}
            if entry.exe and os.path.basename(entry.args[0]) not in HOSTS:
                words.add(re.sub(r"\.appimage$", "", os.path.basename(entry.exe), flags=re.I))
        return {norm(w) for w in words if len(norm(w)) >= 3}

    def leftovers(self, program):
        """Settings, data and caches under the program's own name. The user confirms each one."""
        kind = program["kind"]
        if kind == "flatpak":
            found = [(HOME / ".var/app" / program["id"], "data")]
        elif kind in ("snap", "steam", "webapp", "shortcut"):
            found = []      # snapd and Steam clear their own; a shortcut's program stays
        else:
            mine = self.tokens(program)
            taken = set()
            for other in self.programs.values():
                if other is not program and other["kind"] not in ("flatpak", "snap", "steam", "webapp"):
                    taken |= self.tokens(other)
            mine = {t for t in mine - taken if t not in {norm(n) for n in NEVER_LEFTOVER}}
            found = []
            for base, what in ((CONFIG_HOME, "config"), (DATA_HOME, "data"), (STATE_HOME, "data"), (CACHE_HOME, "cache")):
                found += [(p, what) for p in children(base) if norm(re.sub(r"\.(conf|ini|json|toml)$", "", p.name)) in mine]
            found += [(p, "data") for p in children(HOME) if p.name.startswith(".") and norm(p.name) in mine]
            known = {norm(k): v for k, v in KNOWN_DATA.items()}
            for token in mine:
                found += [(HOME / rel, what) for rel, what in known.get(token, [])]
            if program.get("origin") == "aur":
                found += [(CACHE_HOME / rel / program["package"], "cache") for rel in ("yay", "paru/clone")]
        gone = self.own_files(program)
        rows, seen = [], set()
        for path, what in found:
            text = str(path)
            if text in seen or text in gone or not os.path.lexists(text) or not within(text, HOME) \
                    or any(within(g, text) for g in gone):
                continue
            seen.add(text)
            rows.append({"path": text, "kind": what, "size": disk_usage(text)})
        return sorted(rows, key=lambda r: -r["size"])

    # ── Plan and removal ─────────────────────────────────────────────────────────

    def plan(self, program):
        kind = program["kind"]
        removes, blocked, detail = [], program["locked"], ""
        if not blocked and kind == self.native_kind:
            result = self.native.simulate(program["package"])
            removes, blocked, detail = result.get("removes", []), result.get("blocked", ""), result.get("detail", "")
            essential = [p for p in removes if is_protected(p)]
            if essential:
                blocked, detail = "protected", essential
        files = self.own_files(program)
        if not blocked and kind == "manual":
            # Another program living in the same folder would go with it.
            sharing = [p["name"] for p in self.programs.values() if p is not program
                       and any(e.exe and within(os.path.realpath(e.exe), program["path"]) for e in p["entries"])]
            if sharing:
                blocked, detail = "shared", sharing
        root_files = [f for f in files if not removable_by_user(f)]
        if not blocked and any(not root_allowed(f) for f in root_files):
            blocked, detail = "error", "\n".join(f for f in root_files if not root_allowed(f))
        token = hashlib.sha256(json.dumps([program["key"], sorted(removes), sorted(files)]).encode()).hexdigest()[:16]
        return {
            "type": "plan", "key": program["key"], "blocked": blocked, "detail": detail,
            "removes": [p for p in removes if p != program.get("package")],
            "files": [{"path": f, "size": disk_usage(f), "root": f in root_files} for f in files],
            "leftovers": [] if blocked else self.leftovers(program),
            "needsPassword": kind in (self.native_kind, "snap") or bool(root_files)
            or (kind == "flatpak" and program["scope"] == "system"),
            "handoff": kind == "steam", "token": token,
        }

    def command(self, program, purge):
        kind, ident = program["kind"], program["id"]
        if kind == self.native_kind:
            return ["pkexec", *self.native.command(program["package"])]
        if kind == "flatpak":
            return ["flatpak", "uninstall", f"--{program['scope']}", "--app", "-y", "--noninteractive", ident]
        if kind == "snap":
            return ["pkexec", "snap", "remove", *(["--purge"] if purge else []), ident]
        if kind == "nix":
            how, name, _ = next(e for e in nix_elements() if program["store"] in e[2])
            if how == "env":
                return ["nix-env", "-e", name]
            return ["nix", "--extra-experimental-features", "nix-command flakes", "profile", "remove", name]
        return None


def children(folder):
    try:
        return list(Path(folder).iterdir())
    except OSError:
        return []


def removable_by_user(path):
    if not os.access(os.path.dirname(path), os.W_OK):
        return False
    return within(path, HOME) or os.lstat(path).st_uid == os.getuid()


def root_allowed(path):
    """The only places a file is ever deleted from as root, and never one of these folders itself."""
    if os.path.normpath(path) != path:
        return False
    if within(path, "/opt"):
        return True
    return os.path.dirname(path) in ("/usr/local/bin", "/usr/local/sbin", "/usr/local/share/applications",
                                     "/usr/share/applications", "/usr/share/pixmaps")


# ── Removal ──────────────────────────────────────────────────────────────────────

def run_logged(cmd, log):
    """Runs detached into a file: closing the app cannot cut a package transaction in half."""
    log.write(f"$ {shlex.join(cmd)}\n")
    log.flush()
    start = log.tell()
    try:
        code = subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=log, stderr=log, env=ENV,
                                start_new_session=True).wait()
    except FileNotFoundError as e:
        return 127, str(e)
    log.flush()
    with open(log.name, encoding="utf-8", errors="replace") as fh:
        fh.seek(start)
        return code, tail(fh.read())


def discard(path, what):
    """True when the path is gone. Caches are deleted, everything else can come back."""
    if not within(path, HOME) and not removable_by_user(path):
        return False
    try:
        if os.path.islink(path):
            os.unlink(path)
        elif what == "cache" and os.path.isdir(path):
            shutil.rmtree(path)
        elif run(["gio", "trash", "--", path], timeout=300)[0] != 0:
            return False
    except OSError:
        return False
    return not os.path.lexists(path)


def uninstall(catalog, program, token, chosen):
    plan = catalog.plan(program)
    if plan["blocked"]:
        return {"ok": False, "blocked": plan["blocked"], "detail": plan["detail"]}
    if plan["token"] != token:
        return {"ok": False, "blocked": "changed", "detail": ""}
    if plan["handoff"]:
        subprocess.Popen(["steam", f"steam://uninstall/{program['id']}"], stdin=subprocess.DEVNULL,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        return {"ok": True, "handoff": True}

    leftovers = [r for r in plan["leftovers"] if r["path"] in chosen]
    LOG_PATH.parent.mkdir(parents=True, exist_ok=True)
    with open(LOG_PATH, "w+", encoding="utf-8") as log:
        def privileged(cmd):
            code, text = run_logged(cmd, log)
            if code == 0:
                return None
            # pkexec: 126 is a dismissed prompt, 127 a refused one.
            cancelled = cmd[0] == "pkexec" and code in (126, 127) or "Request dismissed" in text
            return {"ok": False, "blocked": "cancelled" if cancelled else "error", "detail": text}

        emit({"type": "step", "step": "remove"})
        cmd = catalog.command(program, purge=bool(chosen) or program["kind"] == "snap")
        failure = privileged(cmd) if cmd else None
        if failure:
            return failure
        root_files = [f["path"] for f in plan["files"] if f["root"] and os.path.lexists(f["path"])]
        if root_files:
            failure = privileged(["pkexec", "rm", "-rf", "--", *root_files])
            if failure:
                return failure

        emit({"type": "step", "step": "clean"})
        kept = [f["path"] for f in plan["files"]
                if not f["root"] and os.path.lexists(f["path"]) and not discard(f["path"], "file")]
        if kept and program["kind"] in ("appimage", "manual", "shortcut", "webapp"):
            return {"ok": False, "blocked": "error", "detail": "\n".join(kept)}
        kept += [r["path"] for r in leftovers if os.path.lexists(r["path"]) and not discard(r["path"], r["kind"])]
        if program["kind"] == "flatpak":
            run_logged(["flatpak", "uninstall", f"--{program['scope']}", "--unused", "-y", "--noninteractive"], log)
        if shutil.which("update-desktop-database") and LOCAL_APPS.is_dir():
            run_logged(["update-desktop-database", "-q", str(LOCAL_APPS)], log)
    return {"ok": True, "kept": kept, "freed": program["size"] + sum(r["size"] for r in leftovers)}


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = parser.add_subparsers(dest="action", required=True)
    sub.add_parser("list")
    sub.add_parser("plan").add_argument("key")
    remove = sub.add_parser("uninstall")
    remove.add_argument("key")
    remove.add_argument("--token", required=True)
    remove.add_argument("--leftover", action="append", default=[])
    args = parser.parse_args()

    catalog = Catalog(cached=args.action != "uninstall")
    if args.action == "list":
        programs = sorted(catalog.programs.values(), key=lambda p: p["name"].lower())
        emit({"type": "programs", "manager": catalog.native_kind, "programs": [catalog.public(p) for p in programs]})
        sizes = {p["key"]: disk_usage(p["path"]) for p in programs if p["kind"] == "manual" and os.path.isdir(p["path"])}
        emit({"type": "sizes", "sizes": sizes})
        return
    program = catalog.find(args.key)
    if args.action == "plan":
        emit(catalog.plan(program))
        return
    # The window going away must not stop a removal that has already begun.
    for sig in (signal.SIGTERM, signal.SIGHUP, signal.SIGPIPE):
        signal.signal(sig, signal.SIG_IGN)
    emit({"type": "done", "key": args.key, **uninstall(catalog, program, args.token, set(args.leftover))})


if __name__ == "__main__":
    main()
