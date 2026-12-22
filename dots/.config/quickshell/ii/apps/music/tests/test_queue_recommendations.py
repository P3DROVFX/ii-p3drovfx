"""Offline regression test for stable per-queue Recommendations in NowPlayingQueue.

Runs apps/music/tests/queue_recommendations.qml offscreen with MUSIC_FAKE=empty and
a patched temporary copy of MusicBackend.qml that fakes `related` / `sourceRelated`.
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
    "PASS initial_fetch_order",
    "PASS advance_keeps_order",
    "PASS advanced_autoplay_keeps_order",
    "PASS recreate_panel_keeps_recs",
    "PASS jump_rec_rejected_no_loss",
    "PASS jump_rec_third_history",
    "PASS jump_rec_previous",
    "PASS manual_refresh",
    "PASS new_queue_fetches_new",
    "PASS queue_recommendations_payload",
    "PASS private_mode",
    "PASS stale_callback_ignored",
    "PASS consecutive_exhaustion_refetch",
    "PASS duplicate_only_no_loop",
    "PASS song_starts_its_radio",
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
    "coerced to void",
)


def prepare_root(root: Path) -> None:
    for name in ("translations", "assets", "GlobalStates.qml"):
        (root / name).symlink_to(APPS / name)
    for name in ("services", "modules", "calculator", "weather", "music"):
        shutil.copytree(APPS / name, root / name, symlinks=False)

    # Patch ONLY the temporary copy of MusicBackend.qml to intercept related/sourceRelated.
    mb = root / "music/MusicBackend.qml"
    mb_text = mb.read_text(encoding="utf-8")
    hook_props = (
        "    property var _fakeCalls: []\n"
        "    property string _fakeMode: \"tracks\"\n"
        "    property var _fakeTracks: []\n"
        "    property var _fakeFilters: []\n"
        "    property var _pendingCb: null\n"
        "    property string _fakeQueueJumpMode: \"ok\"\n"
        "    property var _fakeQueueJumpBaseIds: []\n"
        "    property var _pendingQueueJumpCb: null\n"
    )
    hook_body = (
        "    function call(params, cb) {\n"
        "        root._fakeCalls = root._fakeCalls.concat([params]);\n"
        "        if (params && params.op === \"queueRecommendations\") {\n"
        "            cb({ ok: true, data: {} });\n"
        "            return;\n"
        "        }\n"
        "        if (params && params.op === \"queueJump\") {\n"
        "            if (root._fakeQueueJumpMode === \"hold\") { root._pendingQueueJumpCb = cb; return; }\n"
        "            if (root._fakeQueueJumpMode === \"reject\") { cb({ ok: false, error: \"queue_conflict\" }); return; }\n"
        "            const prefix = Array.isArray(params.ids) ? params.ids.slice() : [];\n"
        "            const base = Array.isArray(root._fakeQueueJumpBaseIds) ? root._fakeQueueJumpBaseIds.slice() : [];\n"
        "            const full = base.concat(prefix);\n"
        "            cb({ ok: true, data: { ids: full, index: full.length - 1 } });\n"
        "            return;\n"
        "        }\n"
        "        if (params && (params.op === \"related\" || params.op === \"sourceRelated\")) {\n"
        "            if (root._fakeMode === \"hold\") { root._pendingCb = cb; return; }\n"
        "            if (root._fakeMode === \"error\") { cb({ ok: false, error: \"network_error\" }); return; }\n"
        "            if (root._fakeMode === \"empty\") { cb({ ok: true, data: { tracks: [] } }); return; }\n"
        "            const list = Array.isArray(root._fakeTracks) ? root._fakeTracks.slice() : [];\n"
        "            cb({ ok: true, data: { tracks: list, filters: root._fakeFilters } });\n"
        "            return;\n"
        "        }\n"
    )
    target = "    function call(params, cb) {\n"
    assert target in mb_text, "Could not find call() hook point in MusicBackend.qml"
    mb_text = mb_text.replace(target, hook_props + hook_body, 1)
    mb.write_text(mb_text, encoding="utf-8")

    shutil.copyfile(TESTS_DIR / "queue_recommendations.qml", root / "queue_recommendations.qml")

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
    qml_src = TESTS_DIR / "queue_recommendations.qml"
    verify_harness_clean(qml_src)

    with tempfile.TemporaryDirectory(prefix="ii-music-queue-recs-test-") as tmp:
        root = Path(tmp)
        prepare_root(root)

        env = {
            **os.environ,
            "QT_QPA_PLATFORM": "offscreen",
            "QT_QUICK_BACKEND": "software",
            "QT_LOGGING_RULES": "qml.info=true;qml.debug=false",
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
                ["qs", "-p", str(root / "queue_recommendations.qml")],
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

        print(f"queue_recommendations OK ({len(EXPECTED_PASS_MARKERS)} checks)", flush=True)


if __name__ == "__main__":
    sys.exit(main())
