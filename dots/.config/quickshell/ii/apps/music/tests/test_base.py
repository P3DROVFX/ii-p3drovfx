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


def run(root, mode, expected, values, expect_source="online"):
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
        "MUSIC_FAKE": mode,
        "MUSIC_EXPECT_SOURCE": expect_source,
    }
    env.pop("WAYLAND_DISPLAY", None)
    result = subprocess.run(
        ["qs", "-p", str(root / "base.qml")],
        env=env,
        capture_output=True,
        text=True,
        timeout=110 if not mode else 15,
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
    assert "base narrow 720 400 560" in log, log
    assert f"base state {expected} {values} false" in log, log
    if expect_source == "local":
        assert "base source local false true local online idle" in log, log
    else:
        assert "base source online true false" in log, log
    if not mode:
        assert "base live true true" in log, log
        assert "catalog playback OK" in log, log
    print(mode or "live", expect_source, expected, "OK", flush=True)


def write_test_config(root: Path) -> None:
    for subdir in ("config/illogical-impulse", "cache", "data"):
        (root / subdir).mkdir(parents=True, exist_ok=True)
    (root / "runtime").mkdir(mode=0o700, exist_ok=True)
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
                        "main": "Google Sans Flex",
                        "numbers": "Google Sans Flex",
                        "title": "Google Sans Flex",
                        "iconNerd": "Google Sans Flex",
                        "monospace": "monospace",
                        "reading": "Google Sans Flex",
                        "expressive": "Google Sans Flex",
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


def main():
    with tempfile.TemporaryDirectory(prefix="ii-music-test-") as tmp:
        root = Path(tmp)
        write_test_config(root)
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
            "dockStyle": "cover",
            "npStyle": "classic",
            "volume": 0.8,
            "railCollapsed": False,
            "muted": False,
            "autoplay": True,
            "normalize": True,
            "mixer": False,
            "mixAlways": True,
            "mixOrder": True,
            "mixTaste": "club",
            "episodeSpeed": 1,
            "miniCorner": "bottomRight",
            "closeToTray": False,
            "recentSearches": [],
            "lyricsProvider": "auto",
            "lyricsTranslation": "",
            "sourceStartup": "last",
            "lastSource": "online",
        }
        run(root, "empty", "empty none", "rail false false 0.8")
        assert json.loads(state.read_text()) == {
            "version": 1,
            "homeStyle": "dock",
            "dockStyle": "cover",
            "npStyle": "classic",
            "volume": 0.35,
            "railCollapsed": True,
            "muted": True,
            "autoplay": True,
            "normalize": True,
            "mixer": False,
            "mixAlways": True,
            "mixOrder": True,
            "mixTaste": "club",
            "episodeSpeed": 1,
            "miniCorner": "bottomRight",
            "closeToTray": False,
            "recentSearches": [],
            "lyricsProvider": "auto",
            "lyricsTranslation": "",
            "sourceStartup": "last",
            "lastSource": "online",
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
        # Regression test: persisted local startup boots into local without loading online home.
        local_state = {
            "version": 1,
            "homeStyle": "rail",
            "dockStyle": "cover",
            "npStyle": "classic",
            "volume": 0.6,
            "railCollapsed": False,
            "muted": False,
            "autoplay": False,
            "recentSearches": [],
            "lyricsProvider": "auto",
            "lyricsTranslation": "",
            "sourceStartup": "local",
            "lastSource": "online",
        }
        state.write_text(json.dumps(local_state))
        run(root, "empty", "idle none", "rail false false 0.6", expect_source="local")
        assert json.loads(state.read_text()) == local_state
        if "--live" in sys.argv:
            run(root, "", "ready none", "dock true true 0.35")


if __name__ == "__main__":
    main()
