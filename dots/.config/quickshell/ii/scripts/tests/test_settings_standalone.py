"""Exercise the standalone QML tree without instantiating Settings or shell services."""

import json
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]


class StandaloneSettings(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        tmp = tempfile.TemporaryDirectory()
        cls.addClassCleanup(tmp.cleanup)
        cls.folder = Path(tmp.name)
        cache = cls.folder / "cache"
        subprocess.run([
            sys.executable, ROOT / "scripts/apps/ensure-settings-qml-cache.py",
            ROOT / "apps/settingsApp", cache,
        ], check=True, capture_output=True)
        cls.runtime = cache / "runtime"
        cls.qs = cache / "qml/qs"

    def test_runtime_paths(self):
        self.assertTrue((self.runtime / "modules").samefile(self.qs / "modules"))
        for preview in ("island/IslandPreviewStage.qml", "features/TeleprompterPreview.qml"):
            text = (self.qs / "modules/settings/configs" / preview).read_text()
            for path in re.findall(r'"(modules/[^"]+\.qml)"', text):
                with self.subTest(path=path):
                    self.assertTrue((self.runtime / path).is_file())

    def test_registered_files(self):
        registry = (self.qs / "modules/common/SettingsPageRegistry.qml").read_text()
        for path in re.findall(r'"([^"]+\.qml)"', registry):
            base = self.qs if path.startswith("modules/") else self.qs / "modules/settings/configs"
            with self.subTest(path=path):
                self.assertGreater((base / path).stat().st_size, 0)

    @unittest.skipUnless(shutil.which("qs"), "Quickshell is required for navigation")
    def test_nested_navigation(self):
        # Exercise the real host against small inert pages. No window or
        # actual Config singleton is needed for the slide animation.
        fixture = self.folder / "navigation"
        common = fixture / "qs/modules/common"
        common.mkdir(parents=True)
        (fixture / "qmldir").write_text("module NavigationTest\nConfigSubPageHost 1.0 ConfigSubPageHost.qml\n")
        (common / "qmldir").write_text("module qs.modules.common\nsingleton Appearance 1.0 Appearance.qml\n")
        (common / "Appearance.qml").write_text("""pragma Singleton
import QtQuick
QtObject {
    property var animation: ({elementMove: {duration: 1, type: Easing.Linear, bezierCurve: []}})
}
""")
        (fixture / "ConfigSubPageHost.qml").symlink_to(ROOT / "modules/common/widgets/ConfigSubPageHost.qml")
        (fixture / "Nested.qml").write_text("import QtQuick\nItem { ConfigSubPageHost { anchors.fill: parent } }")
        (fixture / "Leaf.qml").write_text("import QtQuick\nItem { signal goBack() }")
        probe = fixture / "test.qml"
        probe.write_text(f"//@ pragma Env QML2_IMPORT_PATH={fixture}\n" + """//@ pragma Env QS_NO_FILE_VFS=1
import QtQuick
import Quickshell
ShellRoot {
    ConfigSubPageHost {
        id: host
        width: 500
        height: 400
        property int iteration: 0
        readonly property var path: [Qt.resolvedUrl("Nested.qml"), Qt.resolvedUrl("Leaf.qml")]
        Component.onCompleted: restoreNavigationPath(path)
        Timer {
            interval: 10
            running: true
            repeat: true
            onTriggered: {
                if (!host.nestedHost?.subPageItem)
                    return;
                if (++host.iteration === 30) {
                    console.warn("Nested navigation", host.navigationPath.length, host.nestedHosts.length);
                    Qt.exit(0);
                    return;
                }
                host.close();
                host.open(host.path[1]);
                host.restoreNavigationPath(host.path);
            }
        }
        Timer { interval: 8000; running: true; onTriggered: Qt.exit(1) }
    }
}
""")
        run = subprocess.run(["qs", "-p", probe], capture_output=True, text=True, timeout=15)
        output = run.stdout + run.stderr
        self.assertEqual(run.returncode, 0, output)
        self.assertIn("Nested navigation 2 1", output)

    @unittest.skipUnless(shutil.which("qs"), "Quickshell is required for QML compilation")
    def test_compile_settings(self):
        files = [self.runtime / "settings.qml", self.qs / "SettingsSession.qml",
                 *sorted((self.qs / "modules/settings").rglob("*.qml"))]
        # Only compile. No createObject(), windows, shortcuts or IPC handlers.
        probe = self.runtime / "probe.qml"
        probe.write_text(f"""//@ pragma UseQApplication
//@ pragma Env QML2_IMPORT_PATH={self.qs.parent}
//@ pragma Env QS_NO_FILE_VFS=1
//@ pragma Env II_SETTINGS_APP=1
import Quickshell
import QtQuick
ShellRoot {{
    Component.onCompleted: {{
        const files = {json.dumps([p.as_uri() for p in files])};
        let errors = 0;
        for (const url of files) {{
            const component = Qt.createComponent(url);
            if (component.status !== Component.Ready) {{
                console.error(url, component.errorString());
                errors++;
            }}
        }}
        console.warn("Settings QML failures", errors);
        Qt.callLater(() => Qt.exit(errors ? 1 : 0));
    }}
}}
""")
        run = subprocess.run(["qs", "-p", probe], capture_output=True, text=True, timeout=45)
        output = run.stdout + run.stderr
        self.assertEqual(run.returncode, 0, output)
        self.assertIn("Settings QML failures 0", output)


if __name__ == "__main__":
    unittest.main()
