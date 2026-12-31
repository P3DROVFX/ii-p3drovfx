#!/usr/bin/env python3
"""Runtime QtTest regression suite for PR #268 review feedback fixes."""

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
TEST_QML = II_ROOT / "tests" / "perfHotpaths" / "tst_PerfHotpathsFeedback.qml"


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


def strip_wlr_layershell(source: str) -> str:
    return re.sub(r"^\s*WlrLayershell\.[^\n]+\n", "", source, flags=re.M)


def build_qml_stub_tree(root: Path) -> Path:
    imports = root / "imports"

    # 1. Real GeniusLyrics.qml (symlinked directly)
    utils_dir = imports / "qs" / "modules" / "common" / "utils"
    utils_dir.mkdir(parents=True, exist_ok=True)
    os.symlink(II_ROOT / "modules" / "common" / "utils" / "GeniusLyrics.qml", utils_dir / "GeniusLyrics.qml")
    write_file(utils_dir / "qmldir", "module qs.modules.common.utils\nGeniusLyrics 1.0 GeniusLyrics.qml\n")

    # 2. Real TabletAppDrawerWindow.qml (WlrLayershell metadata stripped for offscreen qmltestrunner)
    drawer_dir = imports / "qs" / "modules" / "tablet" / "appDrawer"
    drawer_src = strip_wlr_layershell(
        (II_ROOT / "modules" / "tablet" / "appDrawer" / "TabletAppDrawerWindow.qml").read_text(encoding="utf-8")
    )
    write_file(drawer_dir / "TabletAppDrawerWindow.qml", drawer_src)
    write_file(
        drawer_dir / "TabletAppDrawerGestureController.qml",
        """pragma Singleton
import QtQuick
QtObject {
    property bool tracking: false
    property string activeScreenName: ""
    property real progress: 0
    property bool isSettledOpen: false
    function startTracking(s) { tracking = true; activeScreenName = s; }
    function updateProgress(p, v) { progress = p; }
    function endTracking(v, p) { tracking = false; }
    function cancelTracking() { tracking = false; }
    function dragDistance(h) { return Math.max(1, h); }
}
""",
    )
    write_file(
        drawer_dir / "TabletAppDragLaunchOverlay.qml",
        """import QtQuick
Item {
    property string screenName: ""
    property bool active: false
    property bool releasingKeyboard: false
    property real fade: 0
    function begin() {}
    function move() {}
    function end() {}
    function resetFade() { fade = 0; }
}
""",
    )
    write_file(
        drawer_dir / "qmldir",
        "\n".join(
            [
                "module qs.modules.tablet.appDrawer",
                "TabletAppDrawerWindow 1.0 TabletAppDrawerWindow.qml",
                "singleton TabletAppDrawerGestureController 1.0 TabletAppDrawerGestureController.qml",
                "TabletAppDragLaunchOverlay 1.0 TabletAppDragLaunchOverlay.qml",
            ]
        )
        + "\n",
    )

    # 3. Real Overview.qml (WlrLayershell metadata stripped + PanelWindow registration hook)
    overview_dir = imports / "qs" / "modules" / "ii" / "overview"
    overview_src = strip_wlr_layershell(
        (II_ROOT / "modules" / "ii" / "overview" / "Overview.qml").read_text(encoding="utf-8")
    ).replace(
        "root._overviewRevealInitialized = true;",
        "root._overviewRevealInitialized = true;\n                            OverviewTestHook.registerWindow(root);",
        1,
    ).replace(
        "Component.onDestruction: realOverviewLoader.setContentKeepAliveLater(false)",
        "Component.onDestruction: {\n                            OverviewTestHook.unregisterWindow(root);\n                            realOverviewLoader.setContentKeepAliveLater(false);\n                        }",
        1,
    )
    write_file(overview_dir / "Overview.qml", overview_src)
    write_file(
        overview_dir / "OverviewTestHook.qml",
        """pragma Singleton
import QtQuick
QtObject {
    property var windows: []
    function registerWindow(w) {
        const next = windows.slice();
        if (next.indexOf(w) === -1)
            next.push(w);
        windows = next;
    }
    function unregisterWindow(w) {
        windows = windows.filter(x => x !== w);
    }
}
""",
    )
    write_file(
        overview_dir / "SearchWidget.qml",
        """import QtQuick
Item {
    property bool keepAlive: false
    property bool isAiMode: false
    property bool isAnySpecialMode: false
    property bool surfaceAnimating: false
    property real shadowOpacity: 0
    property string surfaceMonitorName: ""
    implicitWidth: 320
    implicitHeight: 60
    width: implicitWidth
    height: implicitHeight
    function disableExpandAnimation() {}
    function focusSearchInput() {}
    function setSearchingText(t) {}
    function focusFirstItem() {}
    function handleEscape() { return false; }
}
""",
    )
    write_file(
        overview_dir / "OverviewWidget.qml",
        """import QtQuick
Item {
    property var panelWindow: null
    property int monitorIndex: 0
    implicitWidth: 200
    implicitHeight: 120
}
""",
    )
    write_file(
        overview_dir / "qmldir",
        "\n".join(
            [
                "module qs.modules.ii.overview",
                "Overview 1.0 Overview.qml",
                "singleton OverviewTestHook 1.0 OverviewTestHook.qml",
                "SearchWidget 1.0 SearchWidget.qml",
                "OverviewWidget 1.0 OverviewWidget.qml",
            ]
        )
        + "\n",
    )

    # qs (GlobalStates)
    write_file(imports / "qs" / "qmldir", "module qs\nsingleton GlobalStates 1.0 GlobalStates.qml\n")
    write_file(
        imports / "qs" / "GlobalStates.qml",
        """pragma Singleton
import QtQuick
QtObject {
    property bool screenLocked: false
    property bool appDrawerOpen: false
    property string activeAppDrawerMonitor: ""
    property string appDrawerTool: ""
    property string appDrawerQuery: ""
    property int appDrawerRequest: 0
    property bool overviewUsesAppDrawer: false
    property bool searchConnectActive: false
    property bool floatingNotchOwnsSearch: false
    property string overviewMonitor: "DP-1"
    property bool overviewOpen: false
    property bool overviewDragging: false
    property real gestureDragProgress: 0
    property real activeSearchHeight: 60
    property real activeSearchWidth: 320
    property bool searchCenterMode: false
    property bool searchPanelActive: false
    property string activeSearchQuery: ""
    property bool scrollingLayoutActive: false
    property bool searchOnlyMode: false
    property bool panelOpenedDirectly: false
    property bool superReleaseMightTrigger: false
    property bool islandOwnsSearch: false
    function otherTabletOverlayOnScreen(name) { return false; }
    function setTabletOverlayOnScreen(name, active) {}
    function overviewBackgroundControllerFor(name) { return null; }
    function setRealGnomeArea(name, rect) {}
    function toggleOverview() { overviewOpen = !overviewOpen; }
    function closeOverview() { overviewOpen = false; }
    function openOverview() { overviewOpen = true; }
    function toggleSearchOnly() {}
    function openSearchPanel(id) {}
    function toggleAppDrawerTool(m, id) {}
}
""",
    )

    # qs.services
    write_file(
        imports / "qs" / "services" / "qmldir",
        "\n".join(
            [
                "module qs.services",
                "singleton KeyringStorage 1.0 KeyringStorage.qml",
                "singleton GlobalFocusGrab 1.0 GlobalFocusGrab.qml",
                "singleton HyprlandData 1.0 HyprlandData.qml",
                "singleton LauncherSearch 1.0 LauncherSearch.qml",
                "singleton ScrollOverviewPlugin 1.0 ScrollOverviewPlugin.qml",
                "singleton SearchPanelRegistry 1.0 SearchPanelRegistry.qml",
                "singleton BarPlacement 1.0 BarPlacement.qml",
            ]
        )
        + "\n",
    )
    write_file(
        imports / "qs" / "services" / "KeyringStorage.qml",
        "pragma Singleton\nimport QtQuick\nQtObject { property var keyringData: ({ apiKeys: { genius: 'test-key' } }) }\n",
    )
    write_file(
        imports / "qs" / "services" / "GlobalFocusGrab.qml",
        "pragma Singleton\nimport QtQuick\nQtObject { function addDismissable(w) {} function removeDismissable(w) {} }\n",
    )
    write_file(
        imports / "qs" / "services" / "HyprlandData.qml",
        "pragma Singleton\nimport QtQuick\nQtObject { property var monitors: [] }\n",
    )
    write_file(
        imports / "qs" / "services" / "LauncherSearch.qml",
        "pragma Singleton\nimport QtQuick\nQtObject { property string query: \"\"; function collectReleasedResults() {} }\n",
    )
    write_file(
        imports / "qs" / "services" / "ScrollOverviewPlugin.qml",
        "pragma Singleton\nimport QtQuick\nQtObject { property bool hosting: false; function open() {} function close() {} }\n",
    )
    write_file(
        imports / "qs" / "services" / "SearchPanelRegistry.qml",
        "pragma Singleton\nimport QtQuick\nQtObject { property bool aiPolicyEnabled: false; function resolve(p) { return null; } }\n",
    )
    write_file(
        imports / "qs" / "services" / "BarPlacement.qml",
        "pragma Singleton\nimport QtQuick\nQtObject { property bool vertical: false; property bool bottom: false }\n",
    )

    # qs.modules.common + functions + widgets
    write_file(
        imports / "qs" / "modules" / "common" / "qmldir",
        "\n".join(
            [
                "module qs.modules.common",
                "singleton Appearance 1.0 Appearance.qml",
                "singleton Config 1.0 Config.qml",
                "singleton Directories 1.0 Directories.qml",
                "singleton PanelSchedule 1.0 PanelSchedule.qml",
            ]
        )
        + "\n",
    )
    write_file(
        imports / "qs" / "modules" / "common" / "Appearance.qml",
        """pragma Singleton
import QtQuick
QtObject {
    property real animMultiplier: 1.0
    readonly property QtObject colors: QtObject {
        readonly property color colLayer0: "#111111"
    }
    readonly property QtObject sizes: QtObject {
        readonly property int barHeight: 40
        readonly property int verticalBarWindowWidth: 48
        readonly property int elevationMargin: 10
    }
    readonly property QtObject animationCurves: QtObject {
        readonly property list<real> expressiveFastSpatial: [0.2, 0.0, 0.0, 1.0, 1.0, 1.0]
        readonly property list<real> emphasizedAccel: [0.3, 0.0, 0.8, 0.15, 1.0, 1.0]
        readonly property list<real> emphasizedDecel: [0.05, 0.7, 0.1, 1.0, 1.0, 1.0]
    }
    readonly property QtObject animation: QtObject {
        readonly property QtObject elementMoveSmall: QtObject {
            readonly property int duration: 60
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
        appearance: { transparency: { enable: false } },
        tablet: { appDrawer: { edgeDragHeight: 8 } },
        overview: { enable: true, animationStyle: "bounce" },
        bar: { dynamicIsland: { notchMode: { enable: false } } },
        hacks: { arbitraryRaceConditionDelay: 20 },
        search: {
            centerVerticalRatio: 0.35,
            suggestions: { enable: false },
            prefix: { clipboard: ";", emojis: ":", bluetooth: "bt ", materialSymbols: "ms ", translator: "tr ", typingTest: "tt ", ai: "/" }
        }
    })
}
""",
    )
    write_file(
        imports / "qs" / "modules" / "common" / "Directories.qml",
        "pragma Singleton\nimport QtQuick\nQtObject { property string geniusLyricsScriptPath: '/tmp/genius.js' }\n",
    )
    write_file(
        imports / "qs" / "modules" / "common" / "PanelSchedule.qml",
        "pragma Singleton\nimport QtQuick\nQtObject { property bool bootSettled: true }\n",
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
        imports / "qs" / "modules" / "common" / "widgets" / "qmldir",
        "module qs.modules.common.widgets\nDummyWidget 1.0 DummyWidget.qml\n",
    )
    write_file(
        imports / "qs" / "modules" / "common" / "widgets" / "DummyWidget.qml",
        "import QtQuick\nItem {}\n",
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
                "LazyLoader 1.0 LazyLoader.qml",
                "PanelAnchors 1.0 PanelAnchors.qml",
                "PanelMargins 1.0 PanelMargins.qml",
                "PanelWindow 1.0 PanelWindow.qml",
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
Item {
    id: varRoot
    property var model: []
    default property Component delegate: null
    property var instances: []
    function rebuild() {
        for (let i = 0; i < instances.length; i++) {
            if (instances[i])
                instances[i].destroy();
        }
        const created = [];
        const items = model ?? [];
        for (let i = 0; i < items.length; i++) {
            if (delegate) {
                const obj = delegate.createObject(varRoot, { modelData: items[i] });
                if (obj)
                    created.push(obj);
            }
        }
        instances = created;
    }
    onModelChanged: rebuild()
    Component.onCompleted: rebuild()
}
""",
    )
    write_file(
        qs_dir / "LazyLoader.qml",
        """import QtQuick
QtObject {
    id: ll
    property bool active: false
    property Component component: null
    property var item: null
    function sync() {
        if (active && !item && component) {
            item = component.createObject(ll);
        } else if (!active && item) {
            const old = item;
            item = null;
            old.destroy();
        }
    }
    onActiveChanged: sync()
    Component.onCompleted: sync()
    Component.onDestruction: {
        if (item) {
            item.destroy();
            item = null;
        }
    }
}
""",
    )
    write_file(
        qs_dir / "PanelAnchors.qml",
        "import QtQuick\nQtObject { property bool top: false; property bool bottom: false; property bool left: false; property bool right: false }\n",
    )
    write_file(
        qs_dir / "PanelMargins.qml",
        "import QtQuick\nQtObject { property real top: 0; property real bottom: 0; property real left: 0; property real right: 0 }\n",
    )
    write_file(
        qs_dir / "PanelWindow.qml",
        """import QtQuick
QtObject {
    default property list<QtObject> data
    property var screen: null
    property bool visible: false
    property real width: screen?.width ?? 1920
    property real height: screen?.height ?? 1080
    property color color: "transparent"
    property int exclusionMode: 0
    property var mask: null
    readonly property PanelAnchors anchors: PanelAnchors {}
    readonly property PanelMargins margins: PanelMargins {}
}
""",
    )
    write_file(qs_dir / "Region.qml", "import QtQuick\nQtObject { property var item: null }\n")
    write_file(qs_dir / "ExclusionMode.qml", "import QtQuick\nQtObject { enum Mode { Ignore } }\n")
    write_file(qs_dir / "Quickshell.qml", "pragma Singleton\nimport QtQuick\nQtObject { property var screens: [] }\n")

    # Quickshell.Io stubs with ProcessTestHook
    qs_io = qs_dir / "Io"
    write_file(
        qs_io / "qmldir",
        "\n".join(
            [
                "module Quickshell.Io",
                "singleton ProcessTestHook 1.0 ProcessTestHook.qml",
                "Process 1.0 Process.qml",
                "StdioCollector 1.0 StdioCollector.qml",
                "IpcHandler 1.0 IpcHandler.qml",
            ]
        )
        + "\n",
    )
    write_file(
        qs_io / "ProcessTestHook.qml",
        """pragma Singleton
import QtQuick
QtObject {
    property int spawnCount: 0
    property var lastProcess: null
    function finishLast(output, exitCode) {
        if (!lastProcess)
            return;
        const p = lastProcess;
        if (p.stdout) {
            p.stdout.text = output;
            p.stdout.streamFinished();
        }
        p.running = false;
        p.exited(exitCode, 0);
    }
}
""",
    )
    write_file(
        qs_io / "Process.qml",
        """import QtQuick
QtObject {
    id: proc
    property bool running: false
    property var command: []
    property var stdout: null
    signal exited(int exitCode, int exitStatus)
    onRunningChanged: {
        if (running) {
            ProcessTestHook.spawnCount += 1;
            ProcessTestHook.lastProcess = proc;
        }
    }
}
""",
    )
    write_file(qs_io / "StdioCollector.qml", "import QtQuick\nQtObject { property string text: \"\"; signal streamFinished() }\n")
    write_file(qs_io / "IpcHandler.qml", "import QtQuick\nQtObject { property string target: \"\" }\n")

    # Quickshell.Wayland stubs
    qs_wl = qs_dir / "Wayland"
    write_file(
        qs_wl / "qmldir",
        "\n".join(
            [
                "module Quickshell.Wayland",
                "ScreencopyView 1.0 ScreencopyView.qml",
                "WlrLayer 1.0 WlrLayer.qml",
                "WlrKeyboardFocus 1.0 WlrKeyboardFocus.qml",
            ]
        )
        + "\n",
    )
    write_file(
        qs_wl / "ScreencopyView.qml",
        "import QtQuick\nItem { property var captureSource: null; property bool live: false; property bool hasContent: false; function captureFrame() {} }\n",
    )
    write_file(qs_wl / "WlrLayer.qml", "import QtQuick\nQtObject { enum Layer { Overlay } }\n")
    write_file(qs_wl / "WlrKeyboardFocus.qml", "import QtQuick\nQtObject { enum Focus { None, Exclusive, OnDemand } }\n")

    # Quickshell.Hyprland stubs
    qs_hl = qs_dir / "Hyprland"
    write_file(
        qs_hl / "qmldir",
        "\n".join(
            [
                "module Quickshell.Hyprland",
                "singleton Hyprland 1.0 Hyprland.qml",
                "HyprlandMonitor 1.0 HyprlandMonitor.qml",
                "HyprlandFocusGrab 1.0 HyprlandFocusGrab.qml",
                "GlobalShortcut 1.0 GlobalShortcut.qml",
            ]
        )
        + "\n",
    )
    write_file(
        qs_hl / "Hyprland.qml",
        "pragma Singleton\nimport QtQuick\nQtObject { property var focusedMonitor: ({ name: 'DP-1' }); function monitorFor(s) { return null; } }\n",
    )
    write_file(qs_hl / "HyprlandMonitor.qml", "import QtQuick\nQtObject { property string name: '' }\n")
    write_file(qs_hl / "HyprlandFocusGrab.qml", "import QtQuick\nQtObject { property var windows: []; property bool active: false }\n")
    write_file(qs_hl / "GlobalShortcut.qml", "import QtQuick\nQtObject { property string name: ''; property string description: ''; signal pressed(); signal released() }\n")

    return imports


class PerfHotpathsFeedbackTests(unittest.TestCase):
    def test_qml_runtime_regressions(self) -> None:
        runner = find_qmltestrunner()
        with tempfile.TemporaryDirectory(prefix="qs-perf-hotpaths-") as tmp:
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
