"""Exercise AppSearch with Qt 6 offscreen, without starting the shell."""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
QML = shutil.which("qml6") or shutil.which("qml", path="/usr/lib64/qt6/bin:/usr/lib/qt6/bin")


class AppCommandSearch(unittest.TestCase):
    @unittest.skipUnless(QML, "Qt 6 qml runtime required")
    def test_command_search(self):
        source = (ROOT / "services/AppSearch.qml").read_text()
        functions = ["executableName", "prepareEntry", "fuzzyMatches", "trimFuzzyResults",
                     "frecencyQuery", "_fuzzyQueryImpl"]
        # Keep the real search functions and JS libraries, stub only shell state.
        code = "\n".join(re.search(r"    function " + name + r"\(.*?\n    }", source, re.S)[0]
                         for name in functions)
        lib = ROOT / "modules/common/functions"
        entries = [
            dict(id="volume", name="PulseAudio Volume Control", command=["/usr/bin/pavucontrol-qt", "%U"]),
            dict(id="editor", name="Editor", command=["env", "LANG=C", "/opt/bin/inkpad", "--quuxflag"]),
            dict(id="both", name="Firefox Browser", command=["firefox"]),
            dict(id="empty", name="Calendar", command=[]),
        ]
        harness = f'''import QtQml
import "{lib.as_uri()}/fuzzysort.js" as Fuzzy
import "{lib.as_uri()}/levendist.js" as Levendist
import "{lib.as_uri()}/search_ranking.js" as SearchRanking
QtObject {{
    id: root
    property var list: {json.dumps(entries)}
    {next(line for line in source.splitlines() if "readonly property var preppedApps:" in line)}
    property bool frecencySearch: false
    property bool sloppySearch: false
    property bool debugSearch: false
    property real fuzzyThreshold: 0.35
    property real fuzzyRelativeCutoff: 0.35
    property real scoreThreshold: 0.2
    property var usage: ({{ getScore: id => 0 }})
    {code.replace("AppUsage.", "root.usage.")}
''' + """
    Component.onCompleted: {
        for (const mode of ["default", "frecency", "sloppy"]) {
            frecencySearch = mode === "frecency";
            sloppySearch = mode === "sloppy";
            for (const query of ["pavu", "PAVUCONTROL-QT", "inkpad", "Firefox", "Calendar", ""]) {
                console.warn(mode, query, JSON.stringify(_fuzzyQueryImpl(query).map(e => e.id)));
            }
        }
        console.warn("excluded", executableName(list[1].command), executableName(list[0].command));
        Qt.quit();
    }
}
"""
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "Search.qml"
            path.write_text(harness)
            result = subprocess.run([QML, str(path)], env=dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_FORCE_STDERR_LOGGING="1"),
                                    capture_output=True, text=True, timeout=10)
        output = result.stdout + result.stderr
        self.assertEqual(result.returncode, 0, output)
        for mode in ("default", "frecency", "sloppy"):
            for query, expected in [("pavu", "volume"), ("PAVUCONTROL-QT", "volume"),
                                    ("inkpad", "editor"), ("Firefox", "both"), ("Calendar", "empty")]:
                match = re.search(mode + " " + query + r" (\[.*\])", output)
                self.assertIsNotNone(match, output)
                ids = json.loads(match[1])
                self.assertEqual(ids[0:1], [expected], output)
                self.assertEqual(ids.count(expected), 1)
            self.assertIn(mode + '  ["volume","editor","both","empty"]', output)
        self.assertIn("excluded inkpad pavucontrol-qt", output)


if __name__ == "__main__":
    unittest.main()
