#!/usr/bin/env python3
"""The Programs app's backend: what it lists, what it refuses, and what a removal touches.

Runs against a temporary home with stub package managers; nothing real is queried or removed.
"""
import contextlib
import importlib.util
import io
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.dont_write_bytecode = True
SCRIPT = Path(__file__).resolve().parents[1] / "programs" / "programs.py"


def load(home, path=None):
    env = {"HOME": str(home), "XDG_DATA_DIRS": str(home / "sys/share"), "XDG_CURRENT_DESKTOP": "Hyprland",
           "PATH": path or str(home / "stubs")}
    with mock.patch.dict(os.environ, env, clear=True):
        spec = importlib.util.spec_from_file_location("programs_under_test", SCRIPT)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
    return module, env


class Base(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name).resolve() / "home"
        (self.home / "stubs").mkdir(parents=True)
        self.p, env = load(self.home)
        patcher = mock.patch.dict(os.environ, env, clear=True)
        patcher.start()
        self.addCleanup(patcher.stop)
        # Only the temporary folders exist for these tests.
        dirs = mock.patch.object(self.p, "data_dirs", lambda: [str(self.home / ".local/share"), str(self.home / "sys/share")])
        dirs.start()
        self.addCleanup(dirs.stop)

    def write(self, rel, text="", mode=0o644):
        path = self.home / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
        path.chmod(mode)
        return path

    def desktop(self, name, exec_, extra="", base=".local/share"):
        return self.write(f"{base}/applications/{name}.desktop",
                          f"[Desktop Entry]\nType=Application\nName={name}\nExec={exec_}\n{extra}\n")

    def stub(self, name, script):
        self.write(f"stubs/{name}", f"#!/bin/sh\n{script}\n", 0o755)

    def catalog(self, native=None):
        with mock.patch.object(self.p, "native_manager", lambda: native):
            return self.p.Catalog(cached=False)


class Parsing(Base):
    def test_exec_drops_environment_and_field_codes(self):
        self.assertEqual(self.p.parse_exec('env A=1 B=2 "/opt/My App/app" --x %U'), ["/opt/My App/app", "--x"])
        self.assertEqual(self.p.parse_exec("flatpak run org.x.Y @@u %U @@"), ["flatpak", "run", "org.x.Y"])

    def test_dnf_tables(self):
        text = """Package  Arch   Version  Repository  Size
Removing:
 firefox  x86_64 0:1      <unknown>  4 MiB
Removing dependent packages:
 firefox-langpacks x86_64 0:1 updates 1 MiB
Removing unused dependencies:
 mozilla-filesystem noarch 0:1 updates 1 KiB

Transaction Summary:
 Removing:           3 packages
"""
        self.assertEqual(self.p.parse_dnf(text), ["firefox", "firefox-langpacks", "mozilla-filesystem"])

    def test_flatpak_sizes(self):
        self.assertEqual(self.p.parse_size("15.5\u00a0MB"), 15_500_000)
        self.assertEqual(self.p.parse_size("1.1 GB"), 1_100_000_000)


