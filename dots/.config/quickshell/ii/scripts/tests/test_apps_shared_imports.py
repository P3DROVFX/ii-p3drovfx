"""The apps in apps/ borrow QML from the shell through symlinks, but not its modules: a
shared file that imports a module apps/ does not have stops every app that uses it."""
import os
import re
import unittest
from pathlib import Path

APPS = Path(__file__).resolve().parents[2] / "apps"


class SharedImports(unittest.TestCase):
    def test_shared_files_import_only_modules_apps_have(self):
        missing = []
        for link in (APPS / "modules").rglob("*"):
            # Whole linked folders are mixed (not every type in them is for the apps).
            if not link.is_symlink() or link.suffix != ".qml":
                continue
            for module in re.findall(r"^import qs\.([\w.]+)", link.read_text(), re.M):
                if not os.path.isdir(APPS / module.replace(".", "/")):
                    missing.append(f"{link.relative_to(APPS)}: qs.{module}")
        self.assertEqual(missing, [])


if __name__ == "__main__":
    unittest.main()
