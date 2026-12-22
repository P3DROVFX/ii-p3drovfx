"""Offline UX integration test for ii Music queue styles, responsive resize,
MusicNav.openPlayingSource(), and offline cached -> connected catalog recovery.

Runs apps/music/tests/ux_integration.qml offscreen with MUSIC_FAKE=empty and
synthetic data inside an isolated temporary XDG root.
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
    "PASS setup_playback",
    "PASS open_queue_panel_api_narrow",
    "PASS queue_classic_rail_1280x720",
    "PASS queue_classic_rail_720x560",
    "PASS queue_reopen_narrow_720x560",
    "PASS queue_classic_dock_720x560",
    "PASS queue_classic_dock_1280x720",
    "PASS queue_cover_rail_1280x720",
    "PASS queue_cover_rail_720x560",
    "PASS queue_cover_dock_720x560",
    "PASS queue_cover_dock_1280x720",
    "PASS queue_dock_split_1280x720",
    "PASS queue_dock_ring_1280x720",
    "PASS queue_dock_tabs_1280x720",
    "PASS queue_dock_widget_1280x720",
    "PASS queue_dock_stacked_1280x720",
    "PASS switch_source_during_playback",
    "PASS open_playing_source_preserves_queue",
    "PASS offline_cached_collection",
    "PASS offline_no_cache_state",
    "PASS offline_auth_expired_state",
    "PASS offline_recover_connected_catalog",
]

ERROR_NEEDLES = (
    "FAIL ",
    "ERROR:",
    "ERROR qml:",
    "WARN qml:",
    "WARN scene:",
    "TypeError:",
    "ReferenceError:",
    "SyntaxError:",
    "RangeError:",
    "Cannot assign to non-existent property",
    "Cannot read property",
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

    shutil.copyfile(TESTS_DIR / "ux_integration.qml", root / "ux_integration.qml")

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
                "language": {"ui": os.environ.get("UX_TEST_LANG", "en_US")},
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
                "npStyle": "classic",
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
    qml_src = TESTS_DIR / "ux_integration.qml"
    verify_harness_clean(qml_src)

    with tempfile.TemporaryDirectory(prefix="ii-music-ux-test-") as tmp:
        root = Path(tmp)
        prepare_root(root)

        env = {
            **os.environ,
            "QT_QPA_PLATFORM": "offscreen",
            "QT_QUICK_BACKEND": "software",
            # Avoids SIGSEGV in QQuickShapeSoftwareRenderNode::render during rapid resize in Qt threaded software (confirmed by gdb).
            "QSG_RENDER_LOOP": "basic",
            "QT_LOGGING_RULES": "qml.info=true;qml.warning=true;qml.debug=true",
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

        timeout_s = int(os.environ.get("UX_TEST_TIMEOUT", "45"))
        try:
            result = subprocess.run(
                ["qs", "-p", str(root / "ux_integration.qml")],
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

        print(f"ux_integration OK ({len(EXPECTED_PASS_MARKERS)} checks)", flush=True)


if __name__ == "__main__":
    sys.exit(main())
