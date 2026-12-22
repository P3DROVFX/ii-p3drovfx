"""Offline regression test for ii Music queue controls, undo toast,
restoreSession, sleep timer, saveQueue sheet, and per-source navigation restore.

Runs apps/music/tests/queue_session.qml offscreen with MUSIC_FAKE=empty and
synthetic data inside an isolated temporary root.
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
    "PASS repeat_mode_cycle",
    "PASS shuffle_toggle_duplicates",
    "PASS queue_remove_undo",
    "PASS restore_session_stopped",
    "PASS sleep_timer",
    "PASS sheet_save_queue",
    "PASS source_nav_restore_local",
    "PASS source_nav_restore_server",
]

ERROR_NEEDLES = (
    "FAIL ",
    "ERROR:",
    " WARN",
    "TypeError:",
    "ReferenceError:",
    "Cannot assign to non-existent property",
    "is not a type",
    "Unable to assign",
    'module "',
    "Binding loop detected",
)


def prepare_root(root: Path) -> None:
    for name in ("translations", "assets", "GlobalStates.qml"):
        (root / name).symlink_to(APPS / name)
    for name in ("services", "modules", "calculator", "weather", "music"):
        shutil.copytree(APPS / name, root / name, symlinks=False)

    shutil.copyfile(TESTS_DIR / "queue_session.qml", root / "queue_session.qml")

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
                "language": {"ui": os.environ.get("QUEUE_TEST_LANG", "en_US")},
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
    qml_src = TESTS_DIR / "queue_session.qml"
    verify_harness_clean(qml_src)

    with tempfile.TemporaryDirectory(prefix="ii-music-queue-session-test-") as tmp:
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

        timeout_s = int(os.environ.get("QUEUE_TEST_TIMEOUT", "45"))
        try:
            result = subprocess.run(
                ["qs", "-p", str(root / "queue_session.qml")],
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

        print(f"queue_session OK ({len(EXPECTED_PASS_MARKERS)} checks)", flush=True)


if __name__ == "__main__":
    sys.exit(main())
