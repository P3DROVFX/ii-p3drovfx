"""Issue 246: portal globs with character classes, and the first live card's id."""
import json
import os
import re
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


class PortalGlobs(unittest.TestCase):
    def matches(self, glob: str, *names: str) -> list[str]:
        source = (ROOT / "apps/filemanager-picker.qml").read_text()
        body = re.search(r"function _globToRegex\(glob: string\): var (\{.*?\n    \})", source, re.S)[1]
        script = f"const f = function (glob) {body}; const [g, ...n] = process.argv.slice(1);" \
                 "console.log(JSON.stringify(n.filter(x => f(g).test(x))))"
        out = subprocess.run(["node", "-e", script, glob, *names], capture_output=True, text=True, check=True)
        return json.loads(out.stdout)

    def test_case_insensitive_classes(self):
        names = ("a.PNG", "b.png", "c.jpg", "png")
        self.assertEqual(self.matches("*.[pP][nN][gG]", *names), ["a.PNG", "b.png"])
        self.assertEqual(self.matches("*.[pp][nn][gg]", *names), ["a.PNG", "b.png"])

    def test_plain_globs_stay_literal(self):
        self.assertEqual(self.matches("a?c.t+t", "abc.t+t", "abc.ttt"), ["abc.t+t"])
        self.assertEqual(self.matches("*.[!a]b", "q.ab", "q.zb"), ["q.zb"])


class LiveJobCards(unittest.TestCase):
    def test_a_real_card_id_never_means_dismissed(self):
        """Internal ids count down from -1, so the first card of a session IS -1."""
        source = (ROOT / "services/ProgressService.qml").read_text()
        for name in ("reportLiveJob", "finishLiveJob"):
            body = re.search(rf"function {name}\(.*?\n    \}}", source, re.S)[0]
            self.assertNotRegex(body, r"[!=]==? -1|= -1;")


class UnlockClock(unittest.TestCase):
    def test_the_blur_lands_on_its_end(self):
        """A blur left just above 0 keeps the depth cutout hidden after the unlock."""
        runner = next((path for path in ("/usr/lib64/qt6/bin/qmltestrunner", "/usr/lib/qt6/bin/qmltestrunner",
                                         shutil.which("qmltestrunner-qt6")) if path and os.path.exists(path)), None)
        if runner is None:
            self.skipTest("qmltestrunner (Qt 6) is not installed")
        clock = (ROOT / "modules/ii/background/lockscreen").as_uri()
        with tempfile.TemporaryDirectory() as folder:
            test = os.path.join(folder, "tst_clock.qml")
            with open(test, "w") as file:
                file.write(f'''
import QtQuick
import QtTest
import "{clock}"
Item {{
    id: root
    width: 10; height: 10
    property real blur: 1
    FrameClock {{
        id: wave
        duration: 200
        onSpentChanged: if (running) root.blur = 1 - eased([0.25, 0.28, 0.54, 0.96])
    }}
    TestCase {{
        when: windowShown
        function test_end() {{
            wave.begin();
            tryCompare(wave, "running", false, 5000);
            verify(root.blur === 0, "blur stopped at " + root.blur);
        }}
    }}
}}
''')
            result = subprocess.run([runner, "-input", test], capture_output=True, text=True, timeout=30,
                                    env={**os.environ, "QT_QPA_PLATFORM": "offscreen"})
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)


if __name__ == "__main__":
    unittest.main()
