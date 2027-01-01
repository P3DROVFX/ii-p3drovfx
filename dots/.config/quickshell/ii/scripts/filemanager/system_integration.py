#!/usr/bin/env python3
"""
Expressive File Manager — Opt-in, 100% Reversible Linux Desktop Integration Manager (Phase 14B/C).

Every integration is strictly opt-in via explicit subcommands (exposed as toggles in SettingsView.qml)
and records the user's previous configuration so disabling any toggle cleanly reverts the system.

Subcommands:
  status
  install-desktop   | uninstall-desktop
  enable-default-fm | disable-default-fm
  enable-hypr-keybind | disable-hypr-keybind
  enable-portal [fallback] | disable-portal [fallback]
  set-portal-fallback <fallback>

Respects HOME, XDG_CONFIG_HOME, XDG_DATA_HOME, XDG_STATE_HOME, and II_FM_NO_RELOAD=1 (for tests).
"""

from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path
from typing import Any

SCRIPT_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPT_DIR.parent.parent
LAUNCH_SH = SCRIPT_DIR / "launch.sh"
FM1_SCRIPT = SCRIPT_DIR / "filemanager1_dbus.py"
PORTAL_SCRIPT = SCRIPT_DIR / "xdg_portal_filechooser.py"
ICON_SRC = REPO_ROOT / "assets" / "icons" / "ii-filemanager.svg"
ICON_TINTED = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state") / "quickshell/user/generated/apps/ii-filemanager.svg"

HOME = Path(os.environ.get("HOME", str(Path.home()))).expanduser()
XDG_CONFIG_HOME = Path(os.environ.get("XDG_CONFIG_HOME", str(HOME / ".config"))).expanduser()
XDG_DATA_HOME = Path(os.environ.get("XDG_DATA_HOME", str(HOME / ".local" / "share"))).expanduser()
XDG_STATE_HOME = Path(os.environ.get("XDG_STATE_HOME", str(HOME / ".local" / "state"))).expanduser()
LOCAL_BIN_DIR = HOME / ".local" / "bin"

STATE_FILE = XDG_STATE_HOME / "quickshell" / "user" / "apps" / "filemanager-integration.json"
BIN_LINK = LOCAL_BIN_DIR / "ii-filemanager"
DESKTOP_FILE = XDG_DATA_HOME / "applications" / "ii-filemanager.desktop"
ICON_DEST = XDG_DATA_HOME / "icons" / "hicolor" / "scalable" / "apps" / "ii-filemanager.svg"

DBUS_SERVICES_DIR = XDG_DATA_HOME / "dbus-1" / "services"
FM1_DBUS_SERVICE = DBUS_SERVICES_DIR / "org.freedesktop.FileManager1.service"
FM1_DBUS_BACKUP = DBUS_SERVICES_DIR / "org.freedesktop.FileManager1.service.ii-fm-backup"

PORTAL_DBUS_SERVICE = DBUS_SERVICES_DIR / "org.freedesktop.impl.portal.desktop.ii-filemanager.service"
USER_PORTALS_DIR = XDG_DATA_HOME / "xdg-desktop-portal" / "portals"
SYSTEM_PORTALS_DIR = Path("/usr/share/xdg-desktop-portal/portals")
USER_PORTAL_DESC = USER_PORTALS_DIR / "ii-filemanager.portal"
SYSTEMD_PORTAL_DROPIN_DIR = XDG_CONFIG_HOME / "systemd" / "user" / "xdg-desktop-portal.service.d"
SYSTEMD_PORTAL_DROPIN = SYSTEMD_PORTAL_DROPIN_DIR / "ii-filemanager.conf"
HYPR_PORTALS_CONF = XDG_CONFIG_HOME / "xdg-desktop-portal" / "hyprland-portals.conf"

HYPR_CUSTOM_DIR = XDG_CONFIG_HOME / "hypr" / "custom"
HYPR_VARS_LUA = HYPR_CUSTOM_DIR / "variables.lua"
HYPR_RULES_LUA = HYPR_CUSTOM_DIR / "rules.lua"

MANAGED_BEGIN = "-- >>> ii-filemanager:begin"
MANAGED_END = "-- <<< ii-filemanager:end"

