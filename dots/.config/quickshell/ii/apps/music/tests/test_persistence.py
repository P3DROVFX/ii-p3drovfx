"""Offline two-process persistence regression test for ii Music.

Runs apps/music/tests/persistence.qml in separate Qt offscreen processes sharing
temporary XDG directories and MUSIC_FAKE=fixture (or empty for loss-guard).
No Wayland/X11, no network, no D-Bus, no real user data, no IPC, no screenshots.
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


def prepare_root(
    root: Path,
    prefs: dict | None,
    integrations_private: bool = False,
    with_integrations: bool = True,
) -> None:
    for name in ("translations", "assets", "GlobalStates.qml"):
        (root / name).symlink_to(APPS / name)
    for name in ("services", "modules", "calculator", "weather", "music"):
        shutil.copytree(APPS / name, root / name, symlinks=False)

    shutil.copyfile(TESTS_DIR / "persistence.qml", root / "persistence.qml")

    for subdir in (
        "state/quickshell/user/generated",
        "state/quickshell/user/apps",
        "config/illogical-impulse",
        "cache",
        "data",
        "fixtures",
    ):
        (root / subdir).mkdir(parents=True, exist_ok=True)
    (root / "runtime").mkdir(mode=0o700, parents=True, exist_ok=True)

    (root / "state/quickshell/user/generated/colors.json").write_text("{}", encoding="utf-8")
    (root / "config/illogical-impulse/config.json").write_text(
        json.dumps(
            {
                "language": {"ui": "en_US"},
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
    if prefs is not None:
        (root / "state/quickshell/user/apps/music.json").write_text(
            json.dumps(prefs),
            encoding="utf-8",
        )

    fx = root / "fixtures"
    if with_integrations:
        (fx / "integrations.json").write_text(
            json.dumps(
                {
                    "result": {
                        "preferences": {"private": integrations_private},
                        "discordStatus": "off",
                        "lastfmStatus": "off",
                        "username": "",
                        "pending": 0,
                        "lastSync": 0,
                        "ignored": 0,
                        "silent": True,
                    }
                }
            ),
            encoding="utf-8",
        )
    (fx / "sources.json").write_text(
        json.dumps(
            {
                "result": {
                    "folders": [{"path": "/music/lab", "count": 4, "offline": False}],
                    "servers": [],
                    "settings": {"watch": False, "lyrics": False, "covers": False, "skipShort": False, "quality": "original", "report": False},
                    "scanning": False,
                }
            }
        ),
        encoding="utf-8",
    )
    (fx / "sourceCatalog.json").write_text(
        json.dumps({"result": {"tracks": [], "playlists": [], "history": []}}),
        encoding="utf-8",
    )
    (fx / "queueRestore.json").write_text(json.dumps({"result": {"ok": True}}), encoding="utf-8")
    (fx / "queueSelect.json").write_text(json.dumps({"result": {"index": 0, "position": 0}}), encoding="utf-8")
    (fx / "play.json").write_text(json.dumps({"result": {"ok": True}}), encoding="utf-8")


def verify_harness_clean(qml_path: Path) -> None:
    text = qml_path.read_text(encoding="utf-8")
    for forbidden in ("IpcHandler", "ipc call", "grabToImage", "saveToFile", "execDetached"):
        if forbidden in text:
            raise AssertionError(f"Harness must not reference {forbidden!r}: {qml_path}")


def run_phase(root: Path, phase: str, expected_markers: list[str], fake_mode: str = "fixture") -> None:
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
        "MUSIC_FAKE": fake_mode,
        "MUSIC_FIXTURE_DIR": str(root / "fixtures"),
        "MUSIC_PERSIST_PHASE": phase,
    }
    for key in (
        "WAYLAND_DISPLAY",
        "DISPLAY",
        "SWAYSOCK",
        "HYPRLAND_INSTANCE_SIGNATURE",
        "DBUS_SESSION_BUS_ADDRESS",
        "MUSIC_FIXTURE",
        "MUSIC_SHOT",
        "MUSIC_CAPS_ALL",
    ):
        env.pop(key, None)

    result = subprocess.run(
        ["qs", "-p", str(root / "persistence.qml")],
        env=env,
        capture_output=True,
        text=True,
        timeout=30,
        check=False,
    )
    output = result.stdout + result.stderr
    error_lines = [line for line in output.splitlines() if any(needle in line for needle in ERROR_NEEDLES)]
    if result.returncode != 0 or error_lines:
        summary = "\n".join(error_lines[:40]) if error_lines else "(no matching error lines)"
        raise AssertionError(
            f"phase={phase} exited {result.returncode} (errors: {len(error_lines)}):\n"
            f"{summary}\n--- FULL OUTPUT ---\n{output}"
        )
    missing = [m for m in expected_markers if m not in output]
    if missing:
        raise AssertionError(f"phase={phase} missing pass markers: {missing}\n--- FULL OUTPUT ---\n{output}")


def read_json(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def test_two_process_local_save_restore_and_empty() -> None:
    prefs = {
        "version": 1,
        "homeStyle": "dock",
        "dockStyle": "cover",
        "npStyle": "classic",
        "volume": 0.42,
        "railCollapsed": True,
        "muted": True,
        "recentSearches": ["synth"],
        "lyricsProvider": "auto",
        "sourceStartup": "local",
        "lastSource": "local",
    }
    with tempfile.TemporaryDirectory(prefix="ii-music-persist-local-") as tmp:
        root = Path(tmp)
        prepare_root(root, prefs)
        session_file = root / "state/quickshell/user/apps/music-session.json"
        prefs_file = root / "state/quickshell/user/apps/music.json"

        run_phase(
            root,
            "save_local",
            ["PASS integrations_ready", "PASS startup_local", "PASS prefs_loaded", "PASS save_local_shutdown"],
        )

        assert session_file.exists(), "music-session.json was not written on shutdown"
        saved = read_json(session_file)
        assert [r["videoId"] for r in saved["rows"]] == [
            "local:dup-a",
            "local:dup-b",
            "local:dup-a",
            "local:dup-c",
            "local:dup-d",
            "local:dup-b",
        ], saved
        assert saved["index"] == 2, saved
        assert abs(saved["positionMs"] - 42500) < 100, saved

        after_prefs = read_json(prefs_file)
        assert after_prefs["volume"] == 0.42
        assert after_prefs["muted"] is True
        assert after_prefs["homeStyle"] == "dock"
        assert after_prefs["sourceStartup"] == "local"
        assert after_prefs["lastSource"] == "local"

        # Process 2: fresh Qt process reopens the same XDG state, restores paused, then clears queue.
        run_phase(
            root,
            "restore_local",
            [
                "PASS restore_startup_local",
                "PASS restore_order_duplicates",
                "PASS restore_position",
                "PASS restore_paused_no_audio",
                "PASS restore_prefs_preserved",
                "PASS empty_queue_shutdown",
            ],
        )

        cleared = read_json(session_file)
        assert cleared["rows"] == [], cleared
        assert cleared["index"] == -1, cleared
        assert cleared["positionMs"] == 0, cleared


def test_private_guard_and_replace() -> None:
    prefs = {"version": 1, "sourceStartup": "local", "lastSource": "local", "volume": 0.8, "muted": False}
    seed_session = {
        "version": 1,
        "savedAt": 1730000000000,
        "index": 1,
        "positionMs": 12000,
        "rows": [
            {"videoId": "local:pub-1", "title": "Pub 1", "artistsText": "A", "durationMs": 180000, "sourceKind": "local"},
            {"videoId": "local:pub-2", "title": "Pub 2", "artistsText": "B", "durationMs": 190000, "sourceKind": "local"},
        ],
    }
    with tempfile.TemporaryDirectory(prefix="ii-music-persist-priv-") as tmp:
        root = Path(tmp)
        prepare_root(root, prefs)
        session_file = root / "state/quickshell/user/apps/music-session.json"
        session_file.write_text(json.dumps(seed_session), encoding="utf-8")

        run_phase(
            root,
            "private_guard",
            ["PASS private_seed_restored", "PASS private_blocks_save", "PASS private_exit_still_blocked"],
        )
        still_public = read_json(session_file)
        assert [r["videoId"] for r in still_public["rows"]] == ["local:pub-1", "local:pub-2"], still_public

        # Process 2: replace queue after exiting private -> new queue is persisted.
        run_phase(root, "private_replace", ["PASS private_replace_re_enables_save"])
        replaced = read_json(session_file)
        assert [r["videoId"] for r in replaced["rows"]] == ["local:new-1", "local:new-2"], replaced
        assert replaced["index"] == 1, replaced
        assert abs(replaced["positionMs"] - 15000) < 100, replaced


def test_sleep_timer_loading_and_playing() -> None:
    prefs = {"version": 1, "sourceStartup": "local", "lastSource": "local", "volume": 0.8, "muted": False}
    with tempfile.TemporaryDirectory(prefix="ii-music-persist-sleep-") as tmp:
        root = Path(tmp)
        prepare_root(root, prefs)
        run_phase(
            root,
            "sleep_loading",
            [
                "PASS sleep_expired_while_loading_paused",
                "PASS sleep_prevents_audio_on_loaded",
                "PASS sleep_expired_while_playing_paused",
            ],
        )


def test_session_loss_guard_without_integrations() -> None:
    prefs = {"version": 1, "sourceStartup": "local", "lastSource": "local", "volume": 0.8, "muted": False}
    seed_session = {
        "version": 1,
        "savedAt": 1730000000000,
        "index": 0,
        "positionMs": 5000,
        "rows": [
            {"videoId": "local:keep-1", "title": "Keep 1", "artistsText": "A", "durationMs": 180000, "sourceKind": "local"},
            {"videoId": "local:keep-2", "title": "Keep 2", "artistsText": "B", "durationMs": 190000, "sourceKind": "local"},
        ],
    }
    with tempfile.TemporaryDirectory(prefix="ii-music-persist-loss-") as tmp:
        root = Path(tmp)
        prepare_root(root, prefs, with_integrations=False)
        session_file = root / "state/quickshell/user/apps/music-session.json"
        session_file.write_text(json.dumps(seed_session), encoding="utf-8")

        run_phase(root, "session_loss_guard", ["PASS session_waits_for_integrations"], fake_mode="empty")
        kept = read_json(session_file)
        assert [r["videoId"] for r in kept["rows"]] == ["local:keep-1", "local:keep-2"], kept


def test_large_queue_and_position_checkpoint() -> None:
    prefs = {"version": 1, "sourceStartup": "local", "lastSource": "local", "volume": 0.8, "muted": False}
    with tempfile.TemporaryDirectory(prefix="ii-music-persist-large-") as tmp:
        root = Path(tmp)
        prepare_root(root, prefs)
        session_file = root / "state/quickshell/user/apps/music-session.json"
        pos_file = root / "state/quickshell/user/apps/music-session-pos.json"

        run_phase(
            root,
            "large_queue_save",
            [
                "PASS large_queue_windowed",
                "PASS large_queue_checkpoint_clean",
                "PASS large_queue_saved",
            ],
        )

        assert session_file.exists(), "music-session.json was not written"
        assert pos_file.exists(), "music-session-pos.json was not written"
        saved = read_json(session_file)
        cp = read_json(pos_file)
        assert len(saved["rows"]) == 3205, len(saved["rows"])
        assert saved["index"] == 2100, saved["index"]
        assert abs(saved["positionMs"] - 33000) < 100, saved["positionMs"]
        assert saved["queueKey"], saved
        # Position checkpoint updated separately without rewriting full session file.
        assert cp["queueKey"] == saved["queueKey"], (cp, saved["queueKey"])
        assert cp["index"] == 2100, cp
        assert abs(cp["positionMs"] - 77000) < 100, cp

        run_phase(
            root,
            "large_queue_restore",
            [
                "PASS large_restore_full_logical",
                "PASS large_restore_global_index",
                "PASS large_restore_checkpoint_pos",
                "PASS large_restore_paused",
                "PASS large_restore_boundaries",
            ],
        )

        after = read_json(session_file)
        assert len(after["rows"]) == 3205, len(after["rows"])
        assert after["index"] == 2100, after["index"]
        assert abs(after["positionMs"] - 77000) < 100, after["positionMs"]


def test_autoplay_persistence_across_processes() -> None:
    # 1) No prefs file at all: default must be true on both MusicStore and MusicPlayer.
    with tempfile.TemporaryDirectory(prefix="ii-music-persist-autoplay-noprefs-") as tmp:
        root = Path(tmp)
        prepare_root(root, prefs=None)
        run_phase(
            root,
            "autoplay_expect_true",
            ["PASS autoplay_default_true_store", "PASS autoplay_default_true_player"],
        )

    # 2) Prefs file with missing autoplay key -> default true -> disable -> reopen false -> enable -> reopen true.
    prefs_missing_autoplay = {
        "version": 1,
        "sourceStartup": "local",
        "lastSource": "local",
        "volume": 0.7,
        "muted": False,
    }
    assert "autoplay" not in prefs_missing_autoplay
    with tempfile.TemporaryDirectory(prefix="ii-music-persist-autoplay-") as tmp:
        root = Path(tmp)
        prepare_root(root, prefs_missing_autoplay)
        prefs_file = root / "state/quickshell/user/apps/music.json"

        run_phase(
            root,
            "autoplay_disable",
            [
                "PASS autoplay_default_true_store",
                "PASS autoplay_default_true_player",
                "PASS autoplay_disabled_state",
                "PASS autoplay_disable_shutdown",
            ],
        )
        after_disable = read_json(prefs_file)
        assert after_disable.get("autoplay") is False, after_disable

        run_phase(
            root,
            "autoplay_reopen_false_and_enable",
            [
                "PASS autoplay_reopened_false_store",
                "PASS autoplay_reopened_false_player",
                "PASS autoplay_enabled_state",
                "PASS autoplay_enable_shutdown",
            ],
        )
        after_enable = read_json(prefs_file)
        assert after_enable.get("autoplay") is True, after_enable

        run_phase(
            root,
            "autoplay_expect_true",
            ["PASS autoplay_default_true_store", "PASS autoplay_default_true_player"],
        )


def main() -> None:
    verify_harness_clean(TESTS_DIR / "persistence.qml")
    test_two_process_local_save_restore_and_empty()
    print("PASS test_two_process_local_save_restore_and_empty", flush=True)
    test_private_guard_and_replace()
    print("PASS test_private_guard_and_replace", flush=True)
    test_sleep_timer_loading_and_playing()
    print("PASS test_sleep_timer_loading_and_playing", flush=True)
    test_session_loss_guard_without_integrations()
    print("PASS test_session_loss_guard_without_integrations", flush=True)
    test_large_queue_and_position_checkpoint()
    print("PASS test_large_queue_and_position_checkpoint", flush=True)
    test_autoplay_persistence_across_processes()
    print("PASS test_autoplay_persistence_across_processes", flush=True)
    print("persistence OK (6 suites)", flush=True)


if __name__ == "__main__":
    sys.exit(main())
