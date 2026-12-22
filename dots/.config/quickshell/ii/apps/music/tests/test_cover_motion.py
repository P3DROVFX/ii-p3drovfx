"""Offline integration test for ii Music cover palette and Now Playing motion.

Exercises the real MusicShell, NowPlayingPalette, MusicStyle.dynamic, and
MusicNowPlaying open/close/reopen transitions (animated and reduced-motion)
using synthetic local PNG covers inside an isolated temporary XDG root.
No Wayland/X11, no network, no real user data, no screenshots, no IPC.
"""

import json
import os
import shutil
import struct
import subprocess
import sys
import tempfile
import zlib
from pathlib import Path

TESTS_DIR = Path(__file__).resolve().parent
APPS = TESTS_DIR.parents[1]

sys.path.insert(0, str(TESTS_DIR))
import test_ux_integration  # noqa: E402

EXPECTED_NORMAL_MARKERS = [
    "PASS classic_initial_null",
    "PASS player_bar_wavy_seek_show_handle",
    "PASS cover_a_dynamic_set",
    "PASS cover_b_dynamic_tracks_switch",
    "PASS classic_restores_normal_palette",
    "PASS rapid_toggle_animated_reopen",
    "PASS rapid_toggle_animated_close",
    "PASS cover_header_backdrop_expand",
    "PASS cover_header_backdrop_close",
]

EXPECTED_MATUGEN_NORMAL_MARKERS = [
    "PASS cover_a_matugen_applied",
    "PASS cover_b_matugen_applied",
]

EXPECTED_SCHEME_MARKERS = [
    "PASS scheme_matugen_cover_a",
    "PASS scheme_matugen_cover_b",
]

EXPECTED_REDUCED_MARKERS = [
    "PASS reduced_motion_instant_open",
    "PASS reduced_motion_instant_toggle_close",
    "PASS reduced_motion_instant_reopen",
    "PASS reduced_motion_cover_header_backdrop",
]

COVER_A_RGB = (229, 57, 53)   # vibrant crimson red
COVER_B_RGB = (30, 136, 229)  # vibrant cobalt blue
COVER_A_HEX = "#{:02x}{:02x}{:02x}".format(*COVER_A_RGB)
COVER_B_HEX = "#{:02x}{:02x}{:02x}".format(*COVER_B_RGB)


def has_matugen() -> bool:
    if shutil.which("matugen"):
        return True
    for candidate in (
        Path("/usr/bin/matugen"),
        Path("/usr/local/bin/matugen"),
        Path.home() / ".local/bin/matugen",
        Path.home() / ".cargo/bin/matugen",
    ):
        if candidate.is_file() and os.access(candidate, os.X_OK):
            return True
    return False


def expected_cover_palette(color_hex: str, scheme: str) -> dict:
    helper = APPS / "scripts" / "colors" / "music_cover_palette.py"
    if not helper.is_file():
        raise AssertionError(f"Missing helper script: {helper}")
    proc = subprocess.run(
        [sys.executable, str(helper), "--color", color_hex, "--scheme", scheme],
        capture_output=True,
        text=True,
        timeout=15,
        check=False,
    )
    if proc.returncode != 0:
        raise AssertionError(
            f"music_cover_palette.py failed for {color_hex} {scheme} "
            f"(rc={proc.returncode}): {proc.stderr.strip()}"
        )
    data = json.loads(proc.stdout)
    for key in ("scheme", "dark", "light"):
        if key not in data:
            raise AssertionError(f"music_cover_palette.py missing {key!r}: {data}")
    return data


def matugen_env_for_scheme(raw_scheme: str) -> dict[str, str]:
    pal_a = expected_cover_palette(COVER_A_HEX, raw_scheme)
    pal_b = expected_cover_palette(COVER_B_HEX, raw_scheme)
    if pal_a["scheme"] != pal_b["scheme"]:
        raise AssertionError(f"Resolved scheme mismatch: {pal_a['scheme']} vs {pal_b['scheme']}")
    return {
        "EXPECT_MATUGEN": "1",
        "EXPECT_SCHEME": pal_a["scheme"],
        "EXPECT_SEED_A": COVER_A_HEX,
        "EXPECT_SEED_B": COVER_B_HEX,
        "EXPECT_PRIMARY_A_DARK": pal_a["dark"]["primary"].lower(),
        "EXPECT_PRIMARY_A_LIGHT": pal_a["light"]["primary"].lower(),
        "EXPECT_PRIMARY_B_DARK": pal_b["dark"]["primary"].lower(),
        "EXPECT_PRIMARY_B_LIGHT": pal_b["light"]["primary"].lower(),
    }