class Managers(Base):
    def test_pacman_aur_preview_omits_nosave(self):
        self.stub("pacman", """
            case "$*" in
                "-Rs --print --print-format %n -- teamspeak") printf 'teamspeak\\nlibvoice\\n' ;;
                *) echo "unexpected preview arguments: $*" >&2; exit 1 ;;
            esac
        """)
        manager = self.p.Pacman()
        self.assertEqual(manager.simulate("teamspeak"), {"removes": ["teamspeak", "libvoice"]})

    def test_pacman_plan_and_refusal(self):
        self.stub("pacman", 'case "$*" in *needed*) echo "error: failed to prepare transaction" >&2; '
                            'echo ":: removing needed breaks dependency \'needed\' required by other" >&2; exit 1;; '
                            '*) printf "app\\nlibapp\\n";; esac')
        self.assertEqual(self.p.Pacman().simulate("app"), {"removes": ["app", "libapp"]})
        self.assertEqual(self.p.Pacman().simulate("needed"), {"blocked": "needed", "detail": ["other"]})
        self.assertEqual(self.p.Pacman().command("app"), ["pacman", "-Rns", "--noconfirm", "app"])

    def test_pacman_database(self):
        desc = "%NAME%\napp\n\n%VERSION%\n1.2-1\n\n%SIZE%\n2048\n\n%INSTALLDATE%\n99\n"
        self.write("db/app-1.2-1/desc", desc)
        self.stub("pacman", 'case "$1" in -Qmq) echo app;; -Qo) echo "/usr/bin/app is owned by app 1.2-1";; esac')
        manager = self.p.Pacman()
        manager.db = self.home / "db"
        self.assertEqual(manager.owners(["/usr/bin/app"]), {"/usr/bin/app": "app"})
        self.assertEqual(manager.info({"app"})["app"], {"version": "1.2-1", "size": 2048, "installed": 99, "aur": True})

    def test_apt(self):
        self.stub("apt-get", 'printf "Purg app [1.0]\\nPurg libapp:amd64 [1.0]\\n"')
        self.stub("dpkg", 'printf "app:amd64: /usr/bin/app\\ndiversion by x from: /usr/bin/y\\n"')
        self.assertEqual(self.p.Apt().simulate("app"), {"removes": ["app", "libapp"]})
        self.assertEqual(self.p.Apt().owners(["/usr/bin/app"]), {"/usr/bin/app": "app"})

    def test_zypper_asks_rpm_who_needs_it(self):
        self.stub("zypper", "exit 0")
        self.stub("rpm", 'echo "app is needed by (installed) other-1.0.x86_64" >&2; exit 1')
        self.assertEqual(self.p.Rpm().simulate("app"), {"blocked": "needed", "detail": ["other-1.0.x86_64"]})
        self.assertIn("--clean-deps", self.p.Rpm().command("app"))

    def test_portage(self):
        self.write("db/media-video/vlc-3.0.1-r2/CONTENTS",
                   "dir /usr/bin\nobj /usr/bin/vlc abc 123\nobj /usr/share/applications/my vlc.desktop abc 123\n"
                   "sym /usr/bin/cvlc -> vlc 123\n")
        self.write("db/media-video/vlc-3.0.1-r2/SIZE", "4096\n")
        manager = self.p.Portage()
        manager.db = self.home / "db"
        owned = manager.owners(["/usr/bin/vlc", "/usr/bin/cvlc", "/usr/share/applications/my vlc.desktop", "/usr/bin/x"])
        self.assertEqual(set(owned.values()), {"media-video/vlc"})
        self.assertEqual(len(owned), 3)
        info = manager.info({"media-video/vlc"})["media-video/vlc"]
        self.assertEqual((info["version"], info["size"]), ("3.0.1-r2", 4096))
        self.stub("emerge", 'printf " media-video/vlc\\n    selected: 3.0.1-r2\\n   protected: none\\n"')
        self.assertEqual(manager.simulate("media-video/vlc"), {"removes": ["media-video/vlc"]})
        self.stub("emerge", 'printf "  media-video/vlc-3.0.1 pulled in by:\\n    kde-apps/x-1 requires media-video/vlc\\n"')
        self.assertEqual(manager.simulate("media-video/vlc"), {"blocked": "needed", "detail": ["kde-apps/x-1"]})


class Listing(Base):
    def test_only_visible_programs(self):
        self.stub("tool", "")
        self.desktop("Tool", "tool")
        self.desktop("Hidden", "tool", "NoDisplay=true")
        self.desktop("GnomeOnly", "tool", "OnlyShowIn=GNOME;")
        self.desktop("ii-music", "sh -c x")
        self.assertEqual([p["name"] for p in self.catalog().programs.values()], ["Tool"])

    def test_shell_packages_are_protected(self):
        for name in ("mpv", "kitty", "hyprland", "media-video/mpv", "quickshell-git", "python3"):
            self.assertTrue(self.p.is_protected(name), name)
        for name in ("steam", "firefox", "code", "pythonic"):
            self.assertFalse(self.p.is_protected(name), name)

    def test_shortcut_never_takes_its_host(self):
        """A web app, a game or a Wine program is not the browser, Steam or Wine."""
        native = mock.Mock(kind="rpm", stamp=lambda: [0], info=lambda _: {}, locked=lambda _: "")
        native.owners = lambda paths: {p: "chrome" for p in paths if "chrome" in p}
        chrome = self.write("sys/bin/chrome", "", 0o755)
        self.desktop("chrome", str(chrome), base="sys/share")
        self.desktop("web", f"{chrome} --app-id=abc")
        self.desktop("page", f"{chrome} https://example.org")
        self.desktop("game", "steam steam://rungameid/42")
        with mock.patch.object(self.p, "HOME", self.home / "nobody"):
            kinds = {p["name"]: p["kind"] for p in self.catalog(native).programs.values()}
        self.assertEqual(kinds, {"chrome": "rpm", "web": "webapp", "page": "shortcut", "game": "steam"})


