"""Offline smoke test for MusicShell + MusicNav routes across Local, Jellyfin, and Online.

Runs apps/music/tests/sources.qml offscreen with MUSIC_FAKE=empty and synthetic
MusicSources.applySources / applyCatalog data inside an isolated temporary root.
No Wayland/X11, no network, no real user data, no screenshots, no IPC.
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
    "PASS shell_1280x720",
    "PASS local_enter",
    "PASS local_home",
    "PASS queue_start_local",
    "PASS local_search",
    "PASS local_album",
    "PASS local_playlist",
    "PASS local_explore",
    "PASS local_artist",
    "PASS local_history",
    "PASS local_liked",
    "PASS local_library_folder",
    "PASS local_moods",
    "PASS nav_back_forward",
    "PASS server_enter_preserves_queue",
    "PASS server_home",
    "PASS server_search",
    "PASS server_album",
    "PASS server_playlist",
    "PASS server_explore",
    "PASS server_artist",
    "PASS server_history",
    "PASS server_liked",
    "PASS server_library_folder",
    "PASS server_moods",
    "PASS preferences",
    "PASS sources",
    "PASS server_sheet_new",
    "PASS server_sheet_edit",
    "PASS back_to_online_preserves_queue",
]

ERROR_NEEDLES = (
    "FAIL ",
    "ERROR:",
    "TypeError:",
    "ReferenceError:",
    "Cannot assign to non-existent property",
    "is not a type",
    "Unable to assign",
    "module \"",
    "Binding loop detected",
)


def prepare_root(root: Path) -> None:
    for name in ("translations", "assets", "GlobalStates.qml"):
        (root / name).symlink_to(APPS / name)
    for name in ("services", "modules", "calculator", "weather", "music"):
        shutil.copytree(APPS / name, root / name, symlinks=False)

    shutil.copyfile(TESTS_DIR / "sources.qml", root / "sources.qml")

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
                "language": {"ui": os.environ.get("SOURCES_TEST_LANG", "en_US")},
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


def verify_harness_clean(qml_path: Path) -> None:
    text = qml_path.read_text(encoding="utf-8")
    for forbidden in ("IpcHandler", "ipc call", "grabToImage", "saveToFile", "execDetached"):
        if forbidden in text:
            raise AssertionError(f"Harness must not reference {forbidden!r}: {qml_path}")


def main() -> None:
    qml_src = TESTS_DIR / "sources.qml"
    verify_harness_clean(qml_src)

    with tempfile.TemporaryDirectory(prefix="ii-music-sources-test-") as tmp:
        root = Path(tmp)
        prepare_root(root)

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

        timeout_s = int(os.environ.get("SOURCES_TEST_TIMEOUT", "45"))
        try:
            result = subprocess.run(
                ["qs", "-p", str(root / "sources.qml")],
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

        # Surface any QML load/runtime errors clearly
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

        missing = [m for m in EXPECTED_PASS_MARKERS if m not in output]
        if missing:
            raise AssertionError(f"Missing pass markers: {missing}\n--- FULL OUTPUT ---\n{output}")

        print(f"sources OK ({len(EXPECTED_PASS_MARKERS)} checks)", flush=True)


if __name__ == "__main__":
    sys.exit(main())