def _png_chunk(tag: bytes, data: bytes) -> bytes:
    crc = zlib.crc32(tag + data) & 0xFFFFFFFF
    return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", crc)


def write_solid_png(path: Path, rgb: tuple[int, int, int], size: int = 64) -> None:
    r, g, b = rgb
    raw_row = b"\x00" + bytes((r, g, b)) * size
    raw = raw_row * size
    ihdr = struct.pack(">IIBBBBB", size, size, 8, 2, 0, 0, 0)
    png = (
        b"\x89PNG\r\n\x1a\n"
        + _png_chunk(b"IHDR", ihdr)
        + _png_chunk(b"IDAT", zlib.compress(raw))
        + _png_chunk(b"IEND", b"")
    )
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(png)


def prepare_root(
    root: Path,
    anim_multiplier: float = 1.0,
    palette_type: str | None = None,
) -> tuple[Path, Path]:
    test_ux_integration.prepare_root(root)

    # Replace harness entry with cover_motion.qml and remove unused ux_integration.qml copy.
    ux_copy = root / "ux_integration.qml"
    if ux_copy.exists():
        ux_copy.unlink()
    shutil.copyfile(TESTS_DIR / "cover_motion.qml", root / "cover_motion.qml")

    # Include scripts/colors helpers (such as the Matugen cover palette helper) if present.
    colors_src = APPS / "scripts" / "colors"
    colors_dst = root / "scripts" / "colors"
    if colors_src.is_dir():
        colors_dst.mkdir(parents=True, exist_ok=True)
        for name in ("music_cover_palette.py", "matugen.sh", "boost_surface_chroma.py"):
            src_file = colors_src / name
            if src_file.is_file():
                dst_file = colors_dst / name
                shutil.copy2(src_file, dst_file)

    # Configure animationMultiplier (and optional palette.type) for this isolated run.
    cfg_path = root / "config/illogical-impulse/config.json"
    cfg = json.loads(cfg_path.read_text(encoding="utf-8"))
    appearance = cfg.setdefault("appearance", {})
    appearance["animationMultiplier"] = anim_multiplier
    if palette_type is not None:
        appearance.setdefault("palette", {})["type"] = palette_type
    cfg_path.write_text(json.dumps(cfg), encoding="utf-8")

    # Local static colored covers (no downloads).
    cover_a = root / "covers" / "cover_red.png"
    cover_b = root / "covers" / "cover_blue.png"
    write_solid_png(cover_a, COVER_A_RGB)
    write_solid_png(cover_b, COVER_B_RGB)
    return cover_a, cover_b


