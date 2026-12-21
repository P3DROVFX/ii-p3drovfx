"""Offline smoke and QML benchmark for MusicCatalogIndex.searchTracks(query, limit).

Runs apps/music/tests/catalog_index.qml offscreen with MUSIC_FAKE=empty and a
synthetic 20,000-track catalog inside an isolated temporary root.
Optionally accepts CATALOG_LEGACY_SH=/path/to/SourceHelpers.js to copy it
TEMPORARILY into the temp root, verify ID/order equivalence across the 7
benchmark queries, and benchmark against the previous SH.searchTracks
implementation without versioning any legacy helper code or defaulting to any
external directory.

No Wayland/X11, no network, no real D-Bus, no real user data, no screenshots, no IPC.
"""

import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

TESTS_DIR = Path(__file__).resolve().parent
APPS = TESTS_DIR.parents[1]

EXPECTED_PASS_MARKERS = [
    "PASS catalog_20k_loaded",
    "PASS empty_query",
    "PASS accents_and_tokens",
    "PASS ranking_order",
    "PASS limit_enforced",
    "PASS repeated_queries",
    "PASS likes_update",
    "PASS playlist_update",
    "PASS switch_local_to_jellyfin_invalidation",
    "PASS no_source_leakage",
    "PASS benchmark_completed",
]

ERROR_NEEDLES = (
    "FAIL ",
    "ERROR:",
    "TypeError:",
    "ReferenceError:",
    "Cannot assign to non-existent property",
    "is not a type",
    "Unable to assign",
    'module "',
    "Binding loop detected",
)


def prepare_root(root: Path) -> bool:
    for name in ("translations", "assets", "GlobalStates.qml"):
        (root / name).symlink_to(APPS / name)
    for name in ("services", "modules", "calculator", "weather", "music"):
        shutil.copytree(APPS / name, root / name, symlinks=False)

    shutil.copyfile(TESTS_DIR / "catalog_index.qml", root / "catalog_index.qml")

    legacy_dir = root / "legacy_bench"
    legacy_dir.mkdir(parents=True, exist_ok=True)
    legacy_env = os.environ.get("CATALOG_LEGACY_SH", "").strip()
    has_legacy = bool(legacy_env)
    if has_legacy:
        legacy_path = Path(legacy_env)
        if not legacy_path.is_file():
            raise FileNotFoundError(
                f"CATALOG_LEGACY_SH does not exist or is not a file: {legacy_path}"
            )
        shutil.copyfile(legacy_path, legacy_dir / "SourceHelpers.js")
    else:
        (legacy_dir / "SourceHelpers.js").write_text(
            ".pragma library\nfunction searchTracks() { return []; }\n",
            encoding="utf-8",
        )

    for subdir in (
        "state/quickshell/user/generated",
        "state/quickshell/user/apps",
        "config/illogical-impulse",
        "cache",
        "data",
    ):
        (root / subdir).mkdir(parents=True, exist_ok=True)
    (root / "runtime").mkdir(mode=0o700, parents=True, exist_ok=True)

    (root / "state/quickshell/user/generated/colors.json").write_text("{}", encoding="utf-8")
    (root / "config/illogical-impulse/config.json").write_text(
        json.dumps(
            {
                "language": {"ui": os.environ.get("CATALOG_TEST_LANG", "en_US")},
                "appearance": {
                    "extraBackgroundTint": True,
                    "roundingValue": 24,
                    "sharpMode": False,
                    "colorfulScrollbar": False,
                    "fonts": {
                        "main": "sans-serif",
                        "numbers": "sans-serif",
                        "title": "sans-serif",
                        "iconNerd": "sans-serif",
                        "monospace": "monospace",
                        "reading": "sans-serif",
                        "expressive": "sans-serif",
                        "roundnessFull": False,
                    },
                },
                "search": {
                    "appearance": {
                        "accentPanels": False,
                        "accentStrength": 0.0,
                    }
                },
                "bar": {
                    "verbose": True,
                    "sizes": {"height": 40, "width": 44},
                    "tooltips": {"enableTooltips": False},
                },
                "dock": {"height": 60},
            }
        ),
        encoding="utf-8",
    )
    (root / "state/quickshell/user/apps/music.json").write_text(
        json.dumps(
            {
                "version": 1,
                "homeStyle": "rail",
                "volume": 0.8,
                "railCollapsed": False,
                "muted": False,
                "recentSearches": [],
                "lyricsProvider": "auto",
                "sourceStartup": "online",
                "lastSource": "online",
            }
        ),
        encoding="utf-8",
    )
    return has_legacy


