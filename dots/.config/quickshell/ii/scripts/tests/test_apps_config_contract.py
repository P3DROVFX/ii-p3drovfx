#!/usr/bin/env python3
"""The apps' small Config has every member that the widgets they share with the shell ask for.

A missing function empties whatever text it was to give, with only a warning in the app's log.
"""

import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
MEMBER = re.compile(r"^    (?:(?:readonly|required|default) )*(?:property [\w.<>]+|function|signal) (\w+)", re.M)


# Widgets that no app uses: they write to the shell's settings.
SHELL_ONLY = {"ColorPreviewButton.qml", "ConfigPresetsView.qml", "WidgetCanvas.qml"}


class AppsConfigContractTests(unittest.TestCase):
    def test_shared_widgets_find_what_they_use(self):
        shell = set(MEMBER.findall((ROOT / "modules/common/Config.qml").read_text()))
        apps = set(MEMBER.findall((ROOT / "apps/modules/common/Config.qml").read_text()))
        missing = {}
        for file in (ROOT / "modules/common/widgets").rglob("*.qml"):
            if file.name in SHELL_ONLY:
                continue
            for name in re.findall(r"\bConfig\.(\w+)", file.read_text()):
                if name in shell - apps:
                    missing.setdefault(name, []).append(file.name)
        self.assertEqual(missing, {})


if __name__ == "__main__":
    unittest.main()
