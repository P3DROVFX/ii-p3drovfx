"""Run any standalone QML test from apps/music/tests/ offscreen."""

import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

TESTS_DIR = Path(__file__).resolve().parent
APPS = TESTS_DIR.parents[1]


def main():
    if len(sys.argv) < 2:
        print("Usage: run_test.py <test.qml> [shot_output.png]", file=sys.stderr)
        sys.exit(2)

    qml_name = sys.argv[1]
    shot_path = sys.argv[2] if len(sys.argv) > 2 else ""
    qml_src = TESTS_DIR / qml_name

    with tempfile.TemporaryDirectory(prefix="ii-music-qml-") as tmp:
        root = Path(tmp)
        for name in (
            "scripts",
            "services",
            "modules",
            "translations",
            "assets",
            "GlobalStates.qml",
        ):
            (root / name).symlink_to(APPS / name)
        (root / "music").symlink_to(APPS / "music")
        shutil.copyfile(APPS / "music.qml", root / "music.qml")
        shutil.copyfile(qml_src, root / qml_name)

        user = root / "state/quickshell/user"
        (user / "generated").mkdir(parents=True)
        # Copy real colors.json if available so screenshots reflect real M3E palette
        real_colors = Path.home() / ".local/state/quickshell/user/generated/colors.json"
        if real_colors.exists():
            shutil.copyfile(real_colors, user / "generated/colors.json")
        else:
            (user / "generated/colors.json").write_text("{}")

        # MUSIC_STATS: a music-stats.json to start from (real play counts in screenshots).
        if os.environ.get("MUSIC_STATS"):
            (user / "apps").mkdir(parents=True, exist_ok=True)
            shutil.copyfile(os.environ["MUSIC_STATS"], user / "apps/music-stats.json")

        env = {
            **os.environ,
            "QT_QPA_PLATFORM": "offscreen",
            "QT_QUICK_BACKEND": "software",
            "QT_LOGGING_RULES": "qml.info=true;qml.debug=true",
            "XDG_STATE_HOME": str(root / "state"),
            "MUSIC_FAKE": os.environ.get("MUSIC_FAKE", "empty"),
        }
        if os.environ.get("MUSIC_KWIN"):
            # ClippingRectangle and OpacityMask are shaders: the software backend drops them.
            # Render on a headless kwin (kwin_wayland --virtual --socket <name>) instead.
            env.pop("QT_QUICK_BACKEND")
            env["QT_QPA_PLATFORM"] = "wayland"
            env["WAYLAND_DISPLAY"] = os.environ["MUSIC_KWIN"]
        if env["MUSIC_FAKE"] == "live":
            env.pop("MUSIC_FAKE")
        if shot_path:
            env["MUSIC_SHOT"] = str(Path(shot_path).resolve())
        if not os.environ.get("MUSIC_KWIN"):
            env.pop("WAYLAND_DISPLAY", None)

        try:
            result = subprocess.run(
            ["qs", "-p", str(root / qml_name)],
            env=env,
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            text=True,
            timeout=int(os.environ.get("MUSIC_TIMEOUT", "60")),
            check=False,
            )
        except subprocess.TimeoutExpired as exc:
            print((exc.stdout or b"").decode(errors="replace")[-4000:])
            sys.exit(124)
        print(result.stdout)
        if result.stderr:
            print(result.stderr, file=sys.stderr)
        sys.exit(result.returncode)


if __name__ == "__main__":
    main()
