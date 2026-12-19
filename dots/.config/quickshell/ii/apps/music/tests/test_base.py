"""Run the standalone entry offscreen. No shell IPC or screenshots."""

import json
import os
import shlex
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

APPS = Path(__file__).resolve().parents[2]


def run(root, mode, expected, values):
    env = {
        **os.environ,
        "QT_QPA_PLATFORM": "offscreen",
        "QT_QUICK_BACKEND": "software",
        "QT_LOGGING_RULES": "qml.info=true;qml.debug=true",
        "XDG_STATE_HOME": str(root / "state"),
        "MUSIC_FAKE": mode,
    }
    env.pop("WAYLAND_DISPLAY", None)
    result = subprocess.run(
        ["qs", "-p", str(root / "base.qml")],
        env=env,
        capture_output=True,
        text=True,
        timeout=110 if not mode else 10,
        check=False,
    )
    log = result.stdout + result.stderr
    if (
        result.returncode
        or "WARN" in log
        or "ERROR" in log
        or "base wide 1280" not in log
    ):
        raise AssertionError(log)
    assert "base fonts true" in log, log
    assert "base narrow 720 720 560" in log, log
    assert f"base state {expected} {values} false" in log, log
    if not mode:
        assert "base live true true" in log, log
        assert "catalog playback OK" in log, log
    print(mode or "live", expected, "OK", flush=True)


def main():
    with tempfile.TemporaryDirectory(prefix="ii-music-test-") as tmp:
        root = Path(tmp)
        for name in (
            "translations",
            "assets",
            "GlobalStates.qml",
        ):
            (root / name).symlink_to(APPS / name)
        for name in ("services", "modules", "calculator", "weather"):
            shutil.copytree(APPS / name, root / name)
        # Real worker, always with silent audio/video in this isolated test root.
        worker = root / "scripts/ytmusic/music"
        worker.parent.mkdir(parents=True)
        binary = shlex.quote(str(APPS / "scripts/ytmusic/music"))
        worker.write_text(f'#!/bin/sh\nexec {binary} --silent "$@"\n')
        worker.chmod(0o700)
        shutil.copytree(APPS / "music", root / "music")
        shutil.copyfile(APPS / "music.qml", root / "music.qml")
        shutil.copyfile(Path(__file__).with_name("base.qml"), root / "base.qml")
        user = root / "state/quickshell/user"
        (user / "generated").mkdir(parents=True)
        (user / "generated/colors.json").write_text("{}")
        state = user / "apps/music.json"
        run(root, "error", "error network", "rail false false 0.8")
        assert json.loads(state.read_text()) == {
            "version": 1,
            "homeStyle": "rail",
            "volume": 0.8,
            "railCollapsed": False,
            "muted": False,
            "recentSearches": [],
            "lyricsProvider": "auto",
        }
        run(root, "empty", "empty none", "rail false false 0.8")
        assert json.loads(state.read_text()) == {
            "version": 1,
            "homeStyle": "dock",
            "volume": 0.35,
            "railCollapsed": True,
            "muted": True,
            "recentSearches": [],
            "lyricsProvider": "auto",
        }
        for mode in ("loading", "partial", "expired"):
            run(
                root,
                mode,
                mode + (" expired" if mode == "expired" else " none"),
                "dock true true 0.35",
            )
        state.write_text(
            json.dumps({"version": 1, "homeStyle": "invalid", "volume": 2})
        )
        run(root, "empty", "empty none", "rail false false 1")
        if "--live" in sys.argv:
            run(root, "", "ready none", "dock true true 0.35")


if __name__ == "__main__":
    main()
