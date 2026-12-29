"""Install commands for the mixer's dependencies, per distribution (stdlib only).

The daemon sends the result with its dependency report. The Music app shows the
command of the detected distribution first and lets the user pick another one.
"""

from __future__ import annotations

import os
import shutil
import sys
from pathlib import Path
from typing import Any

# Package of each dependency. None: not packaged under a stable name, so it is left out.
# Debian and openSUSE number the Rubber Band library by version; the CLI package brings the right one.
_FAMILIES: tuple[dict[str, Any], ...] = (
    {"id": "fedora", "label": "Fedora", "like": ("fedora",), "bin": "dnf",
     "cmd": "{root} dnf install {pkgs}",
     "pkgs": {"numpy": "python3-numpy", "scipy": "python3-scipy", "ffmpeg": "ffmpeg-free",
              "libpulse": "pulseaudio-libs", "rubberband": "rubberband-libs"}},
    {"id": "arch", "label": "Arch", "like": ("arch", "archlinux"), "bin": "pacman",
     "cmd": "{root} pacman -S --needed {pkgs}",
     "pkgs": {"numpy": "python-numpy", "scipy": "python-scipy", "ffmpeg": "ffmpeg",
              "libpulse": "libpulse", "rubberband": "rubberband"}},
    {"id": "debian", "label": "Debian / Ubuntu", "like": ("debian", "ubuntu"), "bin": "apt",
     "cmd": "{root} apt install {pkgs}",
     "pkgs": {"numpy": "python3-numpy", "scipy": "python3-scipy", "ffmpeg": "ffmpeg",
              "libpulse": "libpulse0", "rubberband": "rubberband-cli"}},
    {"id": "opensuse", "label": "openSUSE", "like": ("opensuse", "suse", "opensuse-tumbleweed"), "bin": "zypper",
     "cmd": "{root} zypper install {pkgs}",
     "pkgs": {"numpy": "python3-numpy", "scipy": "python3-scipy", "ffmpeg": "ffmpeg",
              "libpulse": "libpulse0", "rubberband": "rubberband-cli"}},
    {"id": "nixos", "label": "NixOS", "like": ("nixos",), "bin": "nixos-rebuild", "kind": "config",
     "pkgs": {"numpy": "p.numpy", "scipy": "p.scipy", "ffmpeg": "ffmpeg", "libpulse": "libpulseaudio",
              "rubberband": None}},
    {"id": "gentoo", "label": "Gentoo", "like": ("gentoo",), "bin": "emerge",
     "cmd": "{root} emerge --ask --noreplace {pkgs}",
     "pkgs": {"numpy": "dev-python/numpy", "scipy": "dev-python/scipy", "ffmpeg": "media-video/ffmpeg",
              "libpulse": "media-libs/libpulse", "rubberband": "media-libs/rubberband"}},
    {"id": "void", "label": "Void", "like": ("void",), "bin": "xbps-install",
     "cmd": "{root} xbps-install -S {pkgs}",
     "pkgs": {"numpy": "python3-numpy", "scipy": "python3-scipy", "ffmpeg": "ffmpeg",
              "libpulse": "libpulseaudio", "rubberband": "librubberband"}},
    {"id": "alpine", "label": "Alpine", "like": ("alpine",), "bin": "apk",
     "cmd": "{root} apk add {pkgs}",
     "pkgs": {"numpy": "py3-numpy", "scipy": "py3-scipy", "ffmpeg": "ffmpeg",
              "libpulse": "libpulse", "rubberband": "rubberband-libs"}},
    {"id": "rhel", "label": "RHEL / CentOS", "like": ("rhel", "centos"), "bin": "",
     "cmd": "{root} dnf install epel-release && {root} dnf install {pkgs}",
     "pkgs": {"numpy": "python3-numpy", "scipy": "python3-scipy", "ffmpeg": "ffmpeg-free",
              "libpulse": "pulseaudio-libs", "rubberband": None}},
    {"id": "fedora-atomic", "label": "Fedora Atomic", "like": (), "bin": "", "kind": "restart",
     "cmd": "{root} rpm-ostree install {pkgs}",
     "pkgs": {"numpy": "python3-numpy", "scipy": "python3-scipy", "ffmpeg": "ffmpeg-free",
              "libpulse": "pulseaudio-libs", "rubberband": "rubberband-libs"}},
)


