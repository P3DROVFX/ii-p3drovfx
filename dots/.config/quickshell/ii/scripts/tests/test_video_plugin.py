"""Unit tests for scripts/video/player-plugin.sh and build-mpv-player-plugin.sh --status."""
import hashlib
import http.server
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import tarfile
import tempfile
import threading
import time
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / "video/player-plugin.sh"
BUILD_SCRIPT = Path(__file__).resolve().parents[1] / "video/build-mpv-player-plugin.sh"


def _build_test_sos(work_dir: Path):
    """Return (good_so_path, broken_so_path, no_mpv_so_path) using cc if available."""
    cc = shutil.which("cc") or shutil.which("gcc")
    if cc:
        good = work_dir / "libmpvplayer_good.so"
        broken = work_dir / "libmpvplayer_broken.so"
        no_mpv = work_dir / "libmpvplayer_nompv.so"
        missing_lib = work_dir / "libii_test_missing_dep.so"
        fake_mpv = work_dir / "libmpv.so.2"
        src = work_dir / "dummy.c"
        src.write_text("int ii_dummy(void) { return 42; }\n", encoding="utf-8")
        subprocess.check_call(
            [cc, "-shared", "-fPIC", "-o", str(good), str(src)],
            timeout=15,
        )
        # Missing arbitrary library -> incompatible
        subprocess.check_call(
            [cc, "-shared", "-fPIC", "-Wl,-soname,libii_test_missing_dep.so", "-o", str(missing_lib), str(src)],
            timeout=15,
        )
        subprocess.check_call(
            [
                cc, "-shared", "-fPIC",
                "-Wl,--no-as-needed",
                f"-L{work_dir}",
                "-lii_test_missing_dep",
                "-o", str(broken),
                str(src),
            ],
            timeout=15,
        )
        missing_lib.unlink()

        # Missing only libmpv.so.2 -> no_mpv
        # Only reliable when libmpv.so.2 is NOT already on the system, so we still
        # construct it for systems without libmpv.so.2 (e.g. CI).
        subprocess.check_call(
            [cc, "-shared", "-fPIC", "-Wl,-soname,libmpv.so.2", "-o", str(fake_mpv), str(src)],
            timeout=15,
        )
        subprocess.check_call(
            [
                cc, "-shared", "-fPIC",
                "-Wl,--no-as-needed",
                f"-L{work_dir}",
                "-l:libmpv.so.2",
                "-o", str(no_mpv),
                str(src),
            ],
            timeout=15,
        )
        fake_mpv.unlink()
        return good, broken, no_mpv
    good = work_dir / "libmpvplayer_good.so"
    for cand in ("/lib64/libz.so.1", "/usr/lib/libz.so.1", "/usr/lib/x86_64-linux-gnu/libz.so.1"):
        if Path(cand).exists():
            shutil.copy2(cand, good)
            return good, None, None
    raise RuntimeError("Neither cc nor libz.so.1 available for tests")


def _make_tarball(path: Path, entries):
    """Write a tar.gz from a list of (name, data_bytes, kind) tuples."""
    with tarfile.open(path, "w:gz") as tf:
        for name, data, kind in entries:
            ti = tarfile.TarInfo(name=name)
            ti.uid = 0
            ti.gid = 0
            ti.mtime = 0
            if kind == "file":
                ti.type = tarfile.REGTYPE
                ti.mode = 0o755 if name.endswith(".so") else 0o644
                ti.size = len(data)
                tf.addfile(ti, io.BytesIO(data))
            elif kind == "dir":
                ti.type = tarfile.DIRTYPE
                ti.mode = 0o755
                tf.addfile(ti)
            elif kind == "sym":
                ti.type = tarfile.SYMTYPE
                ti.linkname = data.decode("utf-8")
                tf.addfile(ti)


