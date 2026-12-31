#!/usr/bin/env python3
"""Unit and contract tests for pausing off-screen dashboard/loading/media animations."""

from __future__ import annotations

import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

TESTS_DIR = Path(__file__).resolve().parent
II_ROOT = TESTS_DIR.parents[1]
TEST_QML = II_ROOT / "tests" / "dashboardIcons" / "tst_HiddenAnimationsLive.qml"


def find_qmltestrunner() -> str:
    for candidate in (
        shutil.which("qmltestrunner-qt6"),
        shutil.which("qmltestrunner"),
        "/usr/lib/qt6/bin/qmltestrunner",
    ):
        if candidate and os.path.isfile(candidate) and os.access(candidate, os.X_OK):
            return candidate
    raise unittest.SkipTest("qmltestrunner not found")


def write_file(path: Path, content: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content, encoding="utf-8")


def build_qml_stub_tree(root: Path) -> Path:
    imports = root / "imports"
    icons_src = II_ROOT / "modules" / "ii" / "bar" / "widgets" / "dashboard" / "icons"
    icons_dst = imports / "qs" / "modules" / "ii" / "bar" / "widgets" / "dashboard" / "icons"
    icons_dst.mkdir(parents=True, exist_ok=True)
    icon_qmldir_lines = ["module qs.modules.ii.bar.widgets.dashboard.icons"]
    for qml_file in sorted(icons_src.glob("*.qml")):
        os.symlink(qml_file, icons_dst / qml_file.name)
        icon_qmldir_lines.append(f"{qml_file.stem} 1.0 {qml_file.name}")
    write_file(icons_dst / "qmldir", "\n".join(icon_qmldir_lines) + "\n")

    # Root qs module (GlobalStates)
    write_file(imports / "qs" / "qmldir", "module qs\nsingleton GlobalStates 1.0 GlobalStates.qml\n")
    write_file(
        imports / "qs" / "GlobalStates.qml",
        """pragma Singleton
import QtQuick
QtObject {
    property bool dashboardWifiDialogOpen: false
    property bool dashboardBluetoothDialogOpen: false
    property bool alarmRinging: false
}
""",
    )

    # qs.services module
    write_file(
        imports / "qs" / "services" / "qmldir",
        "\n".join(
            [
                "module qs.services",
                "singleton Audio 1.0 Audio.qml",
                "singleton BluetoothStatus 1.0 BluetoothStatus.qml",
                "singleton DashboardIconCues 1.0 DashboardIconCues.qml",
                "singleton DnsOverTls 1.0 DnsOverTls.qml",
                "singleton EasyEffects 1.0 EasyEffects.qml",
                "singleton Hotspot 1.0 Hotspot.qml",
                "singleton Idle 1.0 Idle.qml",
                "singleton Network 1.0 Network.qml",
                "singleton NetworkState 1.0 NetworkState.qml",
                "singleton Notifications 1.0 Notifications.qml",
                "singleton SongRec 1.0 SongRec.qml",
                "singleton TailscaleService 1.0 TailscaleService.qml",
                "singleton TimerService 1.0 TimerService.qml",
                "singleton VpnService 1.0 VpnService.qml",
            ]
        )
        + "\n",
    )
    write_file(
        imports / "qs" / "services" / "Audio.qml",
        """pragma Singleton
import QtQuick
QtObject {
    property var sink: null
    property var source: null
}
""",
    )
    write_file(
        imports / "qs" / "services" / "BluetoothStatus.qml",
        """pragma Singleton
import QtQuick
QtObject {
    property bool available: true
    property bool enabled: true
    property bool connected: false
    property bool discovering: false
}
""",
    )
    write_file(
        imports / "qs" / "services" / "DashboardIconCues.qml",
        """pragma Singleton
import QtQuick
QtObject {
    signal cue(string channel, string name)
}
""",
    )
    write_file(
        imports / "qs" / "services" / "DnsOverTls.qml",
        """pragma Singleton
import QtQuick
QtObject {
    property bool active: false
    property bool busy: false
}
""",
    )
    write_file(
        imports / "qs" / "services" / "EasyEffects.qml",
        """pragma Singleton
import QtQuick
QtObject { property bool active: false }
""",
    )
    write_file(
        imports / "qs" / "services" / "Hotspot.qml",
        """pragma Singleton
import QtQuick
QtObject { property bool running: false }
""",
    )
    write_file(
        imports / "qs" / "services" / "Idle.qml",
        """pragma Singleton
import QtQuick
QtObject { property bool inhibit: false }
""",
    )
    write_file(
        imports / "qs" / "services" / "Network.qml",
        """pragma Singleton
import QtQuick
QtObject {
    property bool ready: true
    property bool ethernet: false
    property string wifiStatus: "connected"
    property int networkStrength: 80
}
""",
    )
    write_file(
        imports / "qs" / "services" / "NetworkState.qml",
        """pragma Singleton
import QtQuick
QtObject { property bool wiredConnecting: false }
""",
    )
    write_file(
        imports / "qs" / "services" / "Notifications.qml",
        """pragma Singleton
import QtQuick
QtObject {
    property bool silent: false
    property int unread: 0
}
""",
    )
    write_file(
        imports / "qs" / "services" / "SongRec.qml",
        """pragma Singleton
import QtQuick
QtObject { property bool running: false }
""",
    )
    write_file(
        imports / "qs" / "services" / "TailscaleService.qml",
        """pragma Singleton
import QtQuick
QtObject { property bool active: false }
""",
    )
    write_file(
        imports / "qs" / "services" / "TimerService.qml",
        """pragma Singleton
import QtQuick
QtObject {
    property bool pomodoroRunning: false
    property bool pomodoroBreak: false
    property bool stopwatchRunning: false
    property var stopwatchLaps: []
    property var countdowns: []
    property int countdownTick: 0
    function countdownSecondsLeft(item) { return 0; }
    function countdownProgress(item) { return 0; }
}
""",
    )
    write_file(
        imports / "qs" / "services" / "VpnService.qml",
        """pragma Singleton
import QtQuick
QtObject { property bool active: false }
""",
    )

    # qs.modules.common + functions + widgets (real MaterialLoadingIndicator!)
    write_file(
        imports / "qs" / "modules" / "common" / "qmldir",
        "module qs.modules.common\nsingleton Appearance 1.0 Appearance.qml\nsingleton Config 1.0 Config.qml\nsingleton Persistent 1.0 Persistent.qml\n",
    )
    write_file(
        imports / "qs" / "modules" / "common" / "Appearance.qml",
        """pragma Singleton
import QtQuick
QtObject {
    readonly property QtObject colors: QtObject {
        readonly property color colPrimaryContainer: "#223344"
        readonly property color colOnPrimaryContainer: "#ffffff"
    }
    readonly property QtObject animationCurves: QtObject {
        readonly property var standard: [0.2, 0.0, 0.0, 1.0, 1.0, 1.0]
    }
    readonly property QtObject animation: QtObject {
        readonly property QtObject elementMoveFast: QtObject {
            readonly property Component numberAnimation: Component {
                NumberAnimation { duration: 100 }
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
QtObject { property bool ready: true }
""",
    )
    write_file(
        imports / "qs" / "modules" / "common" / "Persistent.qml",
        """pragma Singleton
import QtQuick
QtObject {
    property bool ready: true
    property var states: ({ alarms: [] })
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
    write_file(
        imports / "qs" / "modules" / "common" / "models" / "hyprland" / "qmldir",
        "module qs.modules.common.models.hyprland\nHyprlandConfigOption 1.0 HyprlandConfigOption.qml\n",
    )
    write_file(
        imports / "qs" / "modules" / "common" / "models" / "hyprland" / "HyprlandConfigOption.qml",
        """import QtQuick
QtObject {
    property string key: ""
    property bool value: true
}
""",
    )
    widgets_dst = imports / "qs" / "modules" / "common" / "widgets"
    write_file(
        widgets_dst / "qmldir",
        "module qs.modules.common.widgets\nMaterialLoadingIndicator 1.0 MaterialLoadingIndicator.qml\nMaterialShape 1.0 MaterialShape.qml\n",
    )
    os.symlink(
        II_ROOT / "modules" / "common" / "widgets" / "MaterialLoadingIndicator.qml",
        widgets_dst / "MaterialLoadingIndicator.qml",
    )
    write_file(
        widgets_dst / "MaterialShape.qml",
        """import QtQuick
Item {
    enum Shape { SoftBurst, Cookie9Sided, Pentagon, Pill, Sunny, Cookie4Sided, Oval }
    property int shape: MaterialShape.Shape.SoftBurst
    property real implicitSize: 32
    property color color: "white"
    property var animation: null
    implicitWidth: implicitSize
    implicitHeight: implicitSize
}
""",
    )

    # Quickshell.Services.UPower stub
    write_file(
        imports / "Quickshell" / "Services" / "UPower" / "qmldir",
        "module Quickshell.Services.UPower\nsingleton PowerProfiles 1.0 PowerProfiles.qml\nPowerProfile 1.0 PowerProfile.qml\n",
    )
    write_file(
        imports / "Quickshell" / "Services" / "UPower" / "PowerProfile.qml",
        """import QtQuick
QtObject {
    readonly property int PowerSaver: 0
    readonly property int Balanced: 1
    readonly property int Performance: 2
}
""",
    )
    write_file(
        imports / "Quickshell" / "Services" / "UPower" / "PowerProfiles.qml",
        """pragma Singleton
import QtQuick
QtObject {
    property int profile: 1
}
""",
    )

    return imports


class HiddenAnimationsLiveTests(unittest.TestCase):
    def test_qml_runtime_live_gating(self) -> None:
        runner = find_qmltestrunner()
        with tempfile.TemporaryDirectory(prefix="qs-hidden-anim-test-") as tmp:
            imports = build_qml_stub_tree(Path(tmp))
            env = os.environ.copy()
            env["QT_QPA_PLATFORM"] = "offscreen"
            env["QT_QPA_PLATFORMTHEME"] = ""
            env.pop("DBUS_SESSION_BUS_ADDRESS", None)
            cmd = [runner, "-platform", "offscreen", "-import", str(imports), "-input", str(TEST_QML)]
            proc = subprocess.run(cmd, env=env, capture_output=True, text=True, timeout=30)
            if proc.returncode != 0:
                self.fail(f"qmltestrunner failed ({proc.returncode}):\nSTDOUT:\n{proc.stdout}\nSTDERR:\n{proc.stderr}")

    def test_bar_dock_and_media_widget_contracts(self) -> None:
        for rel in (
            "modules/ii/topLayer/TopLayerPanel.qml",
            "modules/ii/bar/core/BarWindow.qml",
            "modules/ii/verticalBar/VerticalBar.qml",
        ):
            text = (II_ROOT / rel).read_text(encoding="utf-8")
            self.assertIn("readonly property bool barLive:", text, rel)
            self.assertIn("barMotion.shown", text, rel)
            self.assertIn("barMotion.alpha > 0.01", text, rel)

        dock_tile = (II_ROOT / "modules/ii/dock/utilities/DashboardTile.qml").read_text(encoding="utf-8")
        self.assertIn("live: tile.live", dock_tile)

        for rel in (
            "modules/ii/bar/widgets/dashboard/VerticalDashboardPanelButton.qml",
            "modules/ii/bar/widgets/dashboard/DashboardPanelButton.qml",
            "modules/ii/bar/widgets/dashboard/ExpressiveDashboardPanelButton.qml",
            "modules/ii/bar/widgets/dashboard/OrbsDashboardPanelButton.qml",
            "modules/ii/bar/widgets/dashboard/SculptDashboardPanelButton.qml",
        ):
            text = (II_ROOT / rel).read_text(encoding="utf-8")
            self.assertIn("readonly property bool barLive:", text, rel)
            self.assertRegex(text, r"live:\s*(root|rightSidebarButton)\.barLive", rel)

        media_widget = (II_ROOT / "modules/ii/background/widgets/media/MediaWidget.qml").read_text(encoding="utf-8")
        self.assertIn("live: root.live && (root.currentPlayer?.isPlaying ?? false)", media_widget)


if __name__ == "__main__":
    unittest.main()
