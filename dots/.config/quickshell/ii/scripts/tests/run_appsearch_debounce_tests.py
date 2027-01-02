#!/usr/bin/env python3
"""Unit tests verifying AppSearch rebuilds once per DesktopEntries scan via applicationsChanged."""

from __future__ import annotations

import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

TESTS_DIR = Path(__file__).resolve().parent
II_ROOT = TESTS_DIR.parents[1]
TEST_QML = II_ROOT / "tests" / "appSearch" / "tst_AppSearchDebounce.qml"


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

    # Quickshell & Quickshell.Io stubs
    qs_dir = imports / "Quickshell"
    write_file(
        qs_dir / "qmldir",
        "\n".join(
            [
                "module Quickshell",
                "Singleton 1.0 Singleton.qml",
                "DesktopEntry 1.0 DesktopEntry.qml",
                "singleton DesktopEntries 1.0 DesktopEntries.qml",
                "singleton Quickshell 1.0 Quickshell.qml",
            ]
        )
        + "\n",
    )
    write_file(
        qs_dir / "Singleton.qml",
        "import QtQuick\nQtObject {\n    default property list<QtObject> data\n}\n",
    )
    write_file(
        qs_dir / "DesktopEntry.qml",
        """import QtQuick
QtObject {
    property string id: ""
    property string name: ""
    property string icon: ""
    property var command: []
    property bool noDisplay: false
}
""",
    )
    write_file(
        qs_dir / "DesktopEntries.qml",
        """pragma Singleton
import QtQuick
QtObject {
    id: root
    property int valuesChangedCount: 0
    property int applicationsChangedCount: 0
    property QtObject applications: QtObject {
        property var values: []
        onValuesChanged: root.valuesChangedCount += 1
    }
    onApplicationsChanged: root.applicationsChangedCount += 1

    function resetSignalCounts() {
        root.valuesChangedCount = 0;
        root.applicationsChangedCount = 0;
    }

    // Mirrors real Quickshell (desktopentry.cpp onScanCompleted):
    // ObjectModel.diffUpdate() emits valuesChanged per incremental insert/remove,
    // then DesktopEntries emits applicationsChanged once when the scan finishes.
    function emitIncrementalChange(nextValues) {
        applications.values = nextValues;
    }

    function finishScan() {
        root.applicationsChanged();
    }

    function byId(id) {
        const vals = applications.values ?? [];
        for (let i = 0; i < vals.length; i++) {
            if (vals[i] && vals[i].id === id)
                return vals[i];
        }
        return null;
    }
    function heuristicLookup(str) { return byId(str); }
}
""",
    )
    write_file(
        qs_dir / "Quickshell.qml",
        """pragma Singleton
import QtQuick
QtObject {
    function env(name) { return ""; }
    function iconPath(name, fallback) { return name ? "/usr/share/icons/" + name + ".png" : ""; }
}
""",
    )

    qs_io = qs_dir / "Io"
    write_file(qs_io / "qmldir", "module Quickshell.Io\nIpcHandler 1.0 IpcHandler.qml\n")
    write_file(
        qs_io / "IpcHandler.qml",
        """import QtQuick
QtObject {
    property string target: ""
}
""",
    )

    # qs.modules.common stubs
    common_dir = imports / "qs" / "modules" / "common"
    write_file(
        common_dir / "qmldir",
        "\n".join(
            [
                "module qs.modules.common",
                "singleton Config 1.0 Config.qml",
                "singleton PanelSchedule 1.0 PanelSchedule.qml",
            ]
        )
        + "\n",
    )
    write_file(
        common_dir / "Config.qml",
        """pragma Singleton
import QtQuick
QtObject {
    property bool ready: true
    property var options: ({
        search: {
            sloppy: false,
            frecency: false,
            fuzzyThreshold: 0.35,
            fuzzyRelativeCutoff: 0.35,
            modules: { shellActions: true },
            typoTolerance: { threshold: 0.30, maxResults: 8 }
        },
        musicApp: { enable: true },
        fileManagerApp: { enable: true },
        textEditorApp: { enable: true },
        iiToolsApp: { enable: true },
        appearance: { icons: { enableThemed: false } }
    })
}
""",
    )
    write_file(
        common_dir / "PanelSchedule.qml",
        """pragma Singleton
import QtQuick
QtObject {
    property bool afterFirstPaint: false
    property bool firstBarPainted: false
    property bool bootSettled: false
    property bool idle: false
    property bool hold: false
    property var waiting: []
    property int incubatingCount: 0
    property var frameOwner: null
}
""",
    )

    # qs.modules.common.functions (real fuzzysort / levendist / search_ranking / BitwiseFuzzy)
    fn_src = II_ROOT / "modules" / "common" / "functions"
    fn_dst = common_dir / "functions"
    fn_dst.mkdir(parents=True, exist_ok=True)
    for fname in ("fuzzysort.js", "levendist.js", "search_ranking.js", "myers.js", "Fuzzy.qml", "Levendist.qml", "SearchRanking.qml", "BitwiseFuzzy.qml"):
        src_path = fn_src / fname
        if src_path.exists():
            os.symlink(src_path, fn_dst / fname)
    fn_qmldir = ["module qs.modules.common.functions"]
    for sym, fname in (
        ("Fuzzy", "Fuzzy.qml"),
        ("Levendist", "Levendist.qml"),
        ("SearchRanking", "SearchRanking.qml"),
        ("BitwiseFuzzy", "BitwiseFuzzy.qml"),
    ):
        if (fn_dst / fname).exists():
            fn_qmldir.append(f"singleton {sym} 1.0 {fname}")
    write_file(fn_dst / "qmldir", "\n".join(fn_qmldir) + "\n")

    # qs.services (real AppSearch + minimal sibling stubs)
    svc_dst = imports / "qs" / "services"
    svc_dst.mkdir(parents=True, exist_ok=True)
    os.symlink(II_ROOT / "services" / "AppSearch.qml", svc_dst / "AppSearch.qml")
    write_file(
        svc_dst / "qmldir",
        "\n".join(
            [
                "module qs.services",
                "singleton AppSearch 1.0 AppSearch.qml",
                "singleton AppUsage 1.0 AppUsage.qml",
                "singleton TaskbarApps 1.0 TaskbarApps.qml",
            ]
        )
        + "\n",
    )
    write_file(
        svc_dst / "AppUsage.qml",
        """pragma Singleton
import QtQuick
QtObject {
    function getScore(id) { return 0; }
}
""",
    )
    write_file(
        svc_dst / "TaskbarApps.qml",
        """pragma Singleton
import QtQuick
QtObject {
    property int iconThemeRevision: 0
}
""",
    )

    return imports


class AppSearchDebounceTests(unittest.TestCase):
    def test_qml_debounce_coalescing(self) -> None:
        runner = find_qmltestrunner()
        with tempfile.TemporaryDirectory(prefix="qs-appsearch-debounce-") as tmp:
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