NO_RELOAD = os.environ.get("II_FM_NO_RELOAD", "") == "1"


def _run(cmd: list[str], timeout: float = 5.0) -> tuple[int, str, str]:
    try:
        proc = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
        return proc.returncode, (proc.stdout or "").strip(), (proc.stderr or "").strip()
    except (OSError, subprocess.TimeoutExpired) as exc:
        return 127, "", str(exc)


def _load_state() -> dict[str, Any]:
    if not STATE_FILE.is_file():
        return {}
    try:
        data = json.loads(STATE_FILE.read_text(encoding="utf-8"))
        return data if isinstance(data, dict) else {}
    except Exception:
        return {}


def _save_state(data: dict[str, Any]) -> None:
    STATE_FILE.parent.mkdir(parents=True, exist_ok=True)
    tmp = STATE_FILE.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
    tmp.replace(STATE_FILE)


def _check_ii_shell_running() -> bool:
    if NO_RELOAD:
        return False
    rc, _, _ = _run(["qs", "-c", "ii", "ipc", "show"], timeout=1.5)
    return rc == 0


def _query_default_mime() -> str:
    rc, out, _ = _run(["xdg-mime", "query", "default", "inode/directory"], timeout=3.0)
    if rc == 0 and out:
        return out.splitlines()[0].strip()
    # Fallback parse of mimeapps.list for isolated test environments without xdg-mime DB
    mimeapps = XDG_CONFIG_HOME / "mimeapps.list"
    if mimeapps.is_file():
        in_default = False
        for line in mimeapps.read_text(encoding="utf-8", errors="replace").splitlines():
            s = line.strip()
            if s.startswith("["):
                in_default = s == "[Default Applications]"
            elif in_default and s.startswith("inode/directory="):
                return s.split("=", 1)[1].split(";")[0].strip()
    return ""


def _set_default_mime(desktop_id: str) -> None:
    if desktop_id:
        rc, _, _ = _run(["xdg-mime", "default", desktop_id, "inode/directory"], timeout=4.0)
        if rc == 0:
            return
    # Manual fallback update of $XDG_CONFIG_HOME/mimeapps.list
    mimeapps = XDG_CONFIG_HOME / "mimeapps.list"
    mimeapps.parent.mkdir(parents=True, exist_ok=True)
    lines = mimeapps.read_text(encoding="utf-8", errors="replace").splitlines() if mimeapps.is_file() else []
    out_lines: list[str] = []
    in_default = False
    found_section = False
    wrote_key = False
    for line in lines:
        s = line.strip()
        if s.startswith("["):
            if in_default and not wrote_key and desktop_id:
                out_lines.append(f"inode/directory={desktop_id}")
                wrote_key = True
            in_default = s == "[Default Applications]"
            if in_default:
                found_section = True
            out_lines.append(line)
            continue
        if in_default and s.startswith("inode/directory="):
            if desktop_id:
                out_lines.append(f"inode/directory={desktop_id}")
                wrote_key = True
            # if desktop_id is empty, drop the line
            continue
        out_lines.append(line)
    if in_default and not wrote_key and desktop_id:
        out_lines.append(f"inode/directory={desktop_id}")
        wrote_key = True
    if not found_section and desktop_id:
        if out_lines and out_lines[-1] != "":
            out_lines.append("")
        out_lines.append("[Default Applications]")
        out_lines.append(f"inode/directory={desktop_id}")
    mimeapps.write_text("\n".join(out_lines) + "\n", encoding="utf-8")


def _detect_available_portal_fallbacks() -> list[str]:
    found: list[str] = []
    if SYSTEM_PORTALS_DIR.is_dir():
        for p in sorted(SYSTEM_PORTALS_DIR.glob("*.portal")):
            name = p.stem
            if name in ("ii-filemanager", "hyprland"):
                continue
            try:
                txt = p.read_text(encoding="utf-8", errors="replace")
            except OSError:
                continue
            if "org.freedesktop.impl.portal.FileChooser" in txt:
                found.append(name)
    # Keep sensible order
    preferred_order = ["gnome", "gtk", "kde"]
    ordered = [x for x in preferred_order if x in found] + [x for x in found if x not in preferred_order]
    return ordered or ["gnome", "gtk"]