class Folders(Base):
    def folder(self, rel, names):
        exe = self.write(rel, "", 0o755)
        found = self.p.own_folder(str(exe), names)
        return found and str(Path(found).relative_to(self.home))

    def test_program_folders(self):
        self.assertEqual(self.folder(".local/zed.app/bin/zed", ["zed"]), ".local/zed.app")
        self.assertEqual(self.folder("ideaIU-1/idea-IU-2/bin/idea", ["idea"]), "ideaIU-1")

    def test_never_a_shared_or_unrelated_folder(self):
        self.assertEqual(self.folder("projects/bin/tool", ["tool"]), "")
        self.assertEqual(self.folder("Downloads/tool", ["tool", "Downloads"]), "")
        self.assertEqual(self.folder(".local/bin/local", ["local"]), "")
        self.assertEqual(self.folder("tool", ["tool", "home"]), "")

    def test_never_a_repository(self):
        self.write("code/tool/.git/HEAD")
        self.assertEqual(self.folder("code/tool/tool", ["tool"]), "")

    def test_root_deletes_are_fenced(self):
        for path in ("/opt/app", "/usr/local/bin/app", "/usr/share/applications/app.desktop"):
            self.assertTrue(self.p.root_allowed(path), path)
        for path in ("/", "/opt", "/opt/", "/opt/../etc", "/usr", "/usr/local/bin", "/usr/bin/app", "/etc/passwd", "/home/x"):
            self.assertFalse(self.p.root_allowed(path), path)


class Removal(Base):
    def setUp(self):
        super().setUp()
        self.stub("gio", f'/usr/bin/mkdir -p {self.home}/trash; shift 2; exec /usr/bin/mv "$1" {self.home}/trash/')
        self.stub("du", 'echo 1')
        self.app = self.write("AppImages/coolapp.appimage", "x" * 10, 0o755)
        self.entry = self.desktop("coolapp", f"{self.app} %U", "Icon=coolapp")
        self.icon = self.write(".local/share/icons/hicolor/48x48/apps/coolapp.png")
        self.config = self.write(".config/coolapp/settings.json").parent
        self.cache = self.write(".cache/coolapp/blob").parent
        self.other = self.write(".config/other/settings.json")

    def remove(self, token=None, leftovers=()):
        catalog = self.catalog()
        program = next(iter(catalog.programs.values()))
        plan = catalog.plan(program)
        with contextlib.redirect_stdout(io.StringIO()):
            return plan, self.p.uninstall(catalog, program, token or plan["token"], set(leftovers))

    def test_everything_related_goes(self):
        plan, result = self.remove(leftovers=[str(self.config), str(self.cache), str(self.other)])
        self.assertEqual({r["path"] for r in plan["leftovers"]}, {str(self.config), str(self.cache)})
        self.assertTrue(result["ok"], result)
        for path in (self.app, self.entry, self.icon, self.config, self.cache):
            self.assertFalse(path.exists(), path)
        self.assertTrue(self.other.exists(), "a path outside the plan must be ignored")
        self.assertTrue((self.home / "trash/coolapp.appimage").exists())
        self.assertTrue((self.home / "trash/coolapp").exists(), "settings go to the trash")

    def test_unchosen_leftovers_stay(self):
        _, result = self.remove()
        self.assertTrue(result["ok"])
        self.assertTrue(self.config.exists() and self.cache.exists())

    def test_a_changed_plan_removes_nothing(self):
        _, result = self.remove(token="stale")
        self.assertEqual(result["blocked"], "changed")
        self.assertTrue(self.app.exists() and self.entry.exists())

    def native(self, removes):
        exe = self.write("sys/bin/pkgapp", "", 0o755)
        self.entry.unlink()
        self.desktop("pkgapp", str(exe), base="sys/share")
        native = mock.Mock(kind="rpm", stamp=lambda: [0], info=lambda _: {}, locked=lambda _: "")
        native.owners = lambda paths: {p: "pkgapp" for p in paths if "pkgapp" in p}
        native.simulate = lambda _: {"removes": removes}
        native.command = lambda _: ["true"]
        self.leftover = self.write(".config/pkgapp/x").parent
        with mock.patch.object(self.p, "HOME", self.home / "nobody"):
            catalog = self.catalog(native)
        return catalog, next(iter(catalog.programs.values()))

    def test_protected_dependents_block(self):
        catalog, program = self.native(["pkgapp", "hyprland"])
        plan = catalog.plan(program)
        self.assertEqual((plan["blocked"], plan["detail"]), ("protected", ["hyprland"]))

    def test_dismissed_password_removes_nothing(self):
        self.stub("pkexec", "exit 126")
        catalog, program = self.native(["pkgapp"])
        token = catalog.plan(program)["token"]
        with contextlib.redirect_stdout(io.StringIO()):
            result = self.p.uninstall(catalog, program, token, {str(self.leftover)})
        self.assertEqual(result["blocked"], "cancelled")
        self.assertTrue(self.leftover.exists())


if __name__ == "__main__":
    unittest.main()
