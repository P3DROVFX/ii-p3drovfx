#!/usr/bin/env python3
"""Unit tests for LockScreen sleepShade fallback guards (active lock vs rejected/no lock)."""

from __future__ import annotations

import os
import re
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

TESTS_DIR = Path(__file__).resolve().parent
II_ROOT = TESTS_DIR.parents[1]
TEST_QML = II_ROOT / "tests" / "lockScreen" / "tst_LockScreenSleepShade.qml"
LOCKSCREEN_QML = II_ROOT / "modules" / "common" / "panels" / "lock" / "LockScreen.qml"


def find_qmltestrunner() -> str:
    for candidate in (
        shutil.which("qmltestrunner-qt6"),
        shutil.which("qmltestrunner"),
        "/usr/lib/qt6/bin/qmltestrunner",
        "/usr/lib64/qt6/bin/qmltestrunner",
    ):
        if candidate and os.path.isfile(candidate) and os.access(candidate, os.X_OK):
            return candidate
    raise unittest.SkipTest("qmltestrunner not found")


def write_file(path: Path, content: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content, encoding="utf-8")


def build_qml_stub_tree(root: Path) -> Path:
    imports = root / "imports"

    # Strip Wayland attached WlrLayershell.* lines (pure layer-shell metadata on PanelWindow)
    # so the real LockScreen.qml logic runs unmodified under offscreen qmltestrunner.
    lock_src = LOCKSCREEN_QML.read_text(encoding="utf-8")
    lock_src = re.sub(r"^\s*WlrLayershell\.[^\n]+\n", "", lock_src, flags=re.M)
    lock_src = lock_src.replace("import Qt5Compat.GraphicalEffects\n", "")

    lock_dir = imports / "qs" / "modules" / "common" / "panels" / "lock"
    write_file(
        lock_dir / "qmldir",
        "module qs.modules.common.panels.lock\nLockScreen 1.0 LockScreen.qml\nLockContext 1.0 LockContext.qml\n",
    )
    write_file(lock_dir / "LockScreen.qml", lock_src)
    write_file(
        lock_dir / "LockContext.qml",
        """import QtQuick
QtObject {
    default property list<QtObject> data
    enum ActionEnum { Unlock, Poweroff, Reboot }
    property string currentText: ""
    property string _remotePassword: ""
    property bool alsoInhibitIdle: false
    signal unlocked(int targetAction)
    signal shouldReFocus()
    function reset() {}
    function tryFingerUnlock() {}
    function suspendFingerUnlock() {}
}
""",
    )

    # qs (GlobalStates)
    write_file(imports / "qs" / "qmldir", "module qs\nsingleton GlobalStates 1.0 GlobalStates.qml\n")
    write_file(
        imports / "qs" / "GlobalStates.qml",
        """pragma Singleton
import QtQuick
QtObject {
    property bool screenLocked: false
    property bool overlayOpen: false
    property bool workspaceRestoreInProgress: false
    property real lockEdgeProgress: 0
    property int lockEdgeDuration: 200
    property var activeLockContext: null
    function noteLock(source) {}
}
""",
    )

    # qs.services
    write_file(
        imports / "qs" / "services" / "qmldir",
        "\n".join(
            [
                "module qs.services",
                "singleton Idle 1.0 Idle.qml",
                "singleton KeyringStorage 1.0 KeyringStorage.qml",
                "singleton Session 1.0 Session.qml",
            ]
        )
        + "\n",
    )
    write_file(
        imports / "qs" / "services" / "Idle.qml",
        "pragma Singleton\nimport QtQuick\nQtObject { property bool inhibit: false; function toggleInhibit(v) {} }\n",
    )
    write_file(
        imports / "qs" / "services" / "KeyringStorage.qml",
        "pragma Singleton\nimport QtQuick\nQtObject { function fetchKeyringData() {} }\n",
    )
    write_file(
        imports / "qs" / "services" / "Session.qml",
        "pragma Singleton\nimport QtQuick\nQtObject { function poweroff() {} function reboot() {} }\n",
    )

    # qs.modules.common + functions
    write_file(
        imports / "qs" / "modules" / "common" / "qmldir",
        "\n".join(
            [
                "module qs.modules.common",
                "singleton Appearance 1.0 Appearance.qml",
                "singleton Config 1.0 Config.qml",
                "singleton Persistent 1.0 Persistent.qml",
            ]
        )
        + "\n",
    )
    write_file(
        imports / "qs" / "modules" / "common" / "Appearance.qml",
        """pragma Singleton
import QtQuick
QtObject {
    property bool reducedMotion: false
    readonly property QtObject colors: QtObject {
        readonly property color colLayer0Base: "#000000"
    }
    readonly property QtObject animation: QtObject {
        readonly property QtObject elementMoveFast: QtObject {
            readonly property Component numberAnimation: Component {
                NumberAnimation { duration: 10 }
            }
        }
    }
}
""",
    )
    write_file(
        imports / "qs" / "modules" / "common" / "Config.qml",
        """pragma Singleton
import QtQuick
QtObject {
    property bool ready: true
    property var options: ({
        lock: {
            useHyprlock: false,
            launchOnStartup: false,
            security: { unlockKeyring: false }
        }
    })
}
""",
    )
    write_file(
        imports / "qs" / "modules" / "common" / "Persistent.qml",
        """pragma Singleton
import QtQuick
QtObject {
    property bool ready: true
    property bool isNewHyprlandInstance: false
}
""",
    )
    write_file(
        imports / "qs" / "modules" / "common" / "functions" / "qmldir",
        "module qs.modules.common.functions\nsingleton ColorUtils 1.0 ColorUtils.qml\n",
    )
    write_file(
        imports / "qs" / "modules" / "common" / "functions" / "ColorUtils.qml",
        "pragma Singleton\nimport QtQuick\nQtObject {}\n",
    )

    # Quickshell stubs
    qs_dir = imports / "Quickshell"
    write_file(
        qs_dir / "qmldir",
        "\n".join(
            [
                "module Quickshell",
                "Scope 1.0 Scope.qml",
                "Variants 1.0 Variants.qml",
                "PanelWindow 1.0 PanelWindow.qml",
                "PanelAnchors 1.0 PanelAnchors.qml",
                "ShellScreen 1.0 ShellScreen.qml",
                "Region 1.0 Region.qml",
                "ExclusionMode 1.0 ExclusionMode.qml",
                "singleton Quickshell 1.0 Quickshell.qml",
            ]
        )
        + "\n",
    )
    write_file(qs_dir / "Scope.qml", "import QtQuick\nQtObject { default property list<QtObject> data }\n")
    write_file(
        qs_dir / "Variants.qml",
        """import QtQuick
QtObject {
    property var model: []
    default property Component delegate: null
    property var instances: []
}
""",
    )
    write_file(
        qs_dir / "PanelAnchors.qml",
        """import QtQuick
QtObject {
    property bool top: false
    property bool bottom: false
    property bool left: false
    property bool right: false
}
""",
    )
    write_file(
        qs_dir / "PanelWindow.qml",
        """import QtQuick
QtObject {
    default property list<QtObject> data
    property var screen: null
    property bool visible: false
    property color color: "transparent"
    property int exclusionMode: 0
    property var mask: null
    property bool backingWindowVisible: visible
    readonly property PanelAnchors anchors: PanelAnchors {}
}
""",
    )
    write_file(qs_dir / "ShellScreen.qml", "import QtQuick\nQtObject { property string name: \"DP-1\" }\n")
    write_file(qs_dir / "Region.qml", "import QtQuick\nQtObject {}\n")
    write_file(qs_dir / "ExclusionMode.qml", "import QtQuick\nQtObject { enum Mode { Ignore } }\n")
    write_file(
        qs_dir / "Quickshell.qml",
        """pragma Singleton
import QtQuick
QtObject {
    property var screens: []
    function shellPath(p) { return p; }
    function execDetached(cmd) {}
}
""",
    )

    # Quickshell.Io stubs
    qs_io = qs_dir / "Io"
    write_file(
        qs_io / "qmldir",
        "\n".join(
            [
                "module Quickshell.Io",
                "Process 1.0 Process.qml",
                "StdioCollector 1.0 StdioCollector.qml",
                "IpcHandler 1.0 IpcHandler.qml",
            ]
        )
        + "\n",
    )
    write_file(
        qs_io / "Process.qml",
        """import QtQuick
QtObject {
    property bool running: false
    property var command: []
    property var stderr: null
    signal exited(int exitCode, int exitStatus)
    function exec(arg) {}
}
""",
    )
    write_file(qs_io / "StdioCollector.qml", "import QtQuick\nQtObject { property string text: \"\"; signal streamFinished() }\n")
    write_file(qs_io / "IpcHandler.qml", "import QtQuick\nQtObject { property string target: \"\" }\n")

    # Quickshell.Wayland stubs with controllable test hook
    qs_wl = qs_dir / "Wayland"
    write_file(
        qs_wl / "qmldir",
        "\n".join(
            [
                "module Quickshell.Wayland",
                "singleton WaylandTestHook 1.0 WaylandTestHook.qml",
                "WlSessionLock 1.0 WlSessionLock.qml",
                "WlSessionLockSurface 1.0 WlSessionLockSurface.qml",
                "WlrLayer 1.0 WlrLayer.qml",
                "WlrKeyboardFocus 1.0 WlrKeyboardFocus.qml",
            ]
        )
        + "\n",
    )
    write_file(
        qs_wl / "WaylandTestHook.qml",
        """pragma Singleton
import QtQuick
QtObject {
    property bool rejectLocks: false
    property bool createSurfaces: true
    property bool autoSecure: false
    property var lastLock: null
}
""",
    )
    write_file(
        qs_wl / "WlSessionLock.qml",
        """import QtQuick
QtObject {
    id: lockObj
    property bool locked: false
    property bool secure: false
    property Component surface: null
    property var _surfaces: []

    function destroySurfaces() {
        for (let i = 0; i < _surfaces.length; i++) {
            if (_surfaces[i])
                _surfaces[i].destroy();
        }
        _surfaces = [];
    }

    Component.onCompleted: WaylandTestHook.lastLock = lockObj

    onLockedChanged: {
        if (locked) {
            if (WaylandTestHook.rejectLocks) {
                destroySurfaces();
                secure = false;
                locked = false;
                return;
            }
            if (WaylandTestHook.createSurfaces && surface && _surfaces.length === 0) {
                const inst = surface.createObject(lockObj);
                if (inst)
                    _surfaces = [inst];
            }
            if (WaylandTestHook.autoSecure)
                secure = true;
        } else {
            destroySurfaces();
            secure = false;
        }
    }
}
""",
    )
    write_file(
        qs_wl / "WlSessionLockSurface.qml",
        """import QtQuick
Item {
    property color color: "transparent"
    property var screen: ({ name: "DP-1" })
}
""",
    )
    write_file(qs_wl / "WlrLayer.qml", "import QtQuick\nQtObject { enum Layer { Overlay } }\n")
    write_file(qs_wl / "WlrKeyboardFocus.qml", "import QtQuick\nQtObject { enum Focus { None } }\n")

    # Quickshell.Hyprland stubs
    qs_hl = qs_dir / "Hyprland"
    write_file(qs_hl / "qmldir", "module Quickshell.Hyprland\nGlobalShortcut 1.0 GlobalShortcut.qml\n")
    write_file(
        qs_hl / "GlobalShortcut.qml",
        """import QtQuick
QtObject {
    property string name: ""
    property string description: ""
    signal pressed()
}
""",
    )

    return imports


class LockScreenSleepShadeTests(unittest.TestCase):
    def test_sleep_shade_fallbacks(self) -> None:
        runner = find_qmltestrunner()
        with tempfile.TemporaryDirectory(prefix="qs-lock-sleepshade-") as tmp:
            imports = build_qml_stub_tree(Path(tmp))
            env = os.environ.copy()
            env["QT_QPA_PLATFORM"] = "offscreen"
            env["QT_QPA_PLATFORMTHEME"] = ""
            env.pop("DBUS_SESSION_BUS_ADDRESS", None)
            cmd = [runner, "-platform", "offscreen", "-import", str(imports), "-input", str(TEST_QML)]
            proc = subprocess.run(cmd, env=env, capture_output=True, text=True, timeout=30)
            if proc.returncode != 0:
                self.fail(f"qmltestrunner failed ({proc.returncode}):\nSTDOUT:\n{proc.stdout}\nSTDERR:\n{proc.stderr}")


if __name__ == "__main__":
    unittest.main()