def _read_portal_filechooser_backend() -> str:
    if not HYPR_PORTALS_CONF.is_file():
        return ""
    for line in HYPR_PORTALS_CONF.read_text(encoding="utf-8", errors="replace").splitlines():
        s = line.strip()
        if s.startswith("#") or "=" not in s:
            continue
        k, v = [part.strip() for part in s.split("=", 1)]
        if k == "org.freedesktop.impl.portal.FileChooser":
            return v
    return ""


def _write_portal_filechooser_backend(backend: str) -> None:
    HYPR_PORTALS_CONF.parent.mkdir(parents=True, exist_ok=True)
    lines = HYPR_PORTALS_CONF.read_text(encoding="utf-8", errors="replace").splitlines() if HYPR_PORTALS_CONF.is_file() else ["[preferred]", "default = hyprland;gnome"]
    out: list[str] = []
    in_pref = False
    has_pref = False
    replaced = False
    for line in lines:
        s = line.strip()
        if s.startswith("["):
            if in_pref and not replaced and backend:
                out.append(f"org.freedesktop.impl.portal.FileChooser = {backend}")
                replaced = True
            in_pref = s.lower() == "[preferred]"
            if in_pref:
                has_pref = True
            out.append(line)
            continue
        if in_pref and "=" in s and not s.startswith("#"):
            k = s.split("=", 1)[0].strip()
            if k == "org.freedesktop.impl.portal.FileChooser":
                if backend:
                    out.append(f"org.freedesktop.impl.portal.FileChooser = {backend}")
                    replaced = True
                continue
        out.append(line)
    if in_pref and not replaced and backend:
        out.append(f"org.freedesktop.impl.portal.FileChooser = {backend}")
        replaced = True
    if not has_pref and backend:
        if out and out[-1] != "":
            out.append("")
        out.append("[preferred]")
        out.append(f"org.freedesktop.impl.portal.FileChooser = {backend}")
    HYPR_PORTALS_CONF.write_text("\n".join(out) + "\n", encoding="utf-8")


def _has_managed_block(path: Path) -> bool:
    if not path.is_file():
        return False
    txt = path.read_text(encoding="utf-8", errors="replace")
    return MANAGED_BEGIN in txt and MANAGED_END in txt