def verify_harness_clean(qml_path: Path) -> None:
    text = qml_path.read_text(encoding="utf-8")
    for forbidden in ("IpcHandler", "ipc call", "grabToImage", "saveToFile", "execDetached"):
        if forbidden in text:
            raise AssertionError(f"Harness must not reference {forbidden!r}: {qml_path}")


def main() -> None:
    qml_src = TESTS_DIR / "catalog_index.qml"
    verify_harness_clean(qml_src)

    with tempfile.TemporaryDirectory(prefix="ii-music-catalog-index-") as tmp:
        root = Path(tmp)
        has_legacy = prepare_root(root)

        env = {
            **os.environ,
            "QT_QPA_PLATFORM": "offscreen",
            "QT_QUICK_BACKEND": "software",
            "QT_LOGGING_RULES": "qml.info=true;qml.debug=true",
            "XDG_STATE_HOME": str(root / "state"),
            "XDG_CONFIG_HOME": str(root / "config"),
            "XDG_CACHE_HOME": str(root / "cache"),
            "XDG_DATA_HOME": str(root / "data"),
            "XDG_RUNTIME_DIR": str(root / "runtime"),
            "MUSIC_FAKE": "empty",
            "CATALOG_BENCH_LEGACY": "1" if has_legacy else "0",
        }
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

        timeout_s = int(os.environ.get("CATALOG_TEST_TIMEOUT", "60"))
        try:
            result = subprocess.run(
                ["qs", "-p", str(root / "catalog_index.qml")],
                env=env,
                capture_output=True,
                text=True,
                timeout=timeout_s,
                check=False,
            )
        except subprocess.TimeoutExpired as exc:
            out = (exc.stdout or b"").decode(errors="replace") if isinstance(exc.stdout, bytes) else (exc.stdout or "")
            err = (exc.stderr or b"").decode(errors="replace") if isinstance(exc.stderr, bytes) else (exc.stderr or "")
            raise AssertionError(f"qs timed out after {timeout_s}s:\n{out}\n{err}")

        output = result.stdout + result.stderr

        bench_lines = [
            line for line in output.splitlines()
            if "BENCH " in line or "PASS " in line
        ]
        for line in bench_lines:
            print(line, flush=True)

        error_lines = [
            line for line in output.splitlines()
            if any(needle in line for needle in ERROR_NEEDLES)
        ]

        if result.returncode != 0 or error_lines:
            summary = "\n".join(error_lines[:40]) if error_lines else "(no matching error lines)"
            raise AssertionError(
                f"qs exited {result.returncode} (error lines: {len(error_lines)}):\n"
                f"{summary}\n--- FULL OUTPUT ---\n{output}"
            )

        expected_markers = list(EXPECTED_PASS_MARKERS)
        if has_legacy:
            expected_markers.append("PASS legacy_equivalence_7q")
        missing = [m for m in expected_markers if m not in output]
        if missing:
            raise AssertionError(f"Missing pass markers: {missing}\n--- FULL OUTPUT ---\n{output}")

        print(f"catalog_index OK ({len(expected_markers)} checks, legacy_bench={has_legacy})", flush=True)


if __name__ == "__main__":
    sys.exit(main())
