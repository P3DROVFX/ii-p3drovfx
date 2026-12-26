#!/usr/bin/env python3
"""Quick offscreen QML checks for HomeShell page-change races, menu reopen, and reducedMotion."""

import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
APPS = HERE.parents[2]
II_ROOT = APPS.parent


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="ii-video-motion-") as tmp:
        root = Path(tmp)
        for item in ("scripts", "services", "modules", "assets", "GlobalStates.qml", "video"):
            src = APPS / item
            if src.exists():
                (root / item).symlink_to(src)
        (root / "translations").symlink_to(II_ROOT / "translations")
        state_dir = root / "state"
        config_dir = root / "config"
        cache_dir = root / "cache"
        runtime_dir = root / "runtime"
        home_dir = root / "home"
        for d in (
            state_dir / "quickshell/user/generated",
            config_dir / "illogical-impulse",
            cache_dir,
            runtime_dir,
            home_dir,
        ):
            d.mkdir(parents=True, exist_ok=True)
        (state_dir / "quickshell/user/generated/colors.json").write_text("{}")
        (config_dir / "illogical-impulse/config.json").write_text(json.dumps({
            "language": {"ui": "en_US"},
            "appearance": {"animationMultiplier": 1.0},
        }))

        (root / "test_motion.qml").write_text(
            """import QtQuick
import QtQuick.Controls
import Quickshell
import qs.modules.common
import qs.modules.common.video
import qs.video
import qs.video.home

ShellRoot {
    id: testRoot
    property int failures: 0

    function check(cond, msg) {
        if (!cond) {
            testRoot.failures++;
            console.log("FAIL " + msg);
        } else {
            console.log("PASS " + msg);
        }
    }

    FloatingWindow {
        id: win
        implicitWidth: 1200
        implicitHeight: 760
        visible: true

        HomeShell {
            id: shell
            anchors.fill: parent
            focus: true
        }

        VideoTileMenu {
            id: menu
            parent: shell
        }
    }

    Timer {
        interval: 250
        running: true
        repeat: false
        onTriggered: {
            // 1. Switch pages 5 times quickly; must end on the last page ("library") with focus.
            const seq = ["library", "playlists", "settings", "home", "library"];
            for (let i = 0; i < seq.length; i++)
                VideoStore.page = seq[i];

            // 2. Open/close menu quickly.
            const dummy = { path: "/tmp/test.mp4", title: "Test", missing: false };
            menu.openFor(dummy, 100, 100);
            menu.close();
            menu.openFor(dummy, 200, 200);
            menu.close();
            menu.openFor(dummy, 150, 150);
            testRoot.check(menu.visible, "menu reopened cleanly");
            menu.close();

            waitPageTimer.start();
        }
    }

    Timer {
        id: waitPageTimer
        interval: 950
        repeat: false
        onTriggered: {
            testRoot.check(shell._shownPage === "library", "rapid page switches ended on library (got " + shell._shownPage + ")");
            testRoot.check(shell._pageOpacity > 0.99, "page opacity settled to 1 (got " + shell._pageOpacity + ")");
            testRoot.check(Math.abs(shell._pageShiftY) < 0.5, "page shift settled to 0 (got " + shell._pageShiftY + ")");
            testRoot.check(shell.activeFocus, "HomeShell holds activeFocus after switch");

            // 3. With reducedMotion on (via config.json), verify in a second pass.
            console.log("SUMMARY failures=" + testRoot.failures);
            Qt.quit();
        }
    }
}
""",
            encoding="utf-8",
        )
        env = {
            **os.environ,
            "QT_QPA_PLATFORM": "offscreen",
            "QT_QUICK_CONTROLS_STYLE": "Basic",
            "QT_LOGGING_RULES": "qml.debug=true",
            "HOME": str(home_dir),
            "XDG_STATE_HOME": str(state_dir),
            "XDG_CONFIG_HOME": str(config_dir),
            "XDG_CACHE_HOME": str(cache_dir),
            "XDG_RUNTIME_DIR": str(runtime_dir),
        }
        try:
            p = subprocess.run(
                ["qs", "-p", str(root / "test_motion.qml")],
                env=env,
                text=True,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                timeout=12,
            )
            out1 = p.stdout
        except subprocess.TimeoutExpired as e:
            out1 = (e.stdout or b"").decode(errors="replace") + "\nTIMEOUT"
        print("=== Normal motion ===")
        print(out1)

        # Second pass with animationMultiplier = 0.0 (reducedMotion = true)
        (config_dir / "illogical-impulse/config.json").write_text(json.dumps({
            "language": {"ui": "en_US"},
            "appearance": {"animationMultiplier": 0.0},
        }))
        (root / "test_reduced.qml").write_text(
            """import QtQuick
import QtQuick.Controls
import Quickshell
import qs.modules.common
import qs.modules.common.video
import qs.video
import qs.video.home

ShellRoot {
    id: testRoot
    property int failures: 0

    function check(cond, msg) {
        if (!cond) {
            testRoot.failures++;
            console.log("FAIL " + msg);
        } else {
            console.log("PASS " + msg);
        }
    }

    FloatingWindow {
        implicitWidth: 1200
        implicitHeight: 760
        visible: true

        HomeShell {
            id: shell
            anchors.fill: parent
            focus: true
        }
    }

    Timer {
        interval: 400
        running: true
        repeat: false
        onTriggered: {
            testRoot.check(VideoStyle.reducedMotion === true, "reducedMotion enabled via config");
            VideoStore.page = "settings";
            testRoot.check(shell._shownPage === "settings", "reducedMotion switched page immediately (got " + shell._shownPage + ")");
            testRoot.check(shell._pageOpacity === 1.0, "reducedMotion opacity immediate");
            testRoot.check(shell._pageShiftY === 0.0, "reducedMotion shift immediate");
            console.log("SUMMARY failures=" + testRoot.failures);
            Qt.quit();
        }
    }
}
""",
            encoding="utf-8",
        )
        try:
            p2 = subprocess.run(
                ["qs", "-p", str(root / "test_reduced.qml")],
                env=env,
                text=True,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                timeout=12,
            )
            out2 = p2.stdout
        except subprocess.TimeoutExpired as e:
            out2 = (e.stdout or b"").decode(errors="replace") + "\nTIMEOUT"
        print("=== Reduced motion ===")
        print(out2)

        ok1 = "SUMMARY failures=0" in out1 and "FAIL " not in out1 and "TIMEOUT" not in out1
        ok2 = "SUMMARY failures=0" in out2 and "FAIL " not in out2 and "TIMEOUT" not in out2
        return 0 if (ok1 and ok2) else 1


if __name__ == "__main__":
    sys.exit(main())
