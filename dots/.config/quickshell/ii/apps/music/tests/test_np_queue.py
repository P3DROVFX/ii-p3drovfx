"""Recommendations after the marquee/curtain queue, on the fake backend of test_queue_recommendations."""

import os
import shutil
import subprocess
import tempfile
from pathlib import Path

import test_queue_recommendations as base


def main() -> None:
    with tempfile.TemporaryDirectory(prefix="ii-music-np-queue-") as tmp:
        root = Path(tmp)
        base.prepare_root(root)
        shutil.copyfile(base.TESTS_DIR / "np_queue.qml", root / "np_queue.qml")
        env = {
            **os.environ,
            "QT_QPA_PLATFORM": "offscreen",
            "QT_QUICK_BACKEND": "software",
            "QT_LOGGING_RULES": "qml.info=true;qml.debug=false",
            "MUSIC_FAKE": "empty",
            "XDG_RUNTIME_DIR": str(root / "runtime"),
        }
        for name in ("state", "config", "cache", "data"):
            env[f"XDG_{name.upper()}_HOME"] = str(root / name)
        for key in ("WAYLAND_DISPLAY", "DISPLAY", "HYPRLAND_INSTANCE_SIGNATURE", "DBUS_SESSION_BUS_ADDRESS"):
            env.pop(key, None)
        result = subprocess.run(["qs", "-p", str(root / "np_queue.qml")], env=env, capture_output=True,
                                text=True, timeout=25, check=False)
        output = result.stdout + result.stderr
        errors = [l for l in output.splitlines() if any(n in l for n in base.ERROR_NEEDLES)]
        if result.returncode != 0 or errors or "RESULT PASS" not in output:
            raise AssertionError(f"qs exited {result.returncode}\n" + "\n".join(errors[:30] or output.splitlines()[-30:]))
        print(f"np_queue OK ({output.count('PASS ') - 1} checks)")


if __name__ == "__main__":
    main()