class _TestServer:
    def __init__(self, root: Path):
        self.root = root
        self.requests = []
        self.lock = threading.Lock()
        self.tar_delay = 0.0
        srv = self

        class Handler(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                with srv.lock:
                    srv.requests.append(self.path)
                    delay = srv.tar_delay
                target = srv.root / self.path.lstrip("/")
                if not target.is_file():
                    self.send_response(404)
                    self.end_headers()
                    return
                if delay > 0 and self.path.endswith(".tar.gz"):
                    time.sleep(delay)
                data = target.read_bytes()
                self.send_response(200)
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)

            def log_message(self, format, *args):
                pass

        self.httpd = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.port = self.httpd.server_address[1]
        self.url = f"http://127.0.0.1:{self.port}"
        self.thread = threading.Thread(target=self.httpd.serve_forever, daemon=True)
        self.thread.start()

    def close(self):
        self.httpd.shutdown()
        self.httpd.server_close()

    def count(self, suffix: str) -> int:
        with self.lock:
            return sum(1 for p in self.requests if p.endswith(suffix))

    def clear_requests(self):
        with self.lock:
            self.requests.clear()


def _arch() -> str:
    import platform
    m = platform.machine()
    if m in ("x86_64", "amd64"):
        return "x86_64"
    if m in ("aarch64", "arm64"):
        return "aarch64"
    return m


class VideoPluginTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls._so_tmp = tempfile.TemporaryDirectory()
        cls.good_so, cls.broken_so, cls.no_mpv_so = _build_test_sos(Path(cls._so_tmp.name))
        cls.good_bytes = cls.good_so.read_bytes()
        cls.broken_bytes = cls.broken_so.read_bytes() if cls.broken_so else None
        cls.no_mpv_bytes = cls.no_mpv_so.read_bytes() if cls.no_mpv_so else None
        cls.arch = _arch()
        cls.tar_name = f"ii-mpv-player-{cls.arch}.tar.gz"

    @classmethod
    def tearDownClass(cls):
        cls._so_tmp.cleanup()

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.home = self.root / "home"
        self.cache = self.root / "cache"
        self.runtime = self.root / "run"
        self.srv_dir = self.root / "srv"
        for d in (self.home, self.cache, self.runtime, self.srv_dir):
            d.mkdir(parents=True)
        self.server = _TestServer(self.srv_dir)
        self.addCleanup(self.server.close)
        self.env = {
            "PATH": os.environ["PATH"],
            "HOME": str(self.home),
            "XDG_CACHE_HOME": str(self.cache),
            "XDG_RUNTIME_DIR": str(self.runtime),
            "II_VIDEO_PLUGIN_BASE_URL": self.server.url,
        }
        self.plugin_dir = self.home / ".local/lib/qt6/qml/MpvPlayer"
        self.fail_file = self.cache / "quickshell/mpv-player-fetch-failed"

    def run_sh(self, *args, script=SCRIPT, extra_env=None):
        env = dict(self.env)
        if extra_env:
            env.update(extra_env)
        return subprocess.run(
            ["bash", str(script), *args],
            env=env,
            text=True,
            capture_output=True,
            timeout=15,
        )

    def write_release(self, so_bytes=None, checksum_override=None, extra_entries=None):
        entries = [("MpvPlayer", b"", "dir")]
        if so_bytes is not None:
            entries.extend([
                ("MpvPlayer/qmldir", b"module MpvPlayer\nplugin mpvplayer\n", "file"),
                ("MpvPlayer/libmpvplayer.so", so_bytes, "file"),
                ("MpvPlayer/mpvplayer.qmltypes", b"// v2\n", "file"),
            ])
        if extra_entries:
            entries.extend(extra_entries)
        tar_path = self.srv_dir / self.tar_name
        _make_tarball(tar_path, entries)
        digest = checksum_override or hashlib.sha256(tar_path.read_bytes()).hexdigest()
        (self.srv_dir / "SHA256SUMS").write_text(f"{digest}  {self.tar_name}\n", encoding="utf-8")

    def test_hash_tag_and_status_missing(self):
        h = self.run_sh("hash")
        self.assertEqual(h.returncode, 0, h.stderr)
        digest = h.stdout.strip()
        self.assertRegex(digest, r"^[0-9a-f]{64}$")

        t = self.run_sh("tag")
        self.assertEqual(t.returncode, 0, t.stderr)
        self.assertEqual(t.stdout.strip(), f"mpv-player-{digest[:16]}")

        st = self.run_sh("status")
        self.assertEqual(st.returncode, 0, st.stderr)
        data = json.loads(st.stdout)
        self.assertEqual(data["state"], "missing")
        self.assertEqual(data["origin"], "")
        self.assertEqual(data["dir"], "")
        self.assertIn("qt", data)
        self.assertIsInstance(data["mpv"], bool)
        self.assertIn("mpvInstall", data)
        if data["mpv"]:
            self.assertEqual(data["mpvInstall"], "")

        st_nompv = json.loads(self.run_sh("status", extra_env={"II_VIDEO_FAKE_NO_MPV": "1"}).stdout)
        self.assertFalse(st_nompv["mpv"])

    def test_ci_deps_and_runtime_deps(self):
        ci = self.run_sh("ci-deps")
        self.assertEqual(ci.returncode, 0, ci.stderr)
        pkgs = set(ci.stdout.split())
        self.assertIn("libmpv-dev", pkgs)
        for bad in ("libavformat-dev", "libavcodec-dev", "libavutil-dev", "libswscale-dev"):
            self.assertNotIn(bad, pkgs)

        ci_arg = self.run_sh("ci-deps", "av61")
        self.assertNotEqual(ci_arg.returncode, 0)

        for fam, expected in (
            ("debian", "libmpv2"),
            ("ubuntu", "libmpv2"),
            ("fedora", "mpv-libs"),
            ("arch", "mpv"),
        ):
            r = self.run_sh("runtime-deps", fam)
            self.assertEqual(r.returncode, 0, r.stderr)
            rpkgs = set(r.stdout.split())
            self.assertIn(expected, rpkgs)
            self.assertIn("curl", rpkgs)

    def test_fetch_ok_and_ensure_silent(self):
        self.write_release(so_bytes=self.good_bytes)
        res = self.run_sh("ensure")
        self.assertEqual(res.returncode, 0, res.stderr + res.stdout)
        body = json.loads(res.stdout)
        self.assertEqual(body, {"ok": True, "state": "ok", "error": ""})
        self.assertTrue((self.plugin_dir / "libmpvplayer.so").is_file())
        stamp = (self.plugin_dir / "source-stamp").read_text(encoding="utf-8").strip().split()
        self.assertEqual(len(stamp), 4)
        self.assertEqual(stamp[3], "prebuilt")

        st = json.loads(self.run_sh("status").stdout)
        self.assertEqual(st["state"], "ok")
        self.assertEqual(st["origin"], "prebuilt")

        self.server.clear_requests()
        again = self.run_sh("ensure")
        self.assertEqual(again.returncode, 0)
        self.assertEqual(again.stdout, "")
        self.assertEqual(self.server.count(".tar.gz"), 0)

    def test_wrong_checksum(self):
        self.write_release(so_bytes=self.good_bytes, checksum_override="0" * 64)
        res = self.run_sh("fetch")
        self.assertNotEqual(res.returncode, 0)
        self.assertEqual(json.loads(res.stdout)["error"], "checksum")
        self.assertFalse(self.plugin_dir.exists())

    def test_missing_release_404(self):
        res = self.run_sh("fetch")
        self.assertNotEqual(res.returncode, 0)
        self.assertEqual(json.loads(res.stdout)["error"], "no_release")
        self.assertFalse(self.plugin_dir.exists())

    def test_tampered_archives_rejected(self):
        cases = [
            ("dotdot", ("MpvPlayer/../../escape.txt", b"bad", "file")),
            ("symlink", ("MpvPlayer/evil", b"/etc/passwd", "sym")),
            ("outside", ("other/file.txt", b"bad", "file")),
            ("legacy_variant", ("av61/MpvPlayer/qmldir", b"module MpvPlayer\n", "file")),
        ]
        for label, extra in cases:
            with self.subTest(label=label):
                self.write_release(so_bytes=self.good_bytes, extra_entries=[extra])
                res = self.run_sh("fetch")
                self.assertNotEqual(res.returncode, 0)
                self.assertFalse(json.loads(res.stdout)["ok"])
                self.assertFalse(self.plugin_dir.exists())
                self.assertFalse((self.cache / "escape.txt").exists())

    def test_incompatible_error(self):
        if self.broken_bytes is None:
            self.skipTest("cc not available to synthesize unresolvable DT_NEEDED")
        self.write_release(so_bytes=self.broken_bytes)
        res = self.run_sh("fetch")
        self.assertNotEqual(res.returncode, 0)
        self.assertEqual(json.loads(res.stdout)["error"], "incompatible")

    def test_failure_memory_and_fetch_ignores_it(self):
        res = self.run_sh("ensure")
        self.assertNotEqual(res.returncode, 0)
        self.assertEqual(json.loads(res.stdout)["error"], "no_release")
        self.assertTrue(self.fail_file.is_file())

        self.server.clear_requests()
        res2 = self.run_sh("ensure")
        self.assertNotEqual(res2.returncode, 0)
        self.assertEqual(json.loads(res2.stdout)["error"], "no_release")
        self.assertEqual(self.server.count("SHA256SUMS"), 0)

        self.write_release(so_bytes=self.good_bytes)
        res3 = self.run_sh("fetch")
        self.assertEqual(res3.returncode, 0, res3.stderr + res3.stdout)
        self.assertTrue(json.loads(res3.stdout)["ok"])
        self.assertFalse(self.fail_file.exists())

    def test_concurrent_ensures_single_download(self):
        self.write_release(so_bytes=self.good_bytes)
        self.server.tar_delay = 0.35
        p1 = subprocess.Popen(["bash", str(SCRIPT), "ensure"], env=self.env, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        p2 = subprocess.Popen(["bash", str(SCRIPT), "ensure"], env=self.env, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        out1, err1 = p1.communicate(timeout=15)
        out2, err2 = p2.communicate(timeout=15)
        self.assertEqual(p1.returncode, 0, err1 + out1)
        self.assertEqual(p2.returncode, 0, err2 + out2)
        self.assertEqual(self.server.count(".tar.gz"), 1)
        outputs = sorted([out1.strip(), out2.strip()])
        self.assertEqual(outputs[0], "")
        self.assertEqual(json.loads(outputs[1])["ok"], True)

    def test_stale_and_broken_states(self):
        self.plugin_dir.mkdir(parents=True)
        (self.plugin_dir / "qmldir").write_text("module MpvPlayer\nplugin mpvplayer\n", encoding="utf-8")
        so = self.plugin_dir / "libmpvplayer.so"
        so.write_bytes(self.good_bytes)
        sha = hashlib.sha256(self.good_bytes).hexdigest()
        (self.plugin_dir / "source-stamp").write_text(f"{'a'*64} 2026-01-01T00:00:00+00:00 {sha} prebuilt\n", encoding="utf-8")
        self.assertEqual(json.loads(self.run_sh("status").stdout)["state"], "stale")

        if self.broken_bytes is not None:
            so.write_bytes(self.broken_bytes)
            self.assertEqual(json.loads(self.run_sh("status").stdout)["state"], "broken")

    def test_local_build_kept_and_build_script_status(self):
        digest = self.run_sh("hash").stdout.strip()
        self.plugin_dir.mkdir(parents=True)
        (self.plugin_dir / "qmldir").write_text("module MpvPlayer\nplugin mpvplayer\n", encoding="utf-8")
        (self.plugin_dir / "libmpvplayer.so").write_bytes(self.good_bytes)
        sha = hashlib.sha256(self.good_bytes).hexdigest()
        (self.plugin_dir / "source-stamp").write_text(f"{digest} 2026-01-01T00:00:00+00:00 {sha} built\n", encoding="utf-8")

        st = json.loads(self.run_sh("status").stdout)
        self.assertEqual(st["state"], "ok")
        self.assertEqual(st["origin"], "built")

        self.server.clear_requests()
        ens = self.run_sh("ensure")
        self.assertEqual(ens.returncode, 0)
        self.assertEqual(ens.stdout, "")
        self.assertEqual(self.server.count("SHA256SUMS"), 0)

        bst = json.loads(self.run_sh("--status", script=BUILD_SCRIPT).stdout)
        for key in ("distro", "missing", "installCommand", "installedDir", "outdated", "qtMismatch", "state", "origin", "userQmlDir", "buildScript"):
            self.assertIn(key, bst)
        self.assertEqual(bst["state"], "ok")
        self.assertEqual(bst["origin"], "built")
        self.assertFalse(bst["outdated"])
        self.assertFalse(bst["qtMismatch"])


if __name__ == "__main__":
    unittest.main()
