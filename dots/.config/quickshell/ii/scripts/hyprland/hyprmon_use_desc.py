#!/usr/bin/env python3
"""Rewrite HyprMon-generated monitor rules to use stable EDID `desc:` selectors.

On hybrid-GPU laptops (e.g. Intel i915 + NVIDIA nvidia-drm), DRM connector
names like `eDP-1` and `eDP-2` can flip between reboots depending on driver
probe order. `hyprmon -profile <name>` always writes volatile connector names
into `~/.config/hypr/hyprmon.lua` (or `hyprland.conf`), causing the panel to
miss its rule and fall back to `auto` placement on the next boot.

This helper rewrites `output = "<name>"` (Lua) and `monitor=<name>,...` (conf)
entries to `desc:<description>` whenever the monitor has a non-empty, unique,
syntax-safe EDID description. Monitors with identical descriptions (e.g. two
identical panels without distinct serials) keep their connector names.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
import tempfile
from collections import Counter
from pathlib import Path

LUA_OUTPUT_RE = re.compile(
    r'(\bhl\.monitor\s*\(\s*\{[^}\n]*\boutput\s*=\s*")([^"]+)(")'
)
CONF_MONITOR_RE = re.compile(r"^(\s*monitor\s*=\s*)([^,\s#]+)(,.*)$")


def sanitize_description(desc: object) -> str:
    if not isinstance(desc, str):
        return ""
    cleaned = desc.strip()
    if not cleaned:
        return ""
    if any(ch in cleaned for ch in ('"', "\n", "\r", ",")):
        return ""
    return cleaned


def build_desc_map(monitors: list[dict]) -> dict[str, str]:
    """Return {connector_name: 'desc:<description>'} for uniquely described monitors."""
    candidates: list[tuple[str, str]] = []
    for mon in monitors:
        if not isinstance(mon, dict):
            continue
        name = mon.get("name")
        if not isinstance(name, str) or not name.strip():
            continue
        desc = sanitize_description(mon.get("description", ""))
        if not desc:
            continue
        candidates.append((name.strip(), desc))

    counts = Counter(desc for _, desc in candidates)
    return {
        name: f"desc:{desc}"
        for name, desc in candidates
        if counts[desc] == 1
    }


def rewrite_lua_content(content: str, desc_map: dict[str, str]) -> tuple[str, bool]:
    changed = False

    def _replace(match: re.Match[str]) -> str:
        nonlocal changed
        prefix, output_name, suffix = match.groups()
        if output_name.startswith("desc:"):
            return match.group(0)
        replacement = desc_map.get(output_name)
        if not replacement:
            return match.group(0)
        changed = True
        return f"{prefix}{replacement}{suffix}"

    new_content = LUA_OUTPUT_RE.sub(_replace, content)
    return new_content, changed


def rewrite_conf_content(content: str, desc_map: dict[str, str]) -> tuple[str, bool]:
    changed = False
    out_lines: list[str] = []
    for line in content.splitlines(keepends=True):
        m = CONF_MONITOR_RE.match(line.rstrip("\r\n"))
        if m:
            prefix, output_name, rest = m.groups()
            if not output_name.startswith("desc:") and output_name in desc_map:
                ending = line[len(line.rstrip("\r\n")) :]
                out_lines.append(f"{prefix}{desc_map[output_name]}{rest}{ending}")
                changed = True
                continue
        out_lines.append(line)
    return "".join(out_lines), changed


def atomic_write(path: Path, content: str) -> None:
    mode = path.stat().st_mode & 0o777
    fd, tmp_path = tempfile.mkstemp(dir=str(path.parent), prefix=f".{path.name}.", suffix=".tmp")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(content)
        os.chmod(tmp_path, mode)
        os.replace(tmp_path, path)
    except Exception:
        try:
            os.unlink(tmp_path)
        except OSError:
            pass
        raise


def load_live_monitors() -> list[dict]:
    proc = subprocess.run(
        ["hyprctl", "monitors", "all", "-j"],
        capture_output=True,
        text=True,
        check=True,
    )
    data = json.loads(proc.stdout)
    return data if isinstance(data, list) else []


def rewrite_file(path: Path, desc_map: dict[str, str]) -> bool:
    if not path.is_file() or not desc_map:
        return False
    original = path.read_text(encoding="utf-8")
    if path.suffix == ".lua":
        updated, changed = rewrite_lua_content(original, desc_map)
    else:
        updated, changed = rewrite_conf_content(original, desc_map)
    if changed and updated != original:
        atomic_write(path, updated)
        return True
    return False


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--config",
        type=Path,
        default=Path.home() / ".config" / "hypr" / "hyprmon.lua",
        help="Path to the HyprMon-generated monitor config file.",
    )
    parser.add_argument(
        "--monitors-json",
        type=Path,
        default=None,
        help="Optional JSON file containing `hyprctl monitors all -j` output (for testing).",
    )
    args = parser.parse_args(argv)

    try:
        if args.monitors_json is not None:
            monitors = json.loads(args.monitors_json.read_text(encoding="utf-8"))
        else:
            monitors = load_live_monitors()
    except Exception as exc:
        print(f"[hyprmon_use_desc] failed to read monitors: {exc}", file=sys.stderr)
        return 0

    desc_map = build_desc_map(monitors)
    if not desc_map:
        return 0

    target = args.config
    if not target.is_file():
        return 0

    try:
        rewrite_file(target, desc_map)
    except Exception as exc:
        print(f"[hyprmon_use_desc] failed to rewrite {target}: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