def read_os_release(path: Path = Path("/etc/os-release")) -> dict[str, str]:
    fields: dict[str, str] = {}
    try:
        for line in path.read_text(encoding="utf-8").splitlines():
            key, sep, value = line.partition("=")
            if sep:
                fields[key.strip()] = value.strip().strip("\"'")
    except (OSError, UnicodeDecodeError):
        pass
    return fields


def detect_family(fields: dict[str, str], ostree: bool, which=shutil.which) -> str:
    """Family id, or "" when nothing matches. The distro's own ID wins over what it derives from."""
    order = [fields.get("ID", "").lower(), *fields.get("ID_LIKE", "").lower().split()]
    found = ""
    for name in filter(None, order):
        found = next((f["id"] for f in _FAMILIES if name in f["like"] or name.split("-")[0] in f["like"]), "")
        if found:
            break
    # Rocky and Alma list "rhel centos fedora"; without EPEL they lack ffmpeg.
    if found == "fedora" and order[0] != "fedora" and "rhel" in order:
        found = "rhel"
    if not found:
        found = next((f["id"] for f in _FAMILIES if f["bin"] and which(f["bin"])), "")
    if ostree and found == "fedora":
        found = "fedora-atomic"
    return found


def _nix_config(needed: list[str]) -> str:
    python = [n for n in ("numpy", "scipy") if n in needed]
    items = [f"(python3.withPackages (p: [ {' '.join('p.' + n for n in python)} ]))"] if python else []
    items += [{"ffmpeg": "ffmpeg", "libpulse": "libpulseaudio"}[n] for n in needed if n in ("ffmpeg", "libpulse")]
    return f"environment.systemPackages = with pkgs; [ {' '.join(items)} ];"


def install_plan(
    missing_required: list[str],
    missing_optional: list[str] | None = None,
    *,
    fields: dict[str, str] | None = None,
    ostree: bool | None = None,
    which=shutil.which,
    python: str | None = None,
    python_prefix: str | None = None,
) -> dict[str, Any]:
    """{distro, distroName, options: [{id, label, command, kind, extras}]}, only with what is missing.

    kind says what happens next: "command" runs as is, "restart" needs a reboot,
    "config" is text for the system configuration.
    """
    fields = read_os_release() if fields is None else fields
    ostree = Path("/run/ostree-booted").exists() if ostree is None else ostree
    detected = detect_family(fields, ostree, which)
    needed = [n for n in missing_required if n in ("numpy", "scipy", "ffmpeg", "libpulse")]
    root = "doas" if not which("sudo") and which("doas") else "sudo"
    # A python3 from pyenv, conda or a venv does not see the distribution's packages.
    prefix = python_prefix or sys.prefix
    foreign = detected != "nixos" and not prefix.startswith("/usr")
    options = []
    for fam in _FAMILIES:
        mine = fam["id"] == detected
        names = list(needed)
        extras = [n for n in (missing_optional or []) if fam["pkgs"].get(n)]
        parts = []
        if fam["id"] == "nixos":
            parts.append(_nix_config(needed))
        else:
            pip = [n for n in names if n in ("numpy", "scipy")] if mine and foreign else []
            pkgs = [fam["pkgs"][n] for n in names + extras if n not in pip and fam["pkgs"].get(n)]
            if pkgs:
                parts.append(fam["cmd"].format(root=root if mine else "sudo", pkgs=" ".join(pkgs)))
            if pip:
                parts.append(f"{python or sys.executable} -m pip install {' '.join(pip)}")
        options.append({
            "id": fam["id"],
            "label": fam["label"],
            "command": " && ".join(parts) if needed else "",
            "kind": fam.get("kind", "command"),
            "extras": extras,
        })
    return {
        "distro": detected,
        "distroName": fields.get("NAME", "") if detected else fields.get("PRETTY_NAME", fields.get("NAME", "")),
        "options": options,
    }
