"""Run the real sysmon launcher and installer in a clean tree without network access."""
from concurrent.futures import ThreadPoolExecutor
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

SCRIPTS = Path(__file__).resolve().parents[1]


class SetupTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.monitor = self.root / "scripts/sysmon"
        self.monitor.mkdir(parents=True)
        shutil.copy(SCRIPTS / "cpp-helpers.sh", self.monitor.parent)
        for name in ("run.sh", "sysmon.cpp"):
            shutil.copy(SCRIPTS / "sysmon" / name, self.monitor)
        self.env = dict(os.environ, PATH=f"{self.root}:{os.environ['PATH']}",
                        CXX="test-cxx", PKG_CONFIG="test-pkg-config")
        self.tool("uname", "echo x86_64")
        self.tool("test-pkg-config", "exit 0")
        self.tool("curl", "exit 22")
        # Stands in for sysmon. Not a copy of /bin/echo: uutils' picks its command from its own name.
        self.echo = self.root / "echo-args"
        subprocess.run(["cc", "-x", "c", "-o", self.echo, "-"], text=True, check=True, input="""
            #include <stdio.h>
            int main(int argc, char **argv) {
                for (int i = 1; i < argc; i++) printf(i > 1 ? " %s" : "%s", argv[i]);
                puts("");
            }
        """)
        self.tool("test-cxx", f"""
            while [[ $1 != -o ]]; do shift; done
            cp {self.echo} "$2"
        """)

    def tool(self, name, body):
        path = self.root / name
        path.write_text("#!/usr/bin/env bash\nset -eu\n" + body)
        path.chmod(0o755)

    def launch(self, action="auto", success=True):
        result = subprocess.run(["bash", self.monitor / "run.sh", action, "live", "--interval", "500"],
                                env=self.env, capture_output=True, text=True, timeout=10)
        self.assertEqual(result.returncode == 0, success, result.stderr)
        self.assertEqual(result.stdout, "live --interval 500\n" if success else "")
        return result.stderr

    def test_download_then_reuse_and_manual_build(self):
        self.tool("curl", f"""
            while [[ $1 != -o ]]; do shift; done
            case "$3" in
              */sysmon-x86_64) cp {self.echo} "$2" ;;
              */SHA256SUMS) sha256sum {self.echo} | sed 's|{self.echo}|sysmon-x86_64|' > "$2" ;;
              *) exit 1 ;;
            esac
        """)
        self.assertEqual(self.launch(), "sysmon-setup:fetch\n")
        self.assertEqual(self.launch(), "")
        self.assertEqual(self.launch("build"), "sysmon-setup:build\n")
        self.assertEqual(self.launch("fetch"), "sysmon-setup:fetch\n")

    def test_simultaneous_launches_install_only_once(self):
        with ThreadPoolExecutor(2) as pool:
            logs = list(pool.map(self.launch, ["auto", "auto"]))
        self.assertEqual("".join(logs).count("sysmon-setup:build"), 1)

    def test_offline_and_failed_repair(self):
        self.assertIn("sysmon-setup:build", self.launch())
        self.tool("test-cxx", "exit 1")
        self.launch("build", success=False)
        self.assertEqual(self.launch("run"), "")
        (self.monitor / "sysmon").unlink()
        failure = self.launch(success=False)
        self.assertIn("sysmon-setup:fetch", failure)
        self.assertIn("sysmon-setup:build", failure)
        self.assertNotIn("sysmon-setup:", self.launch("run", success=False))

    def test_missing_build_dependencies(self):
        self.tool("test-pkg-config", "exit 1")
        self.assertIn("missing: gio-2.0", self.launch(success=False))
        self.assertFalse((self.monitor / "sysmon").exists())


if __name__ == "__main__":
    unittest.main()
