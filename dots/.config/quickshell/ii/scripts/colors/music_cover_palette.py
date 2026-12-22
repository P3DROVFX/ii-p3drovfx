#!/usr/bin/env python3
"""Generate an isolated Material 3 cover palette using Matugen.

Uses a temporary empty TOML config ([config] version_check = false, [templates])
with --dry-run -q -j hex so no user templates, hooks, or desktop files are read
or modified. Supports all shell color schemes including scheme-intense (same
chroma boost as scripts/colors/boost_surface_chroma.py) and falls back to
scheme-fidelity for auto/unknown values.
"""

from __future__ import annotations

import argparse
import importlib.util
import json
import os
import re
import subprocess
import sys
import tempfile

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))

ALLOWED_SCHEMES = (
    "scheme-content", "scheme-expressive", "scheme-fidelity", "scheme-fruit-salad",
    "scheme-intense", "scheme-monochrome", "scheme-neutral", "scheme-rainbow",
    "scheme-tonal-spot", "scheme-vibrant",
)
FALLBACK_SCHEME = "scheme-fidelity"

ROLES = (
    "background", "on_background", "surface", "surface_container_low",
    "surface_container", "surface_container_high", "surface_container_highest",
    "on_surface", "on_surface_variant", "outline", "outline_variant",
    "primary", "on_primary", "primary_container", "on_primary_container",
    "secondary", "on_secondary", "secondary_container", "on_secondary_container",
    "tertiary", "on_tertiary", "tertiary_container", "on_tertiary_container",
    "error", "on_error", "error_container", "on_error_container",
    "inverse_surface", "inverse_on_surface", "inverse_primary",
)

HEX_RE = re.compile(r"^#?([0-9a-fA-F]{6})$")
INTENSE_FACTORS = {"light": (10.0, 3.0), "dark": (7.0, 2.5)}


def normalize_hex(value: str) -> str:
    match = HEX_RE.match((value or "").strip())
    if not match:
        raise ValueError(f"Invalid hex color: {value!r}")
    return f"#{match.group(1).lower()}"


def normalize_scheme(value: str) -> str:
    scheme = (value or "").strip().lower()
    return scheme if scheme in ALLOWED_SCHEMES else FALLBACK_SCHEME


def _extract_mode_colors(dump_colors: dict, mode: str) -> dict[str, str]:
    out: dict[str, str] = {}
    for role in ROLES:
        entry = dump_colors.get(role)
        mode_entry = (entry.get(mode) or entry.get("default")) if isinstance(entry, dict) else None
        color = mode_entry.get("color") if isinstance(mode_entry, dict) else None
        if isinstance(color, str) and HEX_RE.match(color.strip()):
            out[role] = normalize_hex(color)
    return out


def _apply_intense_boost(mode_colors: dict[str, str], mode: str) -> bool:
    if importlib.util.find_spec("materialyoucolor") is not None:
        try:
            if SCRIPT_DIR not in sys.path:
                sys.path.insert(0, SCRIPT_DIR)
            from boost_surface_chroma import boost_color_dict

            boost_color_dict(mode_colors, mode, *INTENSE_FACTORS[mode])
            return True
        except Exception:
            return False

    venv = os.path.expanduser(os.path.expandvars(
        os.environ.get("ILLOGICAL_IMPULSE_VIRTUAL_ENV") or "~/.local/state/quickshell/.venv"
    ))
    venv_python = os.path.join(venv, "bin", "python3")
    boost_script = os.path.join(SCRIPT_DIR, "boost_surface_chroma.py")
    if not (os.path.isfile(venv_python) and os.path.isfile(boost_script)):
        return False

    tmp_path = None
    try:
        with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False) as tf:
            json.dump(mode_colors, tf)
            tmp_path = tf.name
        proc = subprocess.run(
            [venv_python, boost_script, tmp_path, "--mode", mode],
            capture_output=True, text=True, timeout=10, check=False,
        )
        if proc.returncode != 0:
            return False
        with open(tmp_path, "r", encoding="utf-8") as tf:
            boosted = json.load(tf)
        if isinstance(boosted, dict):
            mode_colors.update(boosted)
            return True
    except (OSError, subprocess.SubprocessError, ValueError):
        return False
    finally:
        if tmp_path and os.path.exists(tmp_path):
            try:
                os.unlink(tmp_path)
            except OSError:
                pass
    return False


def _run_matugen(matugen_sh: str, cfg_path: str, seed_hex: str, scheme: str) -> tuple[dict[str, str], dict[str, str]]:
    proc = subprocess.run(
        ["bash", matugen_sh, "--config", cfg_path, "color", "hex", seed_hex, "--dry-run", "-q", "-j", "hex", "-t", scheme],
        capture_output=True, text=True, timeout=10, check=False,
    )
    if proc.returncode != 0:
        detail = (proc.stderr or "").strip().splitlines()
        raise RuntimeError(f"matugen failed: {detail[-1] if detail else f'exit code {proc.returncode}'}")
    try:
        payload = json.loads(proc.stdout)
    except json.JSONDecodeError as exc:
        raise RuntimeError(f"invalid matugen JSON: {exc}") from exc
    dump_colors = payload.get("colors")
    if not isinstance(dump_colors, dict):
        raise RuntimeError("matugen output missing 'colors' object")
    dark = _extract_mode_colors(dump_colors, "dark")
    light = _extract_mode_colors(dump_colors, "light")
    if not dark or not light:
        raise RuntimeError("matugen output missing dark/light role values")
    return dark, light


def generate_palette(seed: str, scheme: str) -> dict:
    seed_hex = normalize_hex(seed)
    resolved_scheme = normalize_scheme(scheme)
    matugen_scheme = FALLBACK_SCHEME if resolved_scheme == "scheme-intense" else resolved_scheme
    matugen_sh = os.path.join(SCRIPT_DIR, "matugen.sh")

    tmp_cfg = None
    try:
        with tempfile.NamedTemporaryFile("w", suffix=".toml", delete=False) as cf:
            cf.write("[config]\nversion_check = false\n[templates]\n")
            tmp_cfg = cf.name
        try:
            dark, light = _run_matugen(matugen_sh, tmp_cfg, seed_hex, matugen_scheme)
        except (RuntimeError, OSError, subprocess.SubprocessError):
            if matugen_scheme == FALLBACK_SCHEME:
                raise
            matugen_scheme = FALLBACK_SCHEME
            dark, light = _run_matugen(matugen_sh, tmp_cfg, seed_hex, FALLBACK_SCHEME)
    finally:
        if tmp_cfg and os.path.exists(tmp_cfg):
            try:
                os.unlink(tmp_cfg)
            except OSError:
                pass

    boosted = False
    if resolved_scheme == "scheme-intense":
        boosted = _apply_intense_boost(dark, "dark") and _apply_intense_boost(light, "light")

    return {
        "seed": seed_hex,
        "scheme": resolved_scheme,
        "matugenScheme": matugen_scheme,
        "boosted": boosted,
        "dark": dark,
        "light": light,
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Generate isolated cover palette via Matugen.")
    parser.add_argument("--color", required=True, help="Seed hex color (#rrggbb)")
    parser.add_argument("--scheme", default=FALLBACK_SCHEME, help="Shell palette scheme name")
    args = parser.parse_args(argv)

    try:
        result = generate_palette(args.color, args.scheme)
    except (ValueError, RuntimeError, OSError, subprocess.SubprocessError) as exc:
        print(f"music_cover_palette: {exc}", file=sys.stderr)
        return 1

    print(json.dumps(result, separators=(",", ":")))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
