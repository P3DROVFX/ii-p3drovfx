#!/usr/bin/env python3
"""The trash opens in the default file manager. No window is opened: the
applications, Hyprland and Quickshell are stand-ins that write what they got."""
from pathlib import Path
import os
import subprocess
import tempfile
import time
import unittest

FM = Path(__file__).resolve().parents[1] / "filemanager"


class OpenTrash(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory(prefix="ii-open-trash-")
        self.addCleanup(self.dir.cleanup)
        self.tmp = Path(self.dir.name)
        self.out = self.tmp / "out"
        for name in ("bin", "config", "data/applications"):
            (self.tmp / name).mkdir(parents=True)
        self.env = {k: v for k, v in os.environ.items() if k != "HYPRLAND_INSTANCE_SIGNATURE"}
        self.env.update(HOME=str(self.tmp), XDG_CONFIG_HOME=str(self.tmp / "config"), XDG_DATA_HOME=str(self.tmp / "data"),
                        XDG_CURRENT_DESKTOP="ii-test", PATH=f"{self.tmp}/bin:{os.environ['PATH']}")
        self.stub("gio", f'echo "gio $*" > {self.out}')

    def stub(self, name, body):
        path = self.tmp / "bin" / name
        path.write_text("#!/bin/bash\n" + body + "\n")
        path.chmod(0o755)

    def app(self, name, field="%U"):
        self.stub(name, f'echo "{name} $*" > {self.out}')
        (self.tmp / f"data/applications/{name}.desktop").write_text(
            f"[Desktop Entry]\nType=Application\nName={name}\nExec={self.tmp}/bin/{name} {field}\nMimeType=inode/directory;x-scheme-handler/trash;\n")

    def defaults(self, **apps):
        lines = [f"{mime}={app}.desktop" for mime, app in apps["mimes"].items()]
        (self.tmp / "config/mimeapps.list").write_text("[Default Applications]\n" + "\n".join(lines) + "\n")

    def run_script(self, *command):
        subprocess.run([str(c) for c in command], env=self.env, check=True, timeout=10, capture_output=True)
        for _ in range(50):
            if self.out.exists() and self.out.read_text():
                return self.out.read_text().strip()
            time.sleep(0.05)
        return ""

    def test_folder_default_is_used(self):
        self.app("fm-one")
        self.app("fm-two", "%u")
        self.defaults(mimes={"inode/directory": "fm-two"})
        # Nothing is set for trash: links, so remove what fm-one announces.
        for name in ("fm-one", "fm-two"):
            entry = self.tmp / f"data/applications/{name}.desktop"
            entry.write_text(entry.read_text().replace("x-scheme-handler/trash;", ""))
        self.assertEqual(self.run_script(FM / "open_trash.sh"), "fm-two trash:///")

    def test_trash_default_wins(self):
        self.app("fm-one")
        self.app("fm-two")
        self.defaults(mimes={"inode/directory": "fm-two", "x-scheme-handler/trash": "fm-one"})
        self.assertEqual(self.run_script(FM / "open_trash.sh"), "fm-one trash:///")

    def test_shell_file_manager_understands_the_address(self):
        self.stub("qs", f'echo "$II_FM_INITIAL_PATH" > {self.out}')
        self.assertEqual(self.run_script(FM / "launch.sh", "trash:///"), "trash")


if __name__ == "__main__":
    unittest.main()
