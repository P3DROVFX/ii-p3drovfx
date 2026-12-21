"""End-to-end tests for scripts/password_manager.py against a fake `bw`.

The fake CLI keeps its vault state in a temp dir and checks the session key it
gets through BW_SESSION, so these cover the real contract: secrets never come
out on stdout, the session never travels in argv, copies go to wl-copy.
"""

import json
import os
import stat
import subprocess
import sys
import tempfile
import textwrap
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / "password_manager.py"

FAKE_BW = textwrap.dedent(r'''
    #!/usr/bin/env python3
    import json, os, sys
    state_dir = os.environ["FAKE_STATE"]
    log = open(os.path.join(state_dir, "argv.log"), "a")
    log.write(json.dumps(sys.argv[1:]) + "\n")
    unlocked_file = os.path.join(state_dir, "unlocked")
    SESSION = "fake-session-key"
    def unlocked():
        return os.path.exists(unlocked_file) and os.environ.get("BW_SESSION") == SESSION
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    items = [
        {"id": "a1", "type": 1, "name": "GitHub", "favorite": True, "folderId": "f1",
         "login": {"username": "octo", "password": "hunter2", "totp": "JBSWY3DP",
                   "uris": [{"uri": "https://www.github.com/login"}]}},
        {"id": "b2", "type": 1, "name": "Mail", "folderId": None,
         "login": {"username": "me@mail.test", "password": "s3cret", "uris": []}},
        {"id": "n3", "type": 2, "name": "A note", "notes": "private"},
    ]
    if cmd == "status":
        print(json.dumps({"status": "unlocked" if unlocked() else "locked",
                          "userEmail": "me@mail.test", "serverUrl": None}))
    elif cmd == "unlock":
        if os.environ.get("BW_PASSWORD") == "correct horse":
            open(unlocked_file, "w").close(); print(SESSION)
        else:
            print("Invalid master password.", file=sys.stderr); sys.exit(1)
    elif cmd == "lock":
        if os.path.exists(unlocked_file): os.remove(unlocked_file)
        print("Your vault is locked.")
    elif not unlocked():
        print("Vault is locked.", file=sys.stderr); sys.exit(1)
    elif cmd == "list" and sys.argv[2] == "items":
        print(json.dumps(items))
    elif cmd == "list" and sys.argv[2] == "folders":
        print(json.dumps([{"id": "f1", "name": "Dev"}]))
    elif cmd == "get":
        field, item_id = sys.argv[2], sys.argv[3]
        item = next(i for i in items if i["id"] == item_id)
        value = {"password": item["login"]["password"], "username": item["login"]["username"],
                 "totp": "123456"}[field]
        sys.stdout.write(value)
    elif cmd == "sync":
        print("Syncing complete.")
''').lstrip()

FAKE_WL_COPY = textwrap.dedent(r'''
    #!/usr/bin/env python3
    import json, os, sys
    data = sys.stdin.read()
    with open(os.path.join(os.environ["FAKE_STATE"], "clipboard.json"), "w") as f:
        json.dump({"argv": sys.argv[1:], "data": data}, f)
''').lstrip()


def write_exec(path: Path, body: str) -> None:
    path.write_text(body)
    path.chmod(path.stat().st_mode | stat.S_IEXEC)


class BitwardenBridgeTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        root = Path(self.tmp.name)
        self.bin = root / "bin"
        self.bin.mkdir()
        self.state = root / "state"
        self.state.mkdir()
        self.runtime = root / "run"
        self.runtime.mkdir(mode=0o700)
        write_exec(self.bin / "bw", FAKE_BW)
        write_exec(self.bin / "wl-copy", FAKE_WL_COPY)
        # timeout is a real coreutil; keep the system PATH after our fakes.
        self.env = dict(os.environ, PATH=f"{self.bin}:/usr/bin:/bin",
                        FAKE_STATE=str(self.state), XDG_RUNTIME_DIR=str(self.runtime))

    def tearDown(self):
        self.tmp.cleanup()

    def call(self, *args, stdin=None):
        result = subprocess.run([sys.executable, str(SCRIPT), *args, "--provider", "bitwarden"],
                                input=stdin, capture_output=True, text=True, env=self.env,
                                timeout=30)
        self.assertEqual(result.returncode, 0, result.stderr)
        return json.loads(result.stdout), result.stdout

    def unlock(self):
        out, _ = self.call("unlock", stdin="correct horse\n")
        self.assertTrue(out["ok"], out)

    def test_starts_locked(self):
        out, _ = self.call("status")
        self.assertEqual(out["state"], "locked")
        self.assertEqual(out["account"], "me@mail.test")

    def test_wrong_password_is_an_auth_error(self):
        out, _ = self.call("unlock", stdin="nope\n")
        self.assertFalse(out["ok"])
        self.assertEqual(out["code"], "auth")

    def test_unlock_stores_a_private_session(self):
        self.unlock()
        session = self.runtime / "ii-passwords" / "bw-session"
        self.assertEqual(stat.S_IMODE(session.stat().st_mode), 0o600)
        self.assertEqual(stat.S_IMODE(session.parent.stat().st_mode), 0o700)
        out, _ = self.call("status")
        self.assertEqual(out["state"], "unlocked")

    def test_session_and_password_never_in_argv(self):
        self.unlock()
        self.call("list")
        log = (self.state / "argv.log").read_text()
        self.assertNotIn("fake-session-key", log)
        self.assertNotIn("correct horse", log)
        self.assertNotIn("--session", log)

    def test_list_has_no_secrets(self):
        self.unlock()
        out, raw = self.call("list")
        self.assertEqual([i["name"] for i in out["items"]], ["GitHub", "Mail"])
        github = out["items"][0]
        self.assertEqual(github["host"], "github.com")
        self.assertEqual(github["folder"], "Dev")
        self.assertTrue(github["totp"])
        self.assertFalse(out["items"][1]["totp"])
        for secret in ("hunter2", "s3cret", "JBSWY3DP", "private"):
            self.assertNotIn(secret, raw)

    def test_copy_goes_to_wl_copy_not_stdout(self):
        self.unlock()
        out, raw = self.call("copy", "--id", "a1", "--field", "password", "--clear", "30")
        self.assertTrue(out["ok"], out)
        self.assertNotIn("hunter2", raw)
        clip = self.wait_clipboard()
        self.assertEqual(clip["data"], "hunter2")
        self.assertIn("--sensitive", clip["argv"])
        self.assertIn("--foreground", clip["argv"])

    def test_copy_totp(self):
        self.unlock()
        self.call("copy", "--id", "a1", "--field", "totp")
        self.assertEqual(self.wait_clipboard()["data"], "123456")

    def test_stale_session_is_dropped(self):
        self.unlock()
        (self.state / "unlocked").unlink()  # locked behind our back
        out, _ = self.call("status")
        self.assertEqual(out["state"], "locked")
        self.assertFalse((self.runtime / "ii-passwords" / "bw-session").exists())

    def test_lock_removes_session(self):
        self.unlock()
        out, _ = self.call("lock")
        self.assertEqual(out["state"], "locked")
        self.assertFalse((self.runtime / "ii-passwords" / "bw-session").exists())
        out, _ = self.call("list")
        self.assertFalse(out["ok"])
        self.assertEqual(out["code"], "locked")

    def test_missing_cli_reports_missing_state(self):
        # A fake HOME too: the helper also looks in ~/.nvm, ~/.cargo/bin…
        env = dict(self.env, PATH="/nonexistent", HOME=self.tmp.name, NVM_DIR=self.tmp.name)
        result = subprocess.run([sys.executable, str(SCRIPT), "status"], capture_output=True,
                                text=True, env=env, timeout=30)
        self.assertEqual(json.loads(result.stdout)["state"], "missing")

    def wait_clipboard(self):
        path = self.state / "clipboard.json"
        for _ in range(100):
            if path.exists() and path.stat().st_size > 0:
                try:
                    return json.loads(path.read_text())
                except json.JSONDecodeError:
                    pass
            subprocess.run(["sleep", "0.05"])
        self.fail("wl-copy was never called")


class HelperTests(unittest.TestCase):
    def setUp(self):
        import importlib.util
        spec = importlib.util.spec_from_file_location("password_manager", SCRIPT)
        self.mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(self.mod)

    def test_host_of(self):
        self.assertEqual(self.mod.host_of("https://www.example.com/a"), "example.com")
        self.assertEqual(self.mod.host_of("example.org"), "example.org")
        self.assertEqual(self.mod.host_of(""), "")

    def test_control_chars_are_refused(self):
        self.assertTrue(self.mod.has_control_chars("a\tb"))
        self.assertFalse(self.mod.has_control_chars("pässwörd!"))


class QuickUnlockPinTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        root = Path(self.tmp.name)
        self.runtime = root / "run"
        self.runtime.mkdir(mode=0o700)
        self.state_dir = root / "state"
        self.state_dir.mkdir(mode=0o700)
        self.env = dict(
            os.environ,
            XDG_RUNTIME_DIR=str(self.runtime),
            II_PASSWORDS_STATE_DIR=str(self.state_dir),
        )

    def tearDown(self):
        self.tmp.cleanup()

    def call(self, *args, stdin=None):
        result = subprocess.run([sys.executable, str(SCRIPT), *args],
                                input=stdin, capture_output=True, text=True, env=self.env,
                                timeout=30)
        self.assertEqual(result.returncode, 0, result.stderr)
        return json.loads(result.stdout), result.stdout

    def test_pin_lifecycle_and_hashed_storage(self):
        out, _ = self.call("pin-status")
        self.assertTrue(out["ok"])
        self.assertFalse(out["configured"])

        out, _ = self.call("pin-set", stdin="123\n")
        self.assertFalse(out["ok"])
        self.assertEqual(out["code"], "invalid")

        out, raw = self.call("pin-set", stdin="482910\n")
        self.assertTrue(out["ok"], out)
        self.assertTrue(out["configured"])
        self.assertNotIn("482910", raw)

        pin_file = self.state_dir / "pin.json"
        self.assertEqual(stat.S_IMODE(pin_file.stat().st_mode), 0o600)
        disk = pin_file.read_text()
        self.assertNotIn("482910", disk)
        self.assertIn("pbkdf2_hmac_sha256", disk)

        detect, _ = self.call("detect")
        self.assertTrue(detect["pinConfigured"])

        ok_verify, _ = self.call("pin-verify", stdin="482910\n")
        self.assertTrue(ok_verify["ok"], ok_verify)

        out, _ = self.call("pin-clear")
        self.assertTrue(out["ok"])
        self.assertFalse(out["configured"])
        self.assertFalse(pin_file.exists())

    def test_pin_lockout_triggers_hard_lock_after_five_failures(self):
        self.call("pin-set", stdin="998877\n")
        for expected_left in (4, 3, 2, 1):
            out, _ = self.call("pin-verify", stdin="000000\n")
            self.assertFalse(out["ok"])
            self.assertEqual(out["code"], "auth")
            self.assertEqual(out["attemptsLeft"], expected_left)
        out, _ = self.call("pin-verify", stdin="000000\n")
        self.assertFalse(out["ok"])
        self.assertEqual(out["code"], "hard_lock")

    def test_symlink_pin_file_is_refused(self):
        target = Path(self.tmp.name) / "decoy.json"
        target.write_text('{"salt":"aa","hash":"bb","iterations":600000}')
        (self.state_dir / "pin.json").symlink_to(target)
        out, _ = self.call("pin-status")
        self.assertTrue(out["ok"])
        self.assertFalse(out["configured"])


FAKE_WL_COPY_PERSISTENT = textwrap.dedent(r'''
    #!/usr/bin/env python3
    import json, os, signal, sys, time
    state_dir = os.environ["FAKE_STATE"]
    log_path = os.path.join(state_dir, "wl_copy.log")
    clip_path = os.path.join(state_dir, "current_clip")
    argv = sys.argv[1:]
    if "--clear" in argv:
        with open(log_path, "a") as f:
            f.write(json.dumps({"argv": argv, "data": None}) + "\n")
        if os.environ.get("SIMULATE_PERSIST") != "1":
            try:
                os.remove(clip_path)
            except FileNotFoundError:
                pass
        sys.exit(0)
    data = sys.stdin.read()
    with open(log_path, "a") as f:
        f.write(json.dumps({"argv": argv, "data": data}) + "\n")
    with open(clip_path, "w") as f:
        f.write(data)
    if "--foreground" in argv and os.environ.get("EXIT_EARLY") != "1":
        signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
        time.sleep(30)
''').lstrip()

FAKE_WL_PASTE = textwrap.dedent(r'''
    #!/usr/bin/env python3
    import os, sys
    clip_path = os.path.join(os.environ["FAKE_STATE"], "current_clip")
    if not os.path.exists(clip_path):
        sys.stderr.write("Nothing is copied\n")
        sys.exit(1)
    sys.stdout.write(open(clip_path).read())
''').lstrip()


class ClipboardAutoClearTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        root = Path(self.tmp.name)
        self.bin = root / "bin"
        self.bin.mkdir()
        self.state = root / "state"
        self.state.mkdir()
        self.runtime = root / "run"
        self.runtime.mkdir(mode=0o700)
        write_exec(self.bin / "bw", FAKE_BW)
        write_exec(self.bin / "wl-copy", FAKE_WL_COPY_PERSISTENT)
        write_exec(self.bin / "wl-paste", FAKE_WL_PASTE)
        self.env = dict(
            os.environ,
            PATH=f"{self.bin}:/usr/bin:/bin",
            FAKE_STATE=str(self.state),
            XDG_RUNTIME_DIR=str(self.runtime),
        )

    def tearDown(self):
        self.tmp.cleanup()

    def _call(self, *args, stdin=None, extra_env=None):
        env = dict(self.env, **(extra_env or {}))
        result = subprocess.run(
            [sys.executable, str(SCRIPT), *args, "--provider", "bitwarden"],
            input=stdin, capture_output=True, text=True, env=env, timeout=30,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        return json.loads(result.stdout)

    def _read_log(self):
        path = self.state / "wl_copy.log"
        if not path.exists():
            return []
        return [json.loads(line) for line in path.read_text().splitlines() if line.strip()]

    def _wait_for_log_count(self, count, timeout=5.0):
        deadline = __import__("time").monotonic() + timeout
        while __import__("time").monotonic() < deadline:
            entries = self._read_log()
            if len(entries) >= count:
                return entries
            __import__("time").sleep(0.05)
        return self._read_log()

    def test_timer_overwrites_empty_and_clears_clipboard(self):
        self._call("unlock", stdin="correct horse\n")
        out = self._call("copy", "--id", "a1", "--field", "password", "--clear", "1")
        self.assertTrue(out["ok"])
        entries = self._wait_for_log_count(3, timeout=4.0)
        self.assertGreaterEqual(len(entries), 3, entries)
        self.assertEqual(entries[0]["data"], "hunter2")
        self.assertEqual(entries[1]["data"], "")
        self.assertIn("--sensitive", entries[1]["argv"])
        self.assertIn("--clear", entries[2]["argv"])
        self.assertFalse((self.state / "current_clip").exists())

    def test_clears_even_when_persistence_daemon_holds_secret(self):
        # Simulates wl-clip-persist: wl-copy exits early, --clear alone does not
        # remove current_clip, so only the empty overwrite flushes the secret.
        extra = {"EXIT_EARLY": "1", "SIMULATE_PERSIST": "1"}
        self._call("unlock", stdin="correct horse\n", extra_env=extra)
        out = self._call("copy", "--id", "a1", "--field", "password", "--clear", "1", extra_env=extra)
        self.assertTrue(out["ok"])
        entries = self._wait_for_log_count(3, timeout=4.0)
        self.assertGreaterEqual(len(entries), 3, entries)
        self.assertEqual((self.state / "current_clip").read_text(), "")

    def test_does_not_clear_user_replacement_copy(self):
        extra = {"EXIT_EARLY": "1"}
        self._call("unlock", stdin="correct horse\n", extra_env=extra)
        out = self._call("copy", "--id", "a1", "--field", "password", "--clear", "1", extra_env=extra)
        self.assertTrue(out["ok"])
        self._wait_for_log_count(1, timeout=2.0)
        # User copies something else right away.
        (self.state / "current_clip").write_text("user text")
        __import__("time").sleep(1.4)
        self.assertEqual((self.state / "current_clip").read_text(), "user text")
        self.assertEqual(len(self._read_log()), 1)

    def test_newer_copy_cancels_older_timer(self):
        self._call("unlock", stdin="correct horse\n")
        self._call("copy", "--id", "a1", "--field", "password", "--clear", "1")
        self._wait_for_log_count(1, timeout=2.0)
        # Second copy with a longer timer supersedes the 1s timer.
        self._call("copy", "--id", "b2", "--field", "password", "--clear", "3")
        self._wait_for_log_count(2, timeout=2.0)
        __import__("time").sleep(1.4)
        # After 1.4s the first timer expired, but the second secret must still be intact.
        self.assertEqual((self.state / "current_clip").read_text(), "s3cret")
        # Wait for the second timer (3s) to clear it.
        entries = self._wait_for_log_count(4, timeout=4.0)
        self.assertIn("--clear", entries[-1]["argv"])


if __name__ == "__main__":
    unittest.main()
