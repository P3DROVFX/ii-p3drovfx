"""Check the generated entry point and module metadata used at login."""

import importlib.util
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch


SCRIPT = Path(__file__).resolve().parents[1] / "startup" / "build-local-qml.py"
SPEC = importlib.util.spec_from_file_location("local_qml_profile", SCRIPT)
PROFILE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(PROFILE)


class LocalQmlProfileTests(unittest.TestCase):
    def test_desktop_folder_art_import(self):
        # Local profiles link apps/ unchanged. In particular, filemanager/views
        # has no generated qmldir and cannot be imported as a named qs module.
        import shutil
        import subprocess

        runner = next((path for path in (
            shutil.which("qmltestrunner6"), "/usr/lib64/qt6/bin/qmltestrunner",
            "/usr/lib/qt6/bin/qmltestrunner", shutil.which("qmltestrunner"),
        ) if path and Path(path).is_file()), None)
        if not runner:
            self.skipTest("Qt 6 qmltestrunner unavailable")
        with tempfile.TemporaryDirectory() as temp:
            base = Path(temp)
            source = base / "source"
            shortcuts = Path("modules/ii/background/shortcuts")
            (source / shortcuts).mkdir(parents=True)
            for name in ("DesktopFolderArt.qml", "qmldir"):
                shutil.copy(SCRIPT.parents[2] / shortcuts / name, source / shortcuts)
            (source / shortcuts / "DesktopShortcuts.qml").write_text(
                "pragma Singleton\nimport QtQuick\nQtObject {}")
            views = source / "apps/filemanager/views"
            views.mkdir(parents=True)
            # Only the folder's public inputs are needed to compile the desktop
            # component. Its real implementation imports Quickshell.Widgets.
            (views / "FolderArt.qml").write_text("""import QtQuick
Item {
    property var item
    property string customIcon
    property bool hovered
    property var tokens
    property real liftScale
    property bool outlineSymbol
}
""")
            common = source / "modules/common"
            (common / "functions").mkdir(parents=True)
            (common / "widgets").mkdir()
            for module in (common, common / "functions"):
                (module / "Stub.qml").write_text("import QtQuick\nQtObject {}")
            (common / "widgets/MaterialShape.qml").write_text(
                "import QtQuick\nRectangle { property string shapeString }")
            (common / "widgets/SmoothFillSymbol.qml").write_text(
                "import QtQuick\nText { property real iconSize; property bool outlined; property bool solid }")
            PROFILE.build_profile(source, base / "profile")
            probe = base / "tst_folder.qml"
            probe.write_text("""import QtQuick
import QtTest
import qs.modules.ii.background.shortcuts
TestCase {
    name: "DesktopFolder"
    Component { id: folder; DesktopFolderArt { entry: ({}); family: ({}) } }
    function test_compile() { compare(folder.status, Component.Ready) }
}
""")
            result = subprocess.run([runner, "-input", str(probe), "-import", str(base / "profile/qml")],
                                    env=dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software"),
                                    capture_output=True, text=True, timeout=30)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_bootstrap_uses_a_distinct_module_and_preserves_named_config(self):
        with tempfile.TemporaryDirectory() as temp:
            base = Path(temp)
            source = base / "source"
            source.mkdir()
            (source / "shell.qml").write_text(
                "//@ pragma UseQApplication\nimport Quickshell\nShellRoot {}\n", encoding="utf-8"
            )
            (source / "gameMode.qml").write_text("import Quickshell\nShellRoot {}\n", encoding="utf-8")
            (source / "GlobalStates.qml").write_text("pragma Singleton\n", encoding="utf-8")
            (source / ".active-commit").write_text("abc\n", encoding="utf-8")
            (source / "scripts").mkdir()
            (source / "apps").mkdir()
            (source / "apps/filemanager.qml").write_text("import Quickshell\nScope {}\n", encoding="utf-8")
            (source / "apps/GlobalStates.qml").write_text("pragma Singleton\n", encoding="utf-8")
            misc = source / "modules" / "misc"
            misc.mkdir(parents=True)
            (misc / "Public.qml").write_text("QtObject {}\n", encoding="utf-8")
            (misc / "Private.qml").write_text("//@ pragma Internal\n", encoding="utf-8")
            (misc / "qmldir").write_text("Public 1.0 Public.qml\n", encoding="utf-8")
            output = base / "generated profile"
            with patch.dict(os.environ, {"QML_IMPORT_PATH": "/runtime/qml", "QML2_IMPORT_PATH": "/extra/qml"}):
                runtime = PROFILE.build_profile(source, output)
            self.assertEqual(runtime, output / "quickshell" / "ii")
            self.assertFalse((runtime / "GlobalStates.qml").exists())
            self.assertEqual((runtime / "scripts").resolve(), source / "scripts")
            self.assertEqual((runtime / "qmldir").read_text(), "module IiBoot\n")
            shim = (runtime / "shell.qml").read_text()
            self.assertIn("//@ pragma UseQApplication\n", shim)
            self.assertIn(f"QML2_IMPORT_PATH={output}/qml:/extra/qml", shim)
            self.assertNotIn("QML_IMPORT_PATH=", shim)
            self.assertIn("%20profile/qml/qs/shellSession.qml", shim)
            modules = output / "qml" / "qs"
            self.assertEqual((runtime / "modules").resolve(), modules / "modules")
            self.assertIn("Scope {}", (modules / "shellSession.qml").read_text())
            self.assertIn("gameModeSession.qml", (runtime / "gameMode.qml").read_text())
            self.assertTrue((runtime / "apps/filemanager.qml").read_text().startswith(
                "//@ pragma Env QML2_IMPORT_PATH=/extra/qml\n"
            ))
            self.assertEqual((runtime / "apps/GlobalStates.qml").resolve(), source / "apps/GlobalStates.qml")
            self.assertIn("singleton GlobalStates 1.0 GlobalStates.qml", (modules / "qmldir").read_text())
            self.assertEqual(
                (modules / "modules/misc/qmldir").read_text(),
                "module qs.modules.misc\nPublic 1.0 Public.qml\n",
            )
            packaged = base / "packaged"
            installed = base / "installed"
            with patch.dict(os.environ, {"QML2_IMPORT_PATH": f"{installed}/.ii-qml:/extra/qml"}):
                self.assertEqual(PROFILE.build_profile(source, packaged, installed), packaged)
            packaged.rename(installed)
            self.assertTrue((installed / "apps/filemanager.qml").read_text().startswith(
                "//@ pragma Env QML2_IMPORT_PATH=/extra/qml\n"
            ))
            self.assertEqual((installed / ".active-commit").read_text(), "abc\n")
            self.assertTrue((installed / "modules/misc/Public.qml").is_file())
            self.assertTrue((installed / "scripts").is_dir())
            self.assertIn(installed.as_uri(), (installed / "shell.qml").read_text())
            with self.assertRaises(FileExistsError):
                PROFILE.build_profile(source, output)


if __name__ == "__main__":
    unittest.main()