def run_mode(
    mode: str,
    anim_multiplier: float,
    expected_markers: list[str],
    palette_type: str | None = None,
    extra_env: dict[str, str] | None = None,
) -> None:
    with tempfile.TemporaryDirectory(prefix=f"ii-music-cover-motion-{mode}-") as tmp:
        root = Path(tmp)
        cover_a, cover_b = prepare_root(
            root,
            anim_multiplier=anim_multiplier,
            palette_type=palette_type,
        )

        env = {
            **os.environ,
            "QT_QPA_PLATFORM": "offscreen",
            "QT_QUICK_BACKEND": "software",
            "QSG_RENDER_LOOP": "basic",
            "QT_LOGGING_RULES": "qml.info=true;qml.warning=true;qml.debug=true",
            "XDG_STATE_HOME": str(root / "state"),
            "XDG_CONFIG_HOME": str(root / "config"),
            "XDG_CACHE_HOME": str(root / "cache"),
            "XDG_DATA_HOME": str(root / "data"),
            "XDG_RUNTIME_DIR": str(root / "runtime"),
            "MUSIC_FAKE": "empty",
            "MUSIC_COVER_A": cover_a.as_uri(),
            "MUSIC_COVER_B": cover_b.as_uri(),
            "COVER_MOTION_MODE": mode,
        }
        if extra_env:
            env.update(extra_env)
        for key in (
            "WAYLAND_DISPLAY",
            "DISPLAY",
            "SWAYSOCK",
            "HYPRLAND_INSTANCE_SIGNATURE",
            "DBUS_SESSION_BUS_ADDRESS",
            "MUSIC_FIXTURE",
            "MUSIC_FIXTURE_DIR",
            "MUSIC_SHOT",
            "MUSIC_CAPS_ALL",
        ):
            env.pop(key, None)

        timeout_s = int(os.environ.get("COVER_MOTION_TIMEOUT", "45"))
        try:
            result = subprocess.run(
                ["qs", "-p", str(root / "cover_motion.qml")],
                env=env,
                capture_output=True,
                text=True,
                timeout=timeout_s,
                check=False,
            )
        except subprocess.TimeoutExpired as exc:
            out = (exc.stdout or b"").decode(errors="replace") if isinstance(exc.stdout, bytes) else (exc.stdout or "")
            err = (exc.stderr or b"").decode(errors="replace") if isinstance(exc.stderr, bytes) else (exc.stderr or "")
            raise AssertionError(f"[{mode}] qs timed out after {timeout_s}s:\n{out}\n{err}")

        output = result.stdout + result.stderr

        error_lines = [
            line for line in output.splitlines()
            if any(needle in line for needle in test_ux_integration.ERROR_NEEDLES)
        ]

        if result.returncode != 0 or error_lines:
            summary = "\n".join(error_lines[:40]) if error_lines else "(no matching error lines)"
            raise AssertionError(
                f"[{mode}] qs exited {result.returncode} (error lines: {len(error_lines)}):\n"
                f"{summary}\n--- FULL OUTPUT ---\n{output}"
            )

        missing = [m for m in expected_markers if m not in output]
        if missing:
            raise AssertionError(f"[{mode}] Missing pass markers: {missing}\n--- FULL OUTPUT ---\n{output}")


def main() -> None:
    qml_src = TESTS_DIR / "cover_motion.qml"
    test_ux_integration.verify_harness_clean(qml_src)

    matugen_available = has_matugen()
    total = 0

    if matugen_available:
        normal_env = matugen_env_for_scheme("scheme-expressive")
        normal_markers = EXPECTED_NORMAL_MARKERS + EXPECTED_MATUGEN_NORMAL_MARKERS
        run_mode(
            "normal",
            1.0,
            normal_markers,
            palette_type="scheme-expressive",
            extra_env=normal_env,
        )
        total += len(normal_markers)

        intense_env = matugen_env_for_scheme("scheme-intense")
        run_mode(
            "scheme",
            1.0,
            EXPECTED_SCHEME_MARKERS,
            palette_type="scheme-intense",
            extra_env=intense_env,
        )
        total += len(EXPECTED_SCHEME_MARKERS)

        fallback_env = matugen_env_for_scheme("scheme-unknown-fallback")
        if fallback_env["EXPECT_SCHEME"] != "scheme-fidelity":
            raise AssertionError(f"Expected scheme-fidelity fallback, got {fallback_env['EXPECT_SCHEME']}")
        run_mode(
            "scheme",
            1.0,
            EXPECTED_SCHEME_MARKERS,
            palette_type="scheme-unknown-fallback",
            extra_env=fallback_env,
        )
        total += len(EXPECTED_SCHEME_MARKERS)
    else:
        run_mode(
            "normal",
            1.0,
            EXPECTED_NORMAL_MARKERS,
            palette_type="scheme-expressive",
            extra_env={"EXPECT_MATUGEN": "0"},
        )
        total += len(EXPECTED_NORMAL_MARKERS)

    run_mode("reduced", 0.0, EXPECTED_REDUCED_MARKERS)
    total += len(EXPECTED_REDUCED_MARKERS)

    suffix = "with Matugen" if matugen_available else "without Matugen (fallback OKLCH only)"
    print(f"cover_motion OK ({total} checks, {suffix})", flush=True)


if __name__ == "__main__":
    sys.exit(main())