def _set_managed_block(path: Path, body_lines: list[str]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    orig = path.read_text(encoding="utf-8", errors="replace") if path.is_file() else ""
    cleaned = _strip_managed_block_text(orig)
    block = "\n".join([MANAGED_BEGIN, *body_lines, MANAGED_END]) + "\n"
    if cleaned and not cleaned.endswith("\n"):
        cleaned += "\n"
    if cleaned and not cleaned.endswith("\n\n"):
        cleaned += "\n"
    path.write_text(cleaned + block, encoding="utf-8")


def _strip_managed_block_text(text: str) -> str:
    pattern = re.compile(
        r"\n?" + re.escape(MANAGED_BEGIN) + r".*?" + re.escape(MANAGED_END) + r"\n?",
        re.DOTALL,
    )
    cleaned = pattern.sub("\n", text)
    cleaned = re.sub(r"\n{3,}", "\n\n", cleaned).rstrip()
    return (cleaned + "\n") if cleaned else ""


def _remove_managed_block(path: Path) -> None:
    if not path.is_file():
        return
    orig = path.read_text(encoding="utf-8", errors="replace")
    cleaned = _strip_managed_block_text(orig)
    path.write_text(cleaned, encoding="utf-8")


def _detect_hypr_filemanager_value() -> str:
    if not HYPR_VARS_LUA.is_file():
        return ""
    val = ""
    for line in HYPR_VARS_LUA.read_text(encoding="utf-8", errors="replace").splitlines():
        s = line.strip()
        if s.startswith("--"):
            continue
        m = re.match(r'^fileManager\s*=\s*["\'](.+?)["\']', s)
        if m:
            val = m.group(1)
    return val


def _reload_hyprland() -> None:
    if NO_RELOAD:
        return
    if os.environ.get("HYPRLAND_INSTANCE_SIGNATURE") and shutil.which("hyprctl"):
        _run(["hyprctl", "reload"], timeout=3.0)


def _restart_portal() -> tuple[bool, str]:
    if NO_RELOAD:
        return True, ""
    # Tell dbus-broker / dbus-daemon to rescan ~/.local/share/dbus-1/services
    # so newly written org.freedesktop.impl.portal.desktop.ii-filemanager.service is activatable.
    if shutil.which("dbus-send"):
        _run([
            "dbus-send", "--session", "--dest=org.freedesktop.DBus",
            "--type=method_call", "--print-reply",
            "/org/freedesktop/DBus", "org.freedesktop.DBus.ReloadConfig",
        ], timeout=3.0)
    elif shutil.which("busctl"):
        _run([
            "busctl", "--user", "call",
            "org.freedesktop.DBus", "/org/freedesktop/DBus",
            "org.freedesktop.DBus", "ReloadConfig",
        ], timeout=3.0)
    if not shutil.which("systemctl"):
        return False, "systemctl not found"
    _run(["systemctl", "--user", "daemon-reload"], timeout=5.0)
    rc, _, err = _run(["systemctl", "--user", "restart", "xdg-desktop-portal"], timeout=8.0)
    return rc == 0, err


def get_status() -> dict[str, Any]:
    state = _load_state()
    desktop_installed = DESKTOP_FILE.is_file()
    bin_installed = BIN_LINK.is_symlink() or BIN_LINK.is_file()
    current_mime = _query_default_mime()
    is_default_fm = current_mime == "ii-filemanager.desktop"
    fm1_installed = FM1_DBUS_SERVICE.is_file() and "filemanager1_dbus.py" in FM1_DBUS_SERVICE.read_text(encoding="utf-8", errors="replace")
    hypr_enabled = _has_managed_block(HYPR_VARS_LUA)
    hypr_cur = _detect_hypr_filemanager_value()
    portal_cur = _read_portal_filechooser_backend()
    portal_enabled = (
        portal_cur == "ii-filemanager"
        and PORTAL_DBUS_SERVICE.is_file()
        and USER_PORTAL_DESC.is_file()
        and SYSTEMD_PORTAL_DROPIN.is_file()
    )
    fallbacks = _detect_available_portal_fallbacks()
    saved_fallback = str(state.get("portalFallback") or "")
    if not saved_fallback or saved_fallback == "ii-filemanager":
        if portal_cur and portal_cur != "ii-filemanager":
            saved_fallback = portal_cur
        else:
            saved_fallback = fallbacks[0] if fallbacks else "gnome"

    return {
        "ok": True,
        "desktopInstalled": desktop_installed,
        "binInstalled": bin_installed,
        "desktopPath": str(DESKTOP_FILE),
        "binPath": str(BIN_LINK),
        "isDefaultFileManager": is_default_fm,
        "currentDefaultMime": current_mime,
        "savedPreviousMime": str(state.get("previousDefaultMime") or ""),
        "fileManager1Installed": fm1_installed,
        "hyprKeybindEnabled": hypr_enabled,
        "hyprCurrentFileManager": hypr_cur,
        "hyprConfigExists": HYPR_CUSTOM_DIR.is_dir(),
        "portalEnabled": portal_enabled,
        "portalCurrentBackend": portal_cur,
        "portalAvailableFallbacks": fallbacks,
        "portalSavedFallback": saved_fallback,
        "iiShellRunning": _check_ii_shell_running(),
    }


def _icon_name() -> str:
    """The user's appIcons.filemanager, else the bundled icon."""
    try:
        config = json.loads((XDG_CONFIG_HOME / "illogical-impulse" / "config.json").read_text())
        return str(config["appIcons"]["filemanager"]) or "ii-filemanager"
    except (OSError, ValueError, KeyError):
        return "ii-filemanager"


def install_desktop() -> dict[str, Any]:
    LOCAL_BIN_DIR.mkdir(parents=True, exist_ok=True)
    if BIN_LINK.is_symlink() or BIN_LINK.exists():
        BIN_LINK.unlink()
    BIN_LINK.symlink_to(LAUNCH_SH)

    # The one in the colours of the wallpaper once it was drawn; the bundled one until then.
    icon = next((i for i in (ICON_TINTED, ICON_SRC) if i.is_file()), None)
    if icon:
        ICON_DEST.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(icon, ICON_DEST)

    DESKTOP_FILE.parent.mkdir(parents=True, exist_ok=True)
    desktop_content = f"""[Desktop Entry]
Type=Application
Version=1.0
Name=Files
GenericName=File Manager
Comment=Expressive Material 3 file manager
Exec={BIN_LINK} %U
TryExec={BIN_LINK}
Icon={_icon_name()}
Terminal=false
Categories=System;FileTools;FileManager;Utility;
MimeType=inode/directory;
StartupNotify=true
StartupWMClass=org.quickshell
Actions=new-tab;home;downloads;spacelens;

[Desktop Action new-tab]
Name=New Tab
Exec={BIN_LINK} --new-tab

[Desktop Action home]
Name=Open Home Dashboard
Exec={BIN_LINK} home

[Desktop Action downloads]
Name=Open Downloads
Exec={BIN_LINK} downloads

[Desktop Action spacelens]
Name=Open Space Lens
Exec={BIN_LINK} spacelens
"""
    DESKTOP_FILE.write_text(desktop_content, encoding="utf-8")

    if not NO_RELOAD:
        if shutil.which("update-desktop-database"):
            _run(["update-desktop-database", str(DESKTOP_FILE.parent)], timeout=5.0)
        if shutil.which("gtk-update-icon-cache"):
            _run(["gtk-update-icon-cache", "-f", "-t", str(XDG_DATA_HOME / "icons" / "hicolor")], timeout=5.0)

    return {"ok": True, "message": "Desktop entry and ~/.local/bin/ii-filemanager installed", "status": get_status()}


def uninstall_desktop() -> dict[str, Any]:
    # Never leave inode/directory pointing to a removed .desktop file.
    if _query_default_mime() == "ii-filemanager.desktop":
        disable_default_fm()

    if DESKTOP_FILE.is_file():
        DESKTOP_FILE.unlink()
    if BIN_LINK.is_symlink():
        try:
            if BIN_LINK.resolve() == LAUNCH_SH.resolve():
                BIN_LINK.unlink()
        except OSError:
            BIN_LINK.unlink()
    if ICON_DEST.is_file():
        ICON_DEST.unlink()

    if not NO_RELOAD and shutil.which("update-desktop-database"):
        _run(["update-desktop-database", str(DESKTOP_FILE.parent)], timeout=5.0)

    return {"ok": True, "message": "Desktop entry removed", "status": get_status()}


def enable_default_fm() -> dict[str, Any]:
    if not DESKTOP_FILE.is_file():
        install_desktop()

    state = _load_state()
    cur = _query_default_mime()
    if cur and cur != "ii-filemanager.desktop":
        state["previousDefaultMime"] = cur
        _save_state(state)

    _set_default_mime("ii-filemanager.desktop")

    DBUS_SERVICES_DIR.mkdir(parents=True, exist_ok=True)
    if FM1_DBUS_SERVICE.is_file():
        existing = FM1_DBUS_SERVICE.read_text(encoding="utf-8", errors="replace")
        if "filemanager1_dbus.py" not in existing and not FM1_DBUS_BACKUP.is_file():
            shutil.copyfile(FM1_DBUS_SERVICE, FM1_DBUS_BACKUP)

    fm1_content = f"""[D-BUS Service]
Name=org.freedesktop.FileManager1
Exec=/usr/bin/env python3 {FM1_SCRIPT}
"""
    FM1_DBUS_SERVICE.write_text(fm1_content, encoding="utf-8")

    return {"ok": True, "message": "Set as default file manager & FileManager1 D-Bus handler", "status": get_status()}


def disable_default_fm() -> dict[str, Any]:
    state = _load_state()
    prev = str(state.get("previousDefaultMime") or "").strip()
    if prev == "ii-filemanager.desktop":
        prev = ""
    _set_default_mime(prev)

    if FM1_DBUS_BACKUP.is_file():
        FM1_DBUS_BACKUP.replace(FM1_DBUS_SERVICE)
    elif FM1_DBUS_SERVICE.is_file():
        txt = FM1_DBUS_SERVICE.read_text(encoding="utf-8", errors="replace")
        if "filemanager1_dbus.py" in txt:
            FM1_DBUS_SERVICE.unlink()

    if not NO_RELOAD and shutil.which("pkill"):
        _run(["pkill", "-f", str(FM1_SCRIPT)], timeout=2.0)

    restored_msg = f"Restored default file manager ({prev})" if prev else "Cleared default file manager override"
    return {"ok": True, "message": restored_msg, "status": get_status()}


def _sync_picker_window_rules(enable: bool) -> None:
    if not HYPR_CUSTOM_DIR.is_dir():
        return
    if enable:
        _set_managed_block(
            HYPR_RULES_LUA,
            [
                'hl.window_rule({ match = { title = "^(File Chooser — Files)$" }, float = true })',
                'hl.window_rule({ match = { title = "^(File Chooser — Files)$" }, center = true })',
            ],
        )
    else:
        _remove_managed_block(HYPR_RULES_LUA)


def enable_hypr_keybind() -> dict[str, Any]:
    if not HYPR_CUSTOM_DIR.is_dir():
        HYPR_CUSTOM_DIR.mkdir(parents=True, exist_ok=True)
    _set_managed_block(
        HYPR_VARS_LUA,
        [f'fileManager = "{LAUNCH_SH}"'],
    )
    _sync_picker_window_rules(True)
    _reload_hyprland()
    return {"ok": True, "message": "Hyprland Super + E bound to Expressive File Manager", "status": get_status()}


def disable_hypr_keybind() -> dict[str, Any]:
    _remove_managed_block(HYPR_VARS_LUA)
    # Keep picker window rules only if portal is still enabled
    if _read_portal_filechooser_backend() != "ii-filemanager":
        _sync_picker_window_rules(False)
    _reload_hyprland()
    return {"ok": True, "message": "Hyprland Super + E restored to previous fileManager", "status": get_status()}


def enable_portal(fallback_arg: str = "") -> dict[str, Any]:
    state = _load_state()
    cur_backend = _read_portal_filechooser_backend()
    if cur_backend and cur_backend != "ii-filemanager":
        state["portalFallback"] = fallback_arg or cur_backend
    elif fallback_arg and fallback_arg != "ii-filemanager":
        state["portalFallback"] = fallback_arg
    elif not state.get("portalFallback"):
        avail = _detect_available_portal_fallbacks()
        state["portalFallback"] = avail[0] if avail else "gnome"

    # Snapshot the user's current config, never one left over from an earlier cycle.
    # When our backend is already set, the existing snapshot is still the right one.
    if cur_backend != "ii-filemanager":
        if HYPR_PORTALS_CONF.is_file():
            state["portalOrigConf"] = HYPR_PORTALS_CONF.read_text(encoding="utf-8", errors="replace")
        else:
            state.pop("portalOrigConf", None)
    _save_state(state)

    # 1. D-Bus service activation file
    DBUS_SERVICES_DIR.mkdir(parents=True, exist_ok=True)
    PORTAL_DBUS_SERVICE.write_text(
        f"""[D-BUS Service]
Name=org.freedesktop.impl.portal.desktop.ii-filemanager
Exec=/usr/bin/env python3 {PORTAL_SCRIPT}
""",
        encoding="utf-8",
    )

    # 2. User-local portals directory (symlink all system .portal files + add ours)
    USER_PORTALS_DIR.mkdir(parents=True, exist_ok=True)
    if SYSTEM_PORTALS_DIR.is_dir():
        for src in SYSTEM_PORTALS_DIR.glob("*.portal"):
            if src.name == "ii-filemanager.portal":
                continue
            dst = USER_PORTALS_DIR / src.name
            if dst.is_symlink() or dst.exists():
                dst.unlink()
            dst.symlink_to(src)

    USER_PORTAL_DESC.write_text(
        """[portal]
DBusName=org.freedesktop.impl.portal.desktop.ii-filemanager
Interfaces=org.freedesktop.impl.portal.FileChooser;
UseIn=Hyprland;
""",
        encoding="utf-8",
    )

    # 3. Rootless systemd user drop-in pointing xdg-desktop-portal to USER_PORTALS_DIR
    SYSTEMD_PORTAL_DROPIN_DIR.mkdir(parents=True, exist_ok=True)
    SYSTEMD_PORTAL_DROPIN.write_text(
        f"""[Service]
Environment=XDG_DESKTOP_PORTAL_DIR={USER_PORTALS_DIR}
""",
        encoding="utf-8",
    )

    # 4. Update hyprland-portals.conf
    _write_portal_filechooser_backend("ii-filemanager")

    # 5. Ensure floating centered picker window rules on Hyprland
    _sync_picker_window_rules(True)
    _reload_hyprland()

    ok_restart, err = _restart_portal()
    msg = "XDG FileChooser portal enabled (rootless user override)"
    if not ok_restart and err:
        msg = f"Portal configured (restart xdg-desktop-portal manually: {err})"
    return {
        "ok": True,
        "message": msg,
        "portalRestartOk": ok_restart,
        "portalRestartError": err,
        "status": get_status(),
    }


def disable_portal(fallback_arg: str = "") -> dict[str, Any]:
    state = _load_state()
    fallback = fallback_arg.strip() or str(state.get("portalFallback") or "").strip()
    if not fallback or fallback == "ii-filemanager":
        avail = _detect_available_portal_fallbacks()
        fallback = avail[0] if avail else "gnome"

    if SYSTEMD_PORTAL_DROPIN.is_file():
        SYSTEMD_PORTAL_DROPIN.unlink()
    try:
        if SYSTEMD_PORTAL_DROPIN_DIR.is_dir() and not any(SYSTEMD_PORTAL_DROPIN_DIR.iterdir()):
            SYSTEMD_PORTAL_DROPIN_DIR.rmdir()
    except OSError:
        pass

    if USER_PORTAL_DESC.is_file():
        USER_PORTAL_DESC.unlink()
    if USER_PORTALS_DIR.is_dir():
        for child in list(USER_PORTALS_DIR.iterdir()):
            if child.is_symlink():
                child.unlink()
        try:
            if not any(USER_PORTALS_DIR.iterdir()):
                USER_PORTALS_DIR.rmdir()
        except OSError:
            pass

    if PORTAL_DBUS_SERVICE.is_file():
        PORTAL_DBUS_SERVICE.unlink()

    if fallback_arg.strip():
        _write_portal_filechooser_backend(fallback)
        state["portalFallback"] = fallback
        state.pop("portalOrigConf", None)
        _save_state(state)
    elif state.get("portalOrigConf"):
        HYPR_PORTALS_CONF.parent.mkdir(parents=True, exist_ok=True)
        HYPR_PORTALS_CONF.write_text(str(state["portalOrigConf"]), encoding="utf-8")
        state.pop("portalOrigConf", None)
        _save_state(state)
    else:
        _write_portal_filechooser_backend(fallback)

    if not _has_managed_block(HYPR_VARS_LUA):
        _sync_picker_window_rules(False)
        _reload_hyprland()

    if not NO_RELOAD and shutil.which("pkill"):
        _run(["pkill", "-f", str(PORTAL_SCRIPT)], timeout=2.0)

    ok_restart, err = _restart_portal()
    return {
        "ok": True,
        "message": f"XDG FileChooser portal reverted to {fallback}",
        "portalRestartOk": ok_restart,
        "portalRestartError": err,
        "status": get_status(),
    }


def set_portal_fallback(fallback: str) -> dict[str, Any]:
    clean = str(fallback or "").strip()
    if not clean or clean == "ii-filemanager":
        return {"ok": False, "error": "Invalid fallback portal name", "status": get_status()}
    state = _load_state()
    state["portalFallback"] = clean
    _save_state(state)
    # If portal is currently disabled, also update hyprland-portals.conf directly if user changed fallback
    if _read_portal_filechooser_backend() != "ii-filemanager" and HYPR_PORTALS_CONF.is_file():
        _write_portal_filechooser_backend(clean)
        _restart_portal()
    return {"ok": True, "message": f"Fallback portal set to {clean}", "status": get_status()}


def enable_all(fallback_arg: str = "") -> dict[str, Any]:
    errors: list[str] = []
    for label, fn, status_key in (
        ("default file manager", enable_default_fm, "isDefaultFileManager"),
        ("Super+E keybind", enable_hypr_keybind, "hyprKeybindEnabled"),
        ("file picker portal", lambda: enable_portal(fallback_arg), "portalEnabled"),
    ):
        try:
            r = fn()
            if not r.get("ok", True):
                errors.append(f"{label}: {r.get('error') or r.get('message') or 'failed'}")
            else:
                step_st = r.get("status") if isinstance(r.get("status"), dict) else get_status()
                if not step_st.get(status_key):
                    errors.append(f"{label}: change did not apply")
                elif r.get("portalRestartOk") is False:
                    err_detail = r.get("portalRestartError") or "restart failed"
                    errors.append(f"{label}: failed to restart xdg-desktop-portal ({err_detail})")
        except Exception as exc:
            errors.append(f"{label}: {exc}")
    st = get_status()
    if errors:
        return {"ok": False, "error": "; ".join(errors), "status": st}
    return {"ok": True, "message": "File Manager set as default (folders, portal and Super+E)", "status": st}


def disable_all(fallback_arg: str = "") -> dict[str, Any]:
    errors: list[str] = []
    before = get_status()
    # Only revert what is active: the disable steps rewrite the user's config even when
    # their integration was never enabled. A portal config that still names our backend
    # counts as active even if its other files are missing.
    portal_active = before["portalEnabled"] or before["portalCurrentBackend"] == "ii-filemanager"
    for label, fn, status_key, active in (
        ("file picker portal", lambda: disable_portal(fallback_arg), "portalEnabled", portal_active),
        ("Super+E keybind", disable_hypr_keybind, "hyprKeybindEnabled", before["hyprKeybindEnabled"]),
        ("default file manager", disable_default_fm, "isDefaultFileManager", before["isDefaultFileManager"]),
    ):
        if not active:
            continue
        try:
            r = fn()
            if not r.get("ok", True):
                errors.append(f"{label}: {r.get('error') or r.get('message') or 'failed'}")
            else:
                step_st = r.get("status") if isinstance(r.get("status"), dict) else get_status()
                if step_st.get(status_key):
                    errors.append(f"{label}: failed to restore previous setting")
                elif r.get("portalRestartOk") is False:
                    err_detail = r.get("portalRestartError") or "restart failed"
                    errors.append(f"{label}: failed to restart xdg-desktop-portal ({err_detail})")
        except Exception as exc:
            errors.append(f"{label}: {exc}")
    st = get_status()
    if errors:
        return {"ok": False, "error": "; ".join(errors), "status": st}
    return {"ok": True, "message": "Previous file manager defaults restored", "status": st}


def main() -> int:
    action = sys.argv[1] if len(sys.argv) > 1 else "status"
    arg = sys.argv[2] if len(sys.argv) > 2 else ""

    try:
        if action == "status":
            res = get_status()
        elif action == "install-desktop":
            res = install_desktop()
        elif action == "uninstall-desktop":
            res = uninstall_desktop()
        elif action == "enable-default-fm":
            res = enable_default_fm()
        elif action == "disable-default-fm":
            res = disable_default_fm()
        elif action == "enable-hypr-keybind":
            res = enable_hypr_keybind()
        elif action == "disable-hypr-keybind":
            res = disable_hypr_keybind()
        elif action == "enable-portal":
            res = enable_portal(arg)
        elif action == "disable-portal":
            res = disable_portal(arg)
        elif action == "enable-all":
            res = enable_all(arg)
        elif action == "disable-all":
            res = disable_all(arg)
        elif action == "set-portal-fallback":
            res = set_portal_fallback(arg)
        else:
            res = {"ok": False, "error": f"Unknown action: {action}"}
    except Exception as exc:
        res = {"ok": False, "error": str(exc)}

    print(json.dumps(res))
    return 0 if res.get("ok") else 1


if __name__ == "__main__":
    raise SystemExit(main())
