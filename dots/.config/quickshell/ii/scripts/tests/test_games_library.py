#!/usr/bin/env python3
"""The gaming mode's library (scripts/games) on a made-up home: what it finds, what it joins and what it runs."""

import contextlib
import hashlib
import io
import json
import os
import shutil
import sqlite3
import stat
import struct
import sys
import tempfile
import time
import unittest
import warnings
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "games"))

from ii_games import about, apps, art, emulators, heroic, launch, launchers, library, lutris, model, owned, paths, programs, roms, shops, steam, transfers, vdf, videos, watch  # noqa: E402
import games as games_cli  # noqa: E402


def write(path, text="", run=False):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(text if isinstance(text, bytes) else text.encode())
    if run:
        path.chmod(path.stat().st_mode | stat.S_IXUSR)
    return path


class Home(unittest.TestCase):
    """A home with nothing in it, and a PATH where only what a test puts exists."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name).resolve()
        self.bin = self.home / "path"
        self.bin.mkdir()
        env = {"HOME": str(self.home), "PATH": str(self.bin), "XDG_DATA_DIRS": str(self.home / "usr"), "XDG_RUNTIME_DIR": str(self.home / "run"),
               "QML_IMPORT_PATH": "/shell", "QT_QUICK_CONTROLS_STYLE": "Basic", "MALLOC_CONF": "narenas:1"}
        # Not the drives, the Flatpaks or the Steam of the machine the test runs on.
        real = roms.glob.glob
        for patch in (mock.patch.dict(os.environ, env, clear=True),
                      mock.patch.object(roms.glob, "glob", lambda p, **k: real(p, **k) if p.startswith(str(self.home)) else []),
                      mock.patch.object(apps, "flatpak_dirs", lambda: [self.home / ".local/share/flatpak"]),
                      mock.patch.object(steam, "is_running", lambda: True)):
            patch.start()
            self.addCleanup(patch.stop)
        emulators.forget()

    def program(self, name, text="#!/bin/sh\n"):
        return write(self.bin / name, text, run=True)

    def flatpak(self, app):
        self.program("flatpak")
        (self.home / ".local/share/flatpak/app" / app).mkdir(parents=True)

    def settings(self, **values):
        write(paths.settings_file(), json.dumps(values))

    def steam(self, games, root=None, libraries=()):
        root = root or self.home / ".local/share/Steam"
        for appid, more in games.items():
            self.manifest(root, appid, **more)
        entries = "".join(f'"{i}" {{ "path" "{p}" "apps" {{ }} }}\n' for i, p in enumerate([root, *libraries]))
        write(root / "steamapps/libraryfolders.vdf", f'"libraryfolders"\n{{\n{entries}}}')
        return root

    def manifest(self, root, appid, name="Game", flags=4, folder="", **more):
        extra = "".join(f'"{k}" "{v}"\n' for k, v in more.items())
        write(root / f"steamapps/appmanifest_{appid}.acf",
              f'"AppState"\n{{\n"appid" "{appid}"\n"name" "{name}"\n"StateFlags" "{flags}"\n"installdir" "{folder or name}"\n{extra}'
              '"UserConfig"\n{\n"name" "not this one"\n"appid" "0"\n}\n}')

    def ids(self, games):
        return sorted(g["id"] for g in games)


class SteamTests(Home):
    def test_names_inside_a_manifest_do_not_replace_the_games(self):
        self.steam({"10": {"name": "Here"}})
        self.assertEqual([(g["id"], g["title"]) for g in steam.scan()["games"]], [("steam:10", "Here")])

    def test_a_game_that_is_updating_stays_in_the_library(self):
        self.steam({"1": {"name": "Whole"}, "2": {"name": "Waiting", "flags": 6}, "3": {"name": "Updating", "flags": 1030},
                    "4": {"name": "New", "flags": 1026, "BytesToDownload": 90, "BytesToStage": 8192}})
        write(self.home / ".local/share/Steam/steamapps/downloading/4/part/a", "x" * 4096)
        games = {g["title"]: g for g in steam.scan()["games"]}
        self.assertEqual({k: g["state"] for k, g in games.items()},
                         {"Whole": "installed", "Waiting": "installed", "Updating": "updating", "New": "downloading"})
        self.assertTrue(games["Waiting"]["needsUpdate"])
        self.assertEqual(games["New"]["progress"], {"done": 4096, "total": 8192})

    def test_tools_are_not_games_and_a_game_called_proton_is(self):
        root = self.steam({"1": {"name": "Proton 9.0"}, "2": {"name": "Proton Experimental"}, "3": {"name": "Steam Linux Runtime 3.0 (sniper)"},
                           "4": {"name": "Proton Pulse"}, "5": {"name": "GE Something"}})
        write(root / "steamapps/common/GE Something/toolmanifest.vdf")
        self.assertEqual([g["title"] for g in steam.scan()["games"]], ["Proton Pulse"])

    def test_times_of_every_account(self):
        root = self.steam({"10": {"name": "Here"}})
        for user, minutes, last in (("1", 30, 1000), ("2", 90, 500)):
            write(root / f"userdata/{user}/config/localconfig.vdf",
                  '"UserLocalConfigStore" { "Software" { "Valve" { "Steam" { "apps" { "10" { "LastPlayed" "%d" "Playtime" "%d" "cloud" { "quota" "1" } } } } } } }' % (last, minutes))
        g = steam.scan()["games"][0]
        self.assertEqual((g["playtime"], g["last"]), (90, 1000000))

    def test_a_library_that_is_away_is_told(self):
        self.steam({"10": {}}, libraries=["/mnt/nowhere/SteamLibrary"])
        self.assertEqual(steam.scan()["away"], ["/mnt/nowhere/SteamLibrary"])

    def test_each_steam_is_opened_with_its_own_program(self):
        self.program("steam")
        self.flatpak(steam.APP)
        self.steam({"10": {"name": "Package"}})
        self.steam({"20": {"name": "Box"}}, root=self.home / ".var/app" / steam.APP / ".local/share/Steam")
        via = {g["title"]: g["launch"]["via"] for g in steam.scan()["games"]}
        self.assertEqual(via, {"Package": "native", "Box": "flatpak"})
        self.assertEqual(steam.command("10", "native", True), [str(self.bin / "steam"), "steam://rungameid/10"])
        self.assertEqual(steam.command("20", "flatpak", False)[1:], ["run", steam.APP, "-silent", "steam://rungameid/20"])

    def shortcuts(self, root, items):
        data = b"\0shortcuts\0"
        for i, (sid, name, exe) in enumerate(items):
            data += b"\0%d\0\2appid\0%s\1AppName\0%s\0\1Exe\0%s\0\2LastPlayTime\0%s\x08" % (i, struct.pack("<I", sid), name.encode(), exe.encode(), struct.pack("<I", 7))
        write(root / "userdata/1/config/shortcuts.vdf", data + b"\x08\x08")

    def test_shortcuts_that_run_the_same_program_are_different_games(self):
        root = self.steam({})
        self.shortcuts(root, [(3000000001, "Metroid Fusion", '"/usr/bin/retroarch"'), (3000000002, "Golden Sun", '"/usr/bin/retroarch"'), (3000000003, "Chrono Trigger", "/usr/bin/flatpak")])
        games = model.merge(steam.scan()["games"])
        self.assertEqual(sorted(g["title"] for g in games), ["Chrono Trigger", "Golden Sun", "Metroid Fusion"])
        self.assertEqual({g["state"] for g in games}, {"installed"})
        self.assertEqual(next(g for g in games if g["title"] == "Golden Sun")["launch"]["gameid"], str((3000000002 << 32) | 0x02000000))

    def test_a_shortcut_cut_short_loses_only_itself(self):
        root = self.steam({"10": {"name": "Here"}})
        write(root / "userdata/1/config/shortcuts.vdf", b"\0shortcuts\0\0000\0\1AppName\0Half")
        self.assertEqual(self.ids(steam.scan()["games"]), ["steam:10"])

    def test_pictures_in_folders_named_by_their_hash(self):
        root = self.steam({"10": {}})
        hero = write(root / "appcache/librarycache/10/abcdef/library_hero.jpg", "x")
        cover = write(root / "userdata/1/config/grid/10p.png", "x")
        self.assertEqual(steam.scan()["games"][0]["art"], {"hero": str(hero), "cover": str(cover)})


def branch(tree, name):
    """A tree as Steam writes it: with the names of the fields in place, or as numbers of a table."""
    out = b""
    for key, value in tree.items():
        if isinstance(value, dict):
            out += b"\0" + name(key) + branch(value, name) + b"\x08"
        elif isinstance(value, int):
            out += b"\x02" + name(key) + struct.pack("<I", value)
        else:
            out += b"\x01" + name(key) + value.encode() + b"\0"
    return out


class OwnedTests(Home):
    """The games of the account that are not installed, in each of the forms Steam has kept them."""
    APPS = {10: ("Here", "Game"), 20: ("Owned", "game"), 30: ("Its Music", "Music"), 40: ("A Demo", "Demo"), 50: ("Of Somebody Else", "Game"), 60: ("Free For All", "Game")}

    def setUp(self):
        super().setUp()
        self.root = self.home / ".local/share/Steam"
        SteamTests.steam(self, {"10": {"name": "Here"}})
        data = struct.pack("<II", 0x06555628, 1)
        for package, held in {0: [60], 7: [10, 20], 8: [30, 40]}.items():
            tree = {str(package): {"packageid": package, "appids": {str(i): a for i, a in enumerate(held)}}}
            data += struct.pack("<I20sIQ", package, b"s" * 20, 1, 2) + branch(tree, lambda k: k.encode() + b"\0") + b"\x08"
        write(self.root / "appcache/packageinfo.vdf", data + struct.pack("<I", 0xFFFFFFFF))

    def app(self, number, name):
        title, kind = self.APPS[number]
        return branch({"appinfo": {"appid": number, "common": {"name": title, "type": kind, "oslist": "windows,linux"}, "extended": {"a": "b"}}}, name) + b"\x08"

    def whole(self, magic):
        keys = []
        table = lambda k: struct.pack("<I", keys.index(k) if k in keys else keys.append(k) or len(keys) - 1)  # noqa: E731
        name = table if magic == 0x07564429 else lambda k: k.encode() + b"\0"
        body = b""
        for number in self.APPS:
            data = struct.pack("<IIQ20sI", 2, 0, 0, b"s" * 20, 1) + (b"" if magic == 0x07564427 else b"b" * 20) + self.app(number, name)
            body += struct.pack("<II", number, len(data)) + data
        head = struct.pack("<II", magic, 1)
        if magic != 0x07564429:
            return head + body + b"\0\0\0\0"
        return head + struct.pack("<q", 16 + len(body) + 4) + body + b"\0\0\0\0" + struct.pack("<I", len(keys)) + b"".join(k.encode() + b"\0" for k in keys)

    def shard(self, numbers, base=0, summed=True):
        keys = []
        name = lambda k: struct.pack("<I", keys.index(k) if k in keys else keys.append(k) or len(keys) - 1)  # noqa: E731
        rows = body = b""
        for number in numbers:
            tree = self.app(number, name)
            one = hashlib.sha1(tree).digest() + tree
            others = [number + 1000] if number == 20 else []
            # As long as the countries where it is not out, and the other things it comes with.
            rows += struct.pack("<6IQB20s2IBI", number, base + len(body), len(one) - (0 if summed else 20), 9, 1, 2, 3, 0, b"s" * 20, 1, 0, 0, len(others))
            rows += struct.pack(f"<{len(others)}I3iB", *others, 0, 0, 0, 0) + (b"BR,US" if number == 20 else b"") + b"\0"
            body += one
        table = b"".join(k.encode() + b"\0" for k in keys)
        return struct.pack("<11I", 0x0756442A, 1, 0, 256, len(numbers), len(rows), len(keys), len(table), len(body), 7, 8) + rows + table + body

    def owned(self):
        out = steam.scan()
        return {g["title"]: g["state"] for g in out["games"]}, out["warnings"]

    def test_the_one_file(self):
        for magic in owned.APPS:
            with self.subTest(magic=hex(magic)):
                write(self.root / "appcache/appinfo.vdf", self.whole(magic))
                self.assertEqual(self.owned(), ({"Here": "installed", "Owned": "available"}, []))
                shutil.rmtree(paths.cache_dir())

    def test_the_many_files_and_not_the_old_one(self):
        write(self.root / "appcache/appinfo.vdf", b"old")
        write(self.root / "appcache/appinfo/appinfo_00.vdf", self.shard([10, 50]))
        write(self.root / "appcache/appinfo/appinfo_01.vdf", self.shard([20, 30, 40, 60], summed=False))
        write(self.root / "appcache/appinfo/appinfo_02.vdf", self.shard([]))
        self.assertEqual(self.owned(), ({"Here": "installed", "Owned": "available"}, []))

    def test_an_index_nobody_expected(self):
        data = self.shard([20, 30])
        rows = struct.unpack_from("<11I", data)[5]
        write(self.root / "appcache/appinfo/appinfo_00.vdf", data[:44] + b"\xff" * rows + data[44 + rows:])
        self.assertEqual(self.owned()[0]["Owned"], "available")

    def test_a_file_that_is_half_written_does_not_take_the_others_with_it(self):
        write(self.root / "appcache/appinfo/appinfo_00.vdf", b"half")
        write(self.root / "appcache/appinfo/appinfo_01.vdf", self.shard([20]))
        found, warnings = self.owned()
        self.assertEqual((found["Owned"], len(warnings)), ("available", 1))

    def test_an_empty_list_says_why(self):
        note = lambda: steam.scan()["note"]  # noqa: E731
        write(self.root / "appcache/appinfo.vdf", self.whole(0x07564429))
        self.assertEqual(note(), "")
        write(self.root / "appcache/appinfo.vdf", struct.pack("<II", 0x07564499, 1))
        shutil.rmtree(paths.cache_dir())
        self.assertEqual(note(), "unread")
        licenses = self.root / "appcache/packageinfo.vdf"
        write(self.root / "appcache/appinfo.vdf", self.whole(0x07564429))
        tree = {"7": {"packageid": 7, "appids": {"0": 10}}}
        write(licenses, struct.pack("<II", 0x06555628, 1) + struct.pack("<I20sIQ", 7, b"s" * 20, 1, 2) + branch(tree, lambda k: k.encode() + b"\0") + b"\x08" + b"\xff" * 4)
        self.assertEqual(note(), "allHere")
        write(licenses, struct.pack("<III", 0x06555628, 1, 0xFFFFFFFF))
        self.assertEqual(note(), "noAccount")
        licenses.unlink()
        self.assertEqual(note(), "noAccount")
        self.assertEqual(library.scan()["sources"]["steam"]["note"], "noAccount")
        self.assertEqual(paths.read_json(library.index_file())["sources"]["steam"]["note"], "noAccount")

    def test_licenses_in_a_form_nobody_knows(self):
        write(self.root / "appcache/appinfo.vdf", self.whole(0x07564429))
        write(self.root / "appcache/packageinfo.vdf", b"\0" * 90)
        (self.root / "appcache/librarycache/20").mkdir(parents=True)
        found, warnings = self.owned()
        self.assertEqual((found, len(warnings)), ({"Here": "installed", "Owned": "available"}, 1))

    def test_the_doctor_says_nothing_of_who_it_is(self):
        write(self.root / "appcache/appinfo/appinfo_00.vdf", self.shard([20]))
        write(self.root / "config/loginusers.vdf", '"users" { "76561190000000001" { "AccountName" "secretname" "PersonaName" "Somebody" "MostRecent" "1" } }')
        said = io.StringIO()
        with contextlib.redirect_stdout(said):
            games_cli.doctor()
        said = said.getvalue()
        self.assertIn("licenses: 4 things", said)
        self.assertIn("names: 1 games", said)
        for secret in ("secretname", "Somebody", "7656119", str(self.home)):
            self.assertNotIn(secret, said)

    def test_a_form_nobody_knows_is_said_and_the_shop_knows_the_names(self):
        write(self.root / "appcache/appinfo.vdf", struct.pack("<II", 0x07564499, 1) + b"x" * 90)
        found, warnings = self.owned()
        self.assertEqual((found, len(warnings)), ({"Here": "installed"}, 1))
        answer = {"response": {"store_items": [{"appid": 10, "name": "Here", "type": 0}, {"appid": 20, "name": "Owned", "type": 0}, {"appid": 30, "name": "Its Music", "type": 11}]}}
        with mock.patch.object(art, "ask", lambda *a, **k: answer):
            self.assertTrue(owned.names_from_the_shop(self.root))
            self.assertFalse(owned.names_from_the_shop(self.root))
        self.assertEqual(self.owned()[0], {"Here": "installed", "Owned": "available"})

    def test_a_game_that_was_removed_is_not_installed_because_the_account_could_not_be_read(self):
        write(self.root / "appcache/appinfo.vdf", b"xxxxxxxxxx")
        library.scan()
        (self.root / "steamapps/appmanifest_10.acf").unlink()
        self.assertEqual(library.scan()["games"], {})


class TransferTests(Home):
    def follow(self, steps, patience=0.0):
        """Runs it with a clock of its own: each step changes the disk before the next look."""
        said, now = [], [100.0]
        todo = iter(steps)

        def sleep(seconds):
            now[0] += seconds
            next(todo, lambda: None)()
        with mock.patch.object(transfers.time, "sleep", sleep), mock.patch.object(transfers.time, "monotonic", lambda: now[0]):
            out = transfers.follow(said.append, patience)
        return said, out

    def test_steam_by_what_is_on_the_disk(self):
        SteamTests.steam(self, {"1": {"name": "Whole"}, "2": {"name": "New", "flags": 1026, "BytesToStage": 4096 * 100, "BytesDownloaded": 0}})
        base = self.home / ".local/share/Steam/steamapps"
        write(base / "downloading/2/a", b"x" * 4096 * 10)
        steps = [lambda: write(base / "downloading/2/b", b"x" * 4096 * 40), *[lambda: None] * 8,
                 lambda: SteamTests.steam(self, {"1": {"name": "Whole"}, "2": {"name": "New"}})]
        said, out = self.follow(steps)
        rows = [s["downloads"][0] for s in said if s.get("downloads")]
        self.assertEqual((rows[0]["id"], rows[0]["done"], rows[0]["total"], rows[0]["phase"]), ("steam:2", 40960, 409600, "downloading"))
        self.assertEqual((rows[1]["done"], rows[1]["speed"], rows[1]["left"]), (204800, 81920, 2))
        self.assertEqual(rows[-1]["phase"], "waiting")
        self.assertEqual(out["changed"], ["steam:2"])

    def test_nothing_is_downloaded(self):
        self.assertEqual(self.follow([]), ([{"downloads": []}], {"ok": True, "changed": []}))

    def test_one_that_begins_while_it_waits(self):
        SteamTests.steam(self, {})
        said, out = self.follow([lambda: None, lambda: SteamTests.steam(self, {"5": {"name": "Asked", "flags": 1026}}), lambda: SteamTests.steam(self, {"5": {"name": "Asked"}})], 20)
        self.assertEqual(out["changed"], ["steam:5"])

    def test_heroic_by_its_log(self):
        item = {"type": "install", "params": {"appName": "abc", "runner": "legendary", "gameInfo": {"title": "Alone: II"}}}
        queue = write(self.home / ".config/heroic/store/download-manager.json", json.dumps({"queue": [item, {"params": {"appName": "b", "runner": "gog", "gameInfo": {"title": "Next"}}}], "finished": []}))
        write(self.home / ".local/state/Heroic/logs/heroic.log", "(10:00:00) INFO:    [DownloadManager]: Progress for Alone: II: 12.5%/1.2GB/00:10:00 Down: 2MB/s / Disk: 1MB/s\n"
              "(10:00:01) INFO:    [Legendary]: Progress for Alone: II: 42.3%/1.2GiB/01:05:00 Down: 12.5MB/s / Disk: 9MB/s\nsomething else\n")
        said, _ = self.follow([lambda: queue.write_text('{"queue": []}')])
        first, second = said[0]["downloads"]
        self.assertEqual(first, {"id": "heroic:legendary:abc", "title": "Alone: II", "phase": "downloading", "done": 4230, "total": 10000, "speed": int(12.5 * 1024 ** 2), "left": 3900})
        self.assertEqual((second["id"], second["phase"]), ("heroic:gog:b", "waiting"))


class LauncherTests(Home):
    def heroic(self, root=None):
        root = root or self.home / ".config/heroic"
        (self.home / "Games/Celeste").mkdir(parents=True, exist_ok=True)
        write(root / "legendaryConfig/legendary/installed.json", json.dumps({
            "Salt": {"app_name": "Salt", "title": "Celeste", "install_path": str(self.home / "Games/Celeste"), "executable": "Celeste.exe", "platform": "Windows", "install_size": 9},
            "Extra": {"title": "Celeste DLC", "is_dlc": True}}))
        write(root / "store_cache/legendary_library.json", json.dumps({"library": [
            {"app_name": "Salt", "title": "Celeste", "art_square": "https://pictures/celeste.jpg", "art_cover": "https://pictures/wide.jpg"},
            {"app_name": "Pepper", "title": "Hades", "is_installed": False}]}))
        write(root / "gog_store/installed.json", json.dumps({"installed": [{"appName": "1207", "install_path": str(self.home / "gone/Witcher"), "platform": "windows"}]}))
        write(root / "store_cache/gog_library.json", json.dumps({"games": [{"app_name": "1207", "title": "The Witcher"}]}))
        write(root / "store/timestamp.json", json.dumps({"Salt": {"lastPlayed": "2026-12-30T10:00:00.000Z", "totalPlayed": 75}}))

    def test_heroic_tells_what_is_here_from_what_is_on_the_account(self):
        self.heroic()
        games = {g["title"]: g for g in heroic.scan()["games"]}
        self.assertEqual({k: g["state"] for k, g in games.items()}, {"Celeste": "installed", "Hades": "available", "The Witcher": "missing"})
        self.assertEqual((games["Celeste"]["playtime"], games["Celeste"]["artUrls"]["cover"]), (75, "https://pictures/celeste.jpg"))

    def test_heroic_is_run_by_itself_and_not_by_whoever_owns_its_links(self):
        self.program("xdg-open")
        self.assertEqual(heroic.command("legendary", "Salt", "native"), ["xdg-open", "heroic://launch?appName=Salt&runner=legendary"])
        self.flatpak(heroic.APP)
        self.assertEqual(heroic.command("legendary", "Salt", "flatpak")[1:], ["run", heroic.APP, "--no-gui", "--no-sandbox", "heroic://launch?appName=Salt&runner=legendary"])

    def lutris(self, rows, root=None):
        root = root or self.home / ".local/share/lutris"
        root.mkdir(parents=True)
        db = sqlite3.connect(root / "pga.db")
        db.execute("CREATE TABLE games (id INTEGER PRIMARY KEY, name TEXT, slug TEXT, runner TEXT, directory TEXT, installed INTEGER, playtime REAL, lastplayed INTEGER,"
                   " service TEXT, service_id TEXT, configpath TEXT)")
        db.execute("CREATE TABLE categories (id INTEGER PRIMARY KEY, name TEXT)")
        db.execute("CREATE TABLE games_categories (game_id INTEGER, category_id INTEGER)")
        for row in rows:
            db.execute(f"INSERT INTO games ({', '.join(row)}) VALUES ({', '.join('?' * len(row))})", list(row.values()))
        db.execute("INSERT INTO categories VALUES (1, '.hidden')")
        db.execute("INSERT INTO games_categories VALUES (3, 1)")
        db.commit()
        db.close()
        return root

    def test_lutris(self):
        exe = write(self.home / "Games/quake/quake.exe")
        root = self.lutris([{"id": 1, "name": "Quake", "slug": "quake", "runner": "wine", "directory": str(self.home / "Games/quake"), "installed": 1, "playtime": 1.5, "lastplayed": 100, "configpath": "quake-1"},
                            {"id": 2, "name": "Old", "runner": "linux", "installed": 0}, {"id": 3, "name": "Hidden", "runner": "linux", "installed": 1},
                            {"id": 4, "name": "Of Steam", "runner": "steam", "installed": 1, "service": "steam", "service_id": "77"}])
        write(root / "games/quake-1.yml", f"game:\n  arch: win64\n  exe: '{exe}'\n  prefix: /x\nsystem:\n  exe: no\n")
        games = {g["title"]: g for g in lutris.scan()["games"]}
        self.assertEqual(sorted(games), ["Of Steam", "Quake"])
        self.assertEqual((games["Quake"]["file"], games["Quake"]["playtime"], games["Quake"]["last"]), (str(exe), 90, 100000))
        self.steam({"10": {}})
        self.assertEqual([g["title"] for g in lutris.drop_removed(list(games.values()), steam.scan())], ["Quake"])

    def test_lutris_knows_what_is_on_the_accounts(self):
        root = self.lutris([{"id": 1, "name": "Here", "slug": "here", "runner": "wine", "installed": 1, "service": "egs", "service_id": "a"}])
        with sqlite3.connect(root / "pga.db") as conn:
            conn.execute("CREATE TABLE service_games (id INTEGER, service TEXT, appid TEXT, name TEXT, details TEXT)")
            conn.executemany("INSERT INTO service_games VALUES (?, ?, ?, ?, '')", [(1, "egs", "a", "Here"), (2, "egs", "b", "Away"), (3, "steam", "9", "Of Steam"), (4, "flathub", "x", "A Program")])
        conn.close()
        self.assertEqual({g["id"]: g["state"] for g in lutris.scan()["games"]}, {"lutris:1": "installed", "lutris:egs:b": "available"})

    def test_a_database_that_is_not_one_is_an_error_and_not_an_empty_library(self):
        write(self.home / ".local/share/lutris/pga.db", "not a database, just text that is long enough to be read")
        self.assertEqual(len(lutris.scan()["errors"]), 1)

    def test_bottles(self):
        box = self.home / ".var/app" / shops.BOTTLES / "data/bottles"
        write(box / "library.yml", "abc:\n  bottle:\n    name: Tools\n    path: Tools\n  id: 1\n  name: Grim Fandango\n  thumbnail: grid:g.png\n")
        write(box / "bottles/Tools/bottle.yml", "Name: Tools\nEnvironment: Application\nExternal_Programs:\n  id-1:\n    name: Grim Fandango\n    path: /nowhere/grim.exe\n  id-2:\n    name: Notepad\n    path: C:\\notepad.exe\nParameters:\n  dxvk: true\n")
        write(box / "bottles/Play/bottle.yml", "Name: Play\nEnvironment: Gaming\nExternal_Programs:\n  id-3:\n    name: 'Baldur''s Gate'\n    path: /nowhere/bg.exe\n    removed: false\n  id-4:\n    name: Gone\n    path: /x.exe\n    removed: true\n")
        cover = write(box / "bottles/Tools/grids/g.png", "x")
        games = {g["title"]: g for g in shops.scan_bottles()["games"]}
        self.assertEqual(sorted(games), ["Baldur's Gate", "Grim Fandango"])
        self.assertEqual(games["Grim Fandango"]["art"], {"cover": str(cover)})
        self.flatpak(shops.BOTTLES)
        self.assertEqual(shops.bottles_command("Play", "Baldur's Gate", "flatpak")[1:],
                         ["run", "--command=bottles-cli", shops.BOTTLES, "run", "-b", "Play", "-p", "Baldur's Gate"])

    def test_itch(self):
        (self.home / "itch/a-game").mkdir(parents=True)
        db = self.home / ".config/itch/db/butler.db"
        db.parent.mkdir(parents=True)
        conn = sqlite3.connect(db)
        conn.executescript(
            "CREATE TABLE games (id INTEGER, title TEXT, short_text TEXT, cover_url TEXT, still_cover_url TEXT, classification TEXT);"
            "CREATE TABLE install_locations (id TEXT, path TEXT);"
            "CREATE TABLE caves (id TEXT, game_id INTEGER, install_location_id TEXT, install_folder_name TEXT, custom_install_folder TEXT, seconds_run INTEGER, installed_size INTEGER, last_touched_at TEXT, installed_at TEXT);"
            f"INSERT INTO install_locations VALUES ('l', '{self.home / 'itch'}');"
            "INSERT INTO games VALUES (1, 'A Game', '', '', '', 'game'), (2, 'A Book', '', '', '', 'book');"
            "INSERT INTO caves VALUES ('c1', 1, 'l', 'a-game', '', 600, 5, '2026-12-30T10:00:00Z', NULL), ('c2', 2, 'l', 'a-book', '', 0, 0, NULL, NULL);")
        conn.close()
        found = shops.scan_itch()
        self.assertEqual(found["errors"], [])
        self.assertEqual([(g["title"], g["playtime"], g["state"]) for g in found["games"]], [("A Game", 10, "installed")])

    def test_minecraft(self):
        write(self.home / ".local/share/PrismLauncher/instances/pack/instance.cfg", "[General]\nname=My Pack\nlastLaunchTime=1767000000000\ntotalTimePlayed=7200\n")
        g = shops.scan_minecraft()["games"][0]
        self.assertEqual((g["title"], g["playtime"], g["last"]), ("My Pack", 120, 1767000000000))

    def test_menu_entries_that_are_games(self):
        self.program("supertux2")
        self.program("steam")
        for stem, categories, run in (("supertux2", "Game;ArcadeGame;", "supertux2 %U"), ("Some Game", "Game;", "steam steam://rungameid/10"),
                                      ("trainer", "Utility;Game;", "supertux2"), ("gone", "Game;", "nothing-here")):
            write(self.home / f".local/share/applications/{stem}.desktop", f"[Desktop Entry]\nName={stem}\nExec={run}\nCategories={categories}\n[Desktop Action x]\nName=no\nExec=no\n")
        games = shops.scan_desktop(set())["games"]
        self.assertEqual([(g["title"], g["launch"]["argv"]) for g in games], [("supertux2", ["supertux2"])])


class RomTests(Home):
    def rom(self, path, text="x"):
        return write(self.home / "ROMs" / path, text)

    def found(self):
        return {os.path.basename(g["file"]): g["system"] for g in roms.scan()["games"]}

    def test_the_folder_says_what_a_shared_type_is(self):
        for path in ("psx/A.chd", "ps2/B.chd", "saturn/C.chd", "snes/D.zip", "megadrive/E.zip", "gc/F.iso", "wii/G.rvz", "other/H.chd", "other/I.zip", "gba/readme.txt"):
            self.rom(path)
        self.assertEqual(self.found(), {"A.chd": "ps1", "B.chd": "ps2", "C.chd": "saturn", "D.zip": "snes", "E.zip": "megadrive", "F.iso": "gc", "G.rvz": "wii"})

    def test_a_game_of_several_discs_is_one(self):
        for name in ("X (Disc 1).chd", "X (Disc 2).chd", "Y (Disc 1).cue", "Y (Disc 1).bin", "Y (Disc 2).cue", "Y (Disc 2).bin", "Y.m3u", "Z (Disc 2).cue"):
            self.rom(f"psx/{name}")
        games = {os.path.basename(g["file"]): (g["title"], g["discs"]) for g in roms.scan()["games"]}
        self.assertEqual(games, {"X (Disc 1).chd": ("X", 2), "Y.m3u": ("Y", 2), "Z (Disc 2).cue": ("Z", 1)})

    def test_what_is_not_a_game_of_its_own(self):
        self.rom("switch/Game [0100000000010000][v0].nsp")
        self.rom("switch/Game [0100000000010800][v65536].nsp")
        self.rom("switch/Game [UPD].nsp")
        self.rom("gba/media/covers/picture.gba")
        self.assertEqual(list(self.found().values()), ["switch"])

    def test_collections_on_other_folders(self):
        write(self.home / "Emulation/roms/gba/A.gba")
        write(self.home / "Games/switch/B.xci")
        write(self.home / "Games/Loose/C.nsp")
        write(self.home / "Games/SomeGame/model.3ds")
        write(self.home / "disc/gb/D.gb")
        write(self.home / "ES-DE/settings/es_settings.xml", f'<?xml version="1.0"?>\n<string name="ROMDirectory" value="{self.home / "disc"}" />\n<bool name="x" value="true" />\n')
        self.assertEqual(self.found(), {"A.gba": "gba", "B.xci": "switch", "C.nsp": "switch", "D.gb": "gb"})

    def test_links_to_folders_and_never_twice(self):
        real = write(self.home / "disc/gba/A.gba")
        (self.home / "ROMs").mkdir()
        (self.home / "ROMs/gba").symlink_to(real.parent)
        (real.parent / "again").symlink_to(real.parent)
        self.assertEqual(self.found(), {"A.gba": "gba"})

    def test_more_than_six_hundred(self):
        for i in range(700):
            self.rom(f"gba/{i:03}.gba")
        self.assertEqual(len(roms.scan()["games"]), 700)

    def test_a_ps3_folder_has_the_name_of_its_game(self):
        key, title = b"TITLE\0", "My Game\0".encode()
        sfo = b"\0PSF" + struct.pack("<IIII", 0x101, 36, 44, 1) + struct.pack("<HHIII", 0, 0x204, len(title), 16, 0) + key + b"\0\0" + title
        self.rom("ps3/BLUS1/PS3_GAME/USRDIR/EBOOT.BIN")
        self.rom("ps3/BLUS1/PS3_GAME/PARAM.SFO", sfo)
        self.assertEqual([(g["title"], g["system"]) for g in roms.scan()["games"]], [("My Game", "ps3")])


class EmulatorTests(Home):
    def test_it_opens_the_game_and_not_the_emulators_window(self):
        self.program("duckstation-qt")
        self.assertEqual(emulators.command("ps1", "/r/a.cue"), [str(self.bin / "duckstation-qt"), "-batch", "-fullscreen", "--", "/r/a.cue"])

    def test_a_box_sees_the_folder_of_the_game(self):
        # Handing over only the .cue leaves the .bin out.
        self.flatpak("org.duckstation.DuckStation")
        self.assertEqual(emulators.command("ps1", "/disc/psx/a.cue")[1:],
                         ["run", "--filesystem=/disc/psx", "org.duckstation.DuckStation", "-batch", "-fullscreen", "--", "/disc/psx/a.cue"])

    def test_retroarch_only_with_a_core(self):
        self.program("retroarch")
        self.assertEqual(emulators.command("gba", "/r/a.gba"), [])
        core = write(self.home / "my cores/mgba_libretro.so")
        write(self.home / ".config/retroarch/retroarch.cfg", 'libretro_directory = "~/my cores"\n')
        self.assertEqual(emulators.command("gba", "/r/a.gba"), [str(self.bin / "retroarch"), "-f", "-L", str(core), "/r/a.gba"])

    def test_the_chosen_one_first(self):
        self.program("mgba-qt")
        self.program("sameboy")
        self.assertIn("mgba-qt", emulators.command("gb", "/r/a.gb")[0])
        self.assertIn("sameboy", emulators.command("gb", "/r/a.gb", "sameboy")[0])
        self.assertIn("mgba-qt", emulators.command("gb", "/r/a.gb", "one-that-was-removed")[0])
        mine = write(self.home / "my emulator", run=True)
        self.assertEqual(emulators.command("gb", "/r/a.gb", str(mine)), [str(mine), "/r/a.gb"])

    def test_an_appimage(self):
        path = write(self.home / "Applications/pcsx2-v2.3.AppImage", run=True)
        write(self.home / "Applications/pcsx2-v2.4.AppImage")  # not allowed to run
        self.assertEqual(emulators.command("ps2", "/r/a.iso")[0], str(path))

    def test_appimages_wherever_they_are_and_however_they_are_called(self):
        for name, key in {"Downloads/Eden-Linux-v0.1.0-amd64-gcc-standard.AppImage": "eden", "Área de trabalho/citron_nightly-0237-x86_64_v3.appimage": "citron",
                          "AppImages/eden.appimage": "eden", "Jogos/Emuladores/Citron/CITRON.AppImage": "citron", ".local/share/AppImage/eden_0.0.4.AppImage": "eden",
                          "Emulation/eden": "eden"}.items():
            with self.subTest(name=name):
                emulators.forget()
                path = write(self.home / name, run=True)
                self.assertEqual(emulators.command("switch", "/r/a.nsp"), [str(path), "-f", "-g", "/r/a.nsp"])
                self.assertEqual([c["key"] for c in emulators.choices("switch")], [key])
                path.unlink()

    def test_what_is_not_that_emulator(self):
        for name in ("citra-room.AppImage", "Edenic.AppImage", "my-eden.AppImage", "code/.git/x", "code/deep/eden.AppImage"):
            write(self.home / name, run=True)
        self.assertEqual(emulators.choices("switch") + emulators.choices("3ds"), [])

    def test_the_menu_says_where_an_appimage_is(self):
        path = write(self.home / ".tools/x/y/emu.AppImage", run=True)
        self.program("env")
        write(self.home / ".local/share/applications/appimagekit_12-Eden.desktop", f"[Desktop Entry]\nName=Eden\nExec=env DESKTOPINTEGRATION=1 {path} %f\n")
        write(self.home / ".local/share/applications/Zelda.desktop", f"[Desktop Entry]\nName=Citron\nExec={path} -g /r/zelda.nsp\n")
        self.assertEqual(emulators.command("switch", "/r/a.nsp"), ["env", "DESKTOPINTEGRATION=1", str(path), "-f", "-g", "/r/a.nsp"])
        self.assertEqual(len(emulators.choices("switch")), 1)

    def test_a_game_opens_with_an_appimage(self):
        path = write(self.home / "Downloads/Eden-Linux-v0.1.0-amd64.AppImage")
        write(self.home / "roms/switch/Celeste.nsp")
        found = library.scan()["games"]
        gid = next(iter(found))
        self.assertEqual(found[gid]["runner"], "")
        self.assertEqual(launch.explain(gid)["code"], "asleep")
        # Chosen by the person, and then it is the one for all of that system.
        self.assertEqual([f["name"] for f in programs.show("switch")["files"]], [path.name])
        self.assertEqual(programs.use("switch", str(path)), {"ok": True, "system": "switch", "file": str(path), "label": "Eden"})
        emulators.forget()
        self.assertEqual(launch.explain(gid)["cmd"][-4:], [str(path), "-f", "-g", str(self.home / "roms/switch/Celeste.nsp")])

    def test_choosing_a_program_in_a_folder(self):
        mine = write(self.home / "stuff/thing.AppImage")
        write(self.home / "stuff/notes.txt")
        (self.home / "stuff/more").mkdir()
        inside = programs.show("switch", str(self.home / "stuff"))
        self.assertEqual(([f["name"] for f in inside["files"]], [f["name"] for f in inside["folders"]], inside["up"]), (["thing.AppImage"], ["more"], str(self.home)))
        self.assertEqual(programs.use("switch", str(mine))["label"], "thing.AppImage")
        self.assertEqual(emulators.command("switch", "/r/a.nsp", str(mine)), [str(mine), "/r/a.nsp"])
        self.assertEqual(programs.use("switch", str(self.home / "gone"))["code"], "missing")

    def test_the_folders_that_were_added_in_the_emulator(self):
        odd = self.home / "Coisas/Meus jogos é"
        write(odd / "Celeste.nsp")
        write(self.home / ".config/citron/qt-config.ini", "[UI]\nPaths\\gamedirs\\1\\path=UserNAND\nPaths\\gamedirs\\2\\path=" + str(odd).replace("é", "\\xe9") + "\nPaths\\gamedirs\\3\\path=" + str(self.home / "gone") + "\n")
        out = roms.scan()
        self.assertEqual(([g["title"] for g in out["games"]], out["away"]), (["Celeste"], []))


class LibraryTests(Home):
    def test_one_entry_for_a_game_in_two_launchers(self):
        a = model.game("steam:1", "Hades™", "steam", state="available", appid="1", launch={"kind": "steam"})
        b = model.game("heroic:legendary:x", "HADES", "heroic", store="Epic", playtime=5, launch={"kind": "heroic"})
        c = model.game("heroic:gog:y", "Hades", "heroic", store="GOG", launch={"kind": "heroic"})
        d = model.game("emu:/r/hades.nsp", "Hades", "emu")
        out = model.merge([a, b, c, d])
        self.assertEqual([g["id"] for g in out], ["heroic:legendary:x", "emu:/r/hades.nsp"])
        self.assertEqual([v["id"] for v in out[0]["versions"]], ["heroic:gog:y", "steam:1"])

    def test_two_entries_of_one_launcher_stay_two(self):
        out = model.merge([model.game("lutris:1", "Doom", "lutris", file="/a"), model.game("lutris:2", "Doom", "lutris", file="/a")])
        self.assertEqual(len(out), 2)

    def test_names_in_other_alphabets(self):
        out = model.merge([model.game("lutris:1", "東方紅魔郷", "lutris"), model.game("steam:2", "ゼルダ", "steam")])
        self.assertEqual(len(out), 2)

    def test_a_disc_that_was_unplugged_keeps_its_games(self):
        disc = self.home / "disc"
        self.steam({"10": {"name": "Here"}}, libraries=[disc])
        self.manifest(disc, "20", "Away")
        (disc / "steamapps/common/Away").mkdir(parents=True)
        library.scan()
        library.change("steam:20", fav=True)
        disc.rename(self.home / "unplugged")
        games = library.scan()["games"]
        self.assertEqual(games["steam:20"]["state"], "offline")
        row = next(r for r in json.loads(library.index_file().read_text())["games"] if r["id"] == "steam:20")
        self.assertTrue(row["fav"])
        (self.home / "unplugged").rename(disc)
        self.assertEqual(library.scan()["games"]["steam:20"]["state"], "installed")

    def test_a_game_that_was_uninstalled_leaves(self):
        root = self.steam({"10": {}, "20": {"name": "Other"}})
        library.scan()
        (root / "steamapps/appmanifest_20.acf").unlink()
        self.assertEqual(list(library.scan()["games"]), ["steam:10"])

    def test_a_launcher_that_breaks_does_not_take_the_others(self):
        self.steam({"10": {}})
        with mock.patch.object(library.heroic, "scan", side_effect=KeyError("surprise")):
            out = library.scan()
        self.assertEqual(list(out["games"]), ["steam:10"])
        self.assertIn("surprise", out["sources"]["heroic"]["errors"][0])

    def test_what_the_file_manager_knew(self):
        exe = write(self.home / "My Game/play.sh", run=True)
        write(self.home / ".local/state/quickshell/user/apps/filemanager.json", json.dumps({
            "games": [{"id": "steam:10", "source": "steam", "fav": True}, {"id": "x", "source": "local", "title": "Mine", "file": str(exe)}], "hiddenGames": ["steam:20"]}))
        self.steam({"10": {}, "20": {"name": "Other"}})
        library.scan()
        rows = {r["title"]: r for r in json.loads(library.index_file().read_text())["games"]}
        self.assertEqual((rows["Game"].get("fav"), rows["Other"].get("hidden"), rows["Mine"]["source"]), (True, True, "custom"))

    def test_time_played_of_what_keeps_no_count(self):
        rom = write(self.home / "ROMs/gba/A.gba")
        write(library.sessions_file(), json.dumps({"id": f"emu:{rom}", "start": 0, "end": 600000}) + '\n{"id": "cut by the po')
        library.scan()
        self.assertEqual(json.loads(library.index_file().read_text())["games"][0]["playtime"], 10)

    def test_a_drive_away_is_not_a_deleted_file(self):
        self.assertEqual(model.state_of("/mnt/nowhere/a"), "offline")
        self.assertEqual(model.state_of(str(self.home / "gone/a")), "missing")


class LaunchTests(Home):
    def setUp(self):
        super().setUp()
        warnings.simplefilter("ignore", ResourceWarning)  # the watcher is meant to outlive who starts it
        # Games here are scripts, and these are what they use.
        for name in ("sh", "sleep", "env", "true"):
            (self.bin / name).symlink_to(f"/bin/{name}" if os.path.exists(f"/bin/{name}") else f"/usr/bin/{name}")
        self.addCleanup(self.stop_all)

    def stop_all(self):
        for s in launch.sessions():
            if s["state"] in ("starting", "updating", "running"):
                for pid in [*launch._processes(s), s["watcher"][0]]:
                    try:
                        os.kill(pid, 9)
                    except ProcessLookupError:
                        pass

    def wait(self, state, seconds=12):
        limit = time.monotonic() + seconds
        while time.monotonic() < limit:
            found = launch.sessions()
            if found and found[-1]["state"] == state:
                return found[-1]
            time.sleep(0.05)
        self.fail(f"never {state}: {launch.sessions()}")

    def custom(self, text, **more):
        path = write(self.home / "My Game/play.sh", f"#!/bin/sh\n{text}\n", run=True)
        return library.add(str(path), **more)["id"]

    def test_a_program_in_its_folder_without_the_shells_settings(self):
        gid = self.custom('pwd > out; echo "$QML_IMPORT_PATH$QT_QUICK_CONTROLS_STYLE$MALLOC_CONF|$MINE|$1" >> out; sleep 1', options="MINE=yes %command% -w")
        out = launch.launch(gid)
        self.assertTrue(out["ok"], out)
        self.wait("ended")
        self.assertEqual((self.home / "My Game/out").read_text().splitlines(), [str(self.home / "My Game"), "|yes|-w"])

    def test_one_that_closes_at_once_says_why(self):
        out = launch.launch(self.custom("echo some line; echo no such library; exit 3"))
        self.assertEqual((out["ok"], out["code"], out["error"]), (False, "closed", "no such library"))

    def test_a_game_that_forks_and_leaves_is_still_open(self):
        gid = self.custom("(sleep 4) & exit 0")
        self.assertTrue(launch.launch(gid)["ok"])
        time.sleep(1)
        self.assertEqual(launch.sessions()[-1]["state"], "running")
        self.wait("ended")

    def test_opening_it_twice_is_opening_it_once(self):
        gid = self.custom("sleep 30")
        first = launch.launch(gid)
        again = launch.launch(gid)
        self.assertTrue(again["already"])
        self.assertEqual(first["session"]["key"], again["session"]["key"])

    def test_pause_resume_and_stop(self):
        gid = self.custom("sleep 30 & wait")
        launch.launch(gid)
        session = self.wait("running")
        self.assertEqual(launch.tell("pause", gid)["processes"], 2)
        # The signal is sent, and each process stops when it is its turn.
        limit = time.monotonic() + 3
        while not all(watch.stat(p)[2] == "T" for p in launch._processes(session)) and time.monotonic() < limit:
            time.sleep(0.02)
        self.assertTrue(all(watch.stat(p)[2] == "T" for p in launch._processes(session)))
        self.assertTrue(launch.sessions()[-1]["paused"])
        self.assertTrue(launch.tell("resume")["ok"])
        launch.tell("pause")
        self.assertTrue(launch.tell("stop")["ok"])
        self.wait("ended")
        self.assertEqual(launch.tell("stop")["code"], "notRunning")

    def fake_steam(self, delay=0):
        """Like Steam: it stays, and what runs the game is a process called reaper with the game's number."""
        self.program("reaper", "#!/bin/sh\nsleep 2\n")
        self.program("steam", f'#!/bin/sh\necho "$@" >> "$HOME/asked"\nsleep {delay}\nfor a; do case "$a" in steam://rungameid/*) reaper SteamLaunch AppId="${{a##*/}}" -- game & ;; esac; done\nwait\nsleep 60\n')

    def test_steam_closed_is_opened_with_the_game(self):
        self.fake_steam(delay=1)
        self.steam({"73": {"name": "One"}, "730": {"name": "Two"}})
        library.scan()
        with mock.patch.object(steam, "is_running", lambda: False):
            self.assertTrue(launch.launch("steam:73")["ok"])
        session = self.wait("running")
        self.assertIn("AppId=73", watch.read(session["pid"], "cmdline").decode().split("\0"))
        self.assertEqual((self.home / "asked").read_text().split(), ["-silent", "steam://rungameid/73"])
        # Steam itself stays open, and the game's end is still seen.
        self.wait("ended")

    def test_a_game_steam_is_updating_is_waited_for(self):
        self.program("steam")
        root = self.steam({"73": {"name": "One", "flags": 1030}})
        library.scan()
        launch.launch("steam:73")
        self.wait("updating")
        self.manifest(root, "73", "One", 4)
        self.wait("starting")

    def test_a_game_that_heroic_runs(self):
        self.program("game", "#!/bin/sh\nsleep 2\n")
        self.program("heroic", '#!/bin/sh\n(HEROIC_APP_NAME=Salt game) &\nexit 0\n')
        folder = self.home / "Games/Celeste"
        folder.mkdir(parents=True)
        write(self.home / ".config/heroic/legendaryConfig/legendary/installed.json", json.dumps({"Salt": {"title": "Celeste", "install_path": str(folder)}}))
        library.scan()
        self.assertTrue(launch.launch("heroic:legendary:Salt")["ok"])
        self.wait("running")
        self.wait("ended")

    def test_a_launcher_that_fails_is_said(self):
        self.program("heroic", "#!/bin/sh\necho cannot open display >&2\nexit 1\n")
        folder = self.home / "Games/Celeste"
        folder.mkdir(parents=True)
        write(self.home / ".config/heroic/legendaryConfig/legendary/installed.json", json.dumps({"Salt": {"title": "Celeste", "install_path": str(folder)}}))
        library.scan()
        launch.launch("heroic:legendary:Salt")
        session = self.wait("failed")
        self.assertEqual((session["code"], session["error"]), ("launcher", "cannot open display"))

    def test_why_a_game_does_not_open(self):
        write(self.home / "ROMs/gba/A.gba")
        self.steam({"10": {}})
        library.scan()
        codes = [launch.explain(g)["code"] for g in (f"emu:{self.home}/ROMs/gba/A.gba", "steam:10", "steam:11")]
        self.assertEqual(codes, ["noEmulator", "noLauncher", "notFound"])

    def test_windows_programs_get_a_place_of_their_own(self):
        self.program("umu-run")
        gid = library.add(str(write(self.home / "Some Game/game.exe")))["id"]
        out = launch.explain(gid)
        self.assertEqual(out["cmd"], [str(self.bin / "umu-run"), str(self.home / "Some Game/game.exe")])
        self.assertTrue(out["env"]["WINEPREFIX"].startswith(str(self.home / ".local/share/ii-games/prefixes/")))

    def test_gamemode_can_be_turned_off_for_one(self):
        self.program("gamemoderun")
        gid = self.custom("true")
        self.assertEqual(launch.explain(gid)["cmd"][0], "gamemoderun")
        library.change(gid, gamemode="off")
        self.assertNotIn("gamemoderun", launch.explain(gid)["cmd"])

    def test_a_watcher_that_was_killed_leaves_no_game_open(self):
        launch.launch(self.custom("sleep 30"))
        session = self.wait("running")
        game = launch._processes(session)
        os.kill(session["watcher"][0], 9)
        for pid in game:
            os.kill(pid, 9)
        time.sleep(0.2)
        self.assertEqual(launch.sessions(), [])


class InstallTests(Home):
    def asked(self, game):
        with mock.patch.object(library, "find", lambda gid: game), mock.patch.object(launch.subprocess, "Popen") as popen:
            return launch.install(game["id"]), [c.args[0] for c in popen.call_args_list]

    def test_each_launcher_is_asked_in_its_own_way(self):
        steam_bin, heroic_bin = self.program("steam"), self.program("heroic")
        answer, ran = self.asked(model.game("steam:7", "Away", "steam", state="available", launch={"kind": "steam", "appid": "7", "gameid": "7", "via": "native"}))
        self.assertEqual((answer["ok"], ran), (True, [[str(steam_bin), "steam://install/7"]]))
        answer, ran = self.asked(model.game("heroic:gog:x", "Away", "heroic", state="available", launch={"kind": "heroic", "store": "gog", "app": "x", "via": "native"}))
        self.assertEqual((answer["ok"], ran), (True, [[str(heroic_bin), "heroic://launch?appName=x&runner=gog"]]))
        lutris_bin = self.program("lutris")
        answer, ran = self.asked(model.game("lutris:egs:y", "Away", "lutris", state="available", launch={"kind": "lutris", "service": "egs", "appid": "y", "via": "native"}))
        self.assertEqual((answer["ok"], ran), (True, [[str(lutris_bin), "lutris:install/egs:y"]]))

    def test_what_has_no_launcher_says_so(self):
        for how, code in (({"kind": "heroic", "store": "gog", "app": "x", "via": "native"}, "noLauncher"), ({"kind": "emu"}, "unknown")):
            answer, ran = self.asked(model.game("x", "Away", "heroic", state="available", launch=how))
            self.assertEqual((answer["ok"], answer["code"], ran), (False, code, []))


class LauncherCardTests(Home):
    def test_the_ones_that_are_here_with_the_icon_of_the_menus(self):
        ran = self.home / "ran"
        for name in ("steam", "mgba"):
            self.program(name, f'#!/bin/sh\nPATH=/usr/bin:/bin\necho "{name} $*" >> "{ran}"\n')
        self.flatpak("net.lutris.Lutris")
        write(self.home / ".local/share/applications/Steam Client.desktop", "[Desktop Entry]\nName=Steam\nExec=env X=1 steam %U\nIcon=steam-hd\nCategories=Game;\n")
        # Steam writes one of these for a game, and its icon is the game's.
        write(self.home / ".local/share/applications/A Game.desktop", "[Desktop Entry]\nName=A Game\nExec=steam steam://rungameid/10\nIcon=steam_icon_10\nCategories=Game;\n")
        write(self.home / "ROMs/gba/Lebre.gba", "x")
        library.scan()
        rows = {r["id"]: r for r in json.loads(library.index_file().read_text())["launchers"]}
        self.assertEqual(list(rows), ["launcher:steam", "launcher:lutris", "launcher:mgba"])
        self.assertEqual([r["icon"] for r in rows.values()], ["steam-hd", "net.lutris.Lutris", "mgba-qt"])
        self.assertEqual(rows["launcher:mgba"]["count"], 1)
        self.assertEqual(launchers.command("lutris")[1:], ["run", "net.lutris.Lutris"])
        self.assertTrue(launchers.open_it("steam")["ok"] and launchers.open_it("mgba")["ok"])
        limit = time.monotonic() + 5
        while time.monotonic() < limit and (not ran.exists() or ran.read_text().count("\n") < 2):
            time.sleep(0.05)
        self.assertEqual(sorted(ran.read_text().split("\n"))[1:], ["mgba ", "steam steam://open/main"])

    def test_one_that_is_not_here(self):
        self.assertEqual(launchers.open_it("heroic")["code"], "noLauncher")
        self.assertEqual(launchers.open_it("rm")["code"], "notFound")


class FormatTests(unittest.TestCase):
    def test_text(self):
        self.assertEqual(vdf.parse_text('"A" { "Path" "C:\\\\Games \\"x\\"" // no\n B { c d } "a" "1" }'), {"a": {"path": 'C:\\Games "x"', "b": {"c": "d"}, "a": "1"}})

    def test_titles(self):
        self.assertEqual(model.clean_title("Legend of Zelda, The - A Link to the Past (USA) [!]"), "The Legend of Zelda - A Link to the Past")
        self.assertEqual(model.title_from_path("/g/Red Dead Redemption 2/bin/RDR2.exe"), "Red Dead Redemption 2")

    def test_names_that_are_the_same_game(self):
        self.assertTrue(art.same_game("Hades", "Hades"))
        self.assertFalse(art.same_game("Hades", "Hades II Soundtrack"))
        self.assertFalse(art.same_game("Dark Souls", "Dark Souls 3"))


class AboutTests(Home):
    """The page of a game, with what the shops answer written here."""

    def shops(self, **answers):
        def ask(url, **values):
            self.asked.append((url, values))
            for part, answer in answers.items():
                if part in url:
                    if answer is None:
                        raise art.Unreachable
                    return answer
            return {}
        self.asked = []
        for patch in (mock.patch.object(art, "ask", ask), mock.patch.object(art, "_get", lambda url, timeout=6.0: b"\xff\xd8" + url.encode() + b"x" * 2000)):
            patch.start()
            self.addCleanup(patch.stop)

    def show(self, gid, locale="pt_BR"):
        said = []
        out = about.show(gid, locale, said.append)
        return [s["about"] for s in said if "about" in s], said, out

    DATA = {"10": {"data": {"name": "Farol", "short_description": "Um <b>farol</b> &amp; o mar", "about_the_game": "<h2>A ilha</h2>Linha um.<br>Linha dois.<ul class='x'><li>Um</li><li>Dois</li></ul><img src='https://x/y.gif'>",
            "supported_languages": "Inglês<strong>*</strong>, Português<br><strong>*</strong>idiomas com áudio", "developers": ["Nove"], "genres": [{"id": "1", "description": "Aventura"}],
            "metacritic": {"score": 81}, "achievements": {"total": 25}, "release_date": {"date": "3/mar./2026"}, "linux_requirements": [], "pc_requirements": {"minimum": "<strong>Mínimos:</strong><br>8 GB"},
            "screenshots": [{"path_thumbnail": "https://s/1.jpg", "path_full": "https://s/1-full.jpg"}], "movies": [{"name": "Trailer", "thumbnail": "https://s/m.jpg", "hls_h264": "https://s/m.m3u8"}]}}}
    REVIEWS = {"response": {"query_summary": {"review_score_desc": "Muito positivas", "total_positive": 90, "total_reviews": 100}, "reviews": [{"review": "[h1]Bom[/h1] [url=https://a.b/c]veja[/url]", "voted_up": True, "author": {"playtime_forever": 185}}]}}
    NEWS = {"appnews": {"newsitems": [{"title": "Nova versão", "contents": "{STEAM_CLAN_IMAGE}/1/a.png [b]Mudou[/b] tudo", "date": 5}]}}

    def test_a_game_of_steam(self):
        root = self.steam({"10": {"name": "Farol"}})
        write(root / "userdata/1/config/librarycache/achievement_progress.json", json.dumps({"nVersion": 2, "mapCache": [[10, {"appid": 10, "unlocked": 7, "total": 25}]]}))
        self.shops(appdetails=self.DATA, GetAppReviews=self.REVIEWS, GetNewsForApp=self.NEWS, GetNumberOfCurrentPlayers={"response": {"player_count": 321}})
        pages, said, out = self.show("steam:10")
        page = pages[-1]
        self.assertTrue(out["ok"] and pages[0]["more"])
        self.assertEqual(self.asked[0][1]["l"], "brazilian")
        self.assertEqual((page["short"], page["text"]), ("Um farol & o mar", "A ilha\n\nLinha um.\nLinha dois.\n• Um\n• Dois"))
        self.assertEqual((page["languages"], page["needs"], page["critics"]), ("Inglês*, Português", "Mínimos:\n8 GB", 81))
        self.assertEqual((page["rating"]["good"], page["reviews"]), (90, [{"text": "Bom veja", "up": True, "hours": 3}]))
        self.assertEqual(page["news"], [{"title": "Nova versão", "text": "Mudou tudo", "date": 5000}])
        self.assertEqual(said[-1], {"players": 321, "unlocked": {"have": 7, "total": 25}})
        self.assertTrue(all(os.path.isfile(m["file"]) for m in page["pictures"] + page["trailers"]))
        self.assertIn(b"1-full", Path(about.picture("steam:10", 0)["file"]).read_bytes())
        self.assertFalse(about.picture("steam:10", 9)["ok"])
        # The second time nothing is asked but who is playing.
        self.asked.clear()
        self.assertEqual(self.show("steam:10")[0], [page])
        self.assertEqual(len(self.asked), 1)

    def test_with_no_network_what_was_kept_is_shown(self):
        self.steam({"10": {"name": "Farol"}})
        self.shops(appdetails=self.DATA)
        self.show("steam:10")
        self.shops(appdetails=None)
        with mock.patch.object(about.time, "time", lambda: time.monotonic() + 2e9):
            pages, _, out = self.show("steam:10")
        self.assertEqual((pages[0]["name"], out["code"], out["ok"]), ("Farol", "offline", True))

    def test_one_that_steam_does_not_have(self):
        write(self.home / "ROMs/switch/Ilha Azul.nsp", "x")
        write(self.home / "ROMs/snes/Nada Disso.sfc", "x")
        ids = {g["title"]: g["id"] for g in library.scan()["games"].values()}
        self.shops(nintendo={"response": {"docs": [{"title": "Ilha Azul", "excerpt": "No mar", "developer": "Nove", "players_to": 4, "image_url_h2x1_s": "https://n/a_image500w.jpg"}]}})
        page = self.show(ids["Ilha Azul"])[0][-1]
        self.assertEqual((page["from"], page["short"], page["developers"], page["features"]), ("nintendo", "No mar", ["Nove"], ["1-4"]))
        self.assertIn("image1600w", page["pictures"][0]["large"])
        self.assertEqual(self.show(ids["Nada Disso"])[0][-1].get("from"), None)

    def test_only_the_last_ones_are_kept(self):
        for i in range(about.GAMES + 5):
            (about.folder() / str(i)).mkdir(parents=True)
            os.utime(about.folder() / str(i), (i, i))
        about._forget_old()
        self.assertEqual(len(list(about.folder().iterdir())), about.GAMES)
        self.assertFalse((about.folder() / "0").exists())


class VideoTests(Home):
    MASTER = ('#EXTM3U\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",URI="a.m3u8"\n#EXT-X-STREAM-INF:BANDWIDTH=9,RESOLUTION=1920x1080,CODECS="avc1.64,mp4a"\nbig.m3u8?t=1\n'
              '#EXT-X-STREAM-INF:BANDWIDTH=5,RESOLUTION=1280x720,CODECS="avc1.64,mp4a"\nmiddle.m3u8?t=1\n#EXT-X-STREAM-INF:BANDWIDTH=1,RESOLUTION=640x360,CODECS="avc1.64,mp4a"\nsmall.m3u8\n')

    def setUp(self):
        super().setUp()
        self.steam({"10": {"name": "Farol"}})
        library.scan()
        self.asked = []
        pieces = "".join(f"#EXTINF:4.0,\np{i}.m4s\n" for i in range(30))
        self.site = {"m.m3u8": self.MASTER, "middle.m3u8": f'#EXTM3U\n#EXT-X-MAP:URI="init.mp4"\n{pieces}', "init.mp4": "\0\0\0\x08ftyp", **{f"p{i}.m4s": f"<{i}>" for i in range(30)}}
        self.movies = [{"hls_h264": "https://shop.test/1/m.m3u8?t=5"}]

        def get(url, timeout=6.0):
            self.asked.append(url)
            if self.site is None:
                raise art.Unreachable
            if "appdetails" in url:
                return json.dumps({"10": {"data": {"movies": self.movies}}}).encode()
            return self.site.get(url.split("?")[0].split("/")[-1], "").encode()
        patch = mock.patch.object(art, "_get", get)
        patch.start()
        self.addCleanup(patch.stop)

    def test_the_beginning_in_a_middle_size_and_only_once(self):
        out = videos.get("steam:10")
        self.assertEqual(Path(out["file"]).read_text(), "\0\0\0\x08ftyp" + "".join(f"<{i}>" for i in range(10)))
        self.assertFalse([u for u in self.asked if "big" in u or "a.m3u8" in u])
        self.asked.clear()
        self.assertEqual((videos.get("steam:10"), self.asked), (out, []))

    def test_what_is_not_there_is_not_asked_for_again(self):
        self.movies = []
        self.assertEqual(videos.get("steam:10")["code"], "none")
        self.asked.clear()
        self.assertEqual((videos.get("steam:10")["code"], self.asked), ("none", []))
        self.assertEqual(videos.get("steam:99")["code"], "none")

    def test_with_no_network_it_is_tried_another_time(self):
        site, self.site = self.site, None
        self.assertEqual(videos.get("steam:10")["code"], "offline")
        self.site = site
        self.assertTrue(videos.get("steam:10")["ok"])

    def test_a_piece_that_did_not_come_ends_it_there(self):
        del self.site["p3.m4s"]
        self.assertTrue(Path(videos.get("steam:10")["file"]).read_text().endswith("<0><1><2>"))

    def test_a_list_that_names_another_place_is_not_followed(self):
        for name, text in {"m.m3u8": self.MASTER.replace("middle.m3u8", "https://else.test/middle.m3u8"), "middle.m3u8": '#EXTM3U\n#EXT-X-MAP:URI="file:///etc/passwd"\n#EXTINF:4,\np0.m4s\n'}.items():
            with self.subTest(name=name), mock.patch.dict(self.site, {name: text}):
                self.assertEqual(videos.get("steam:10")["code"], "none")
                self.assertFalse([u for u in self.asked if "else.test" in u or "passwd" in u])
                (videos.folder() / "10.mp4").unlink()

    def test_only_the_last_ones_are_kept(self):
        for i in range(videos.KEPT + 3):
            os.utime(write(videos.folder() / f"{100 + i}.mp4", "x"), (i + 1, i + 1))
        videos.get("steam:10")
        self.assertEqual(len(list(videos.folder().iterdir())), videos.KEPT + 1)
        self.assertFalse((videos.folder() / "100.mp4").exists())


class ArtTests(Home):
    def shops(self, pages):
        """Answers as the sites do, for the addresses that start so. The rest does not exist."""
        asked = []

        def get(url, timeout=6.0):
            asked.append(url)
            for start, answer in pages.items():
                if url.startswith(start):
                    if answer is None:
                        raise art.Unreachable
                    return json.dumps(answer).encode() if isinstance(answer, dict) else answer
            return b""
        patch = mock.patch.object(art, "_get", get)
        patch.start()
        self.addCleanup(patch.stop)
        return asked

    def test_what_was_added_to_a_name_is_not_searched(self):
        self.assertEqual(art._names("Pokemon Arceus PTBR"), ["Pokemon Arceus"])
        self.assertEqual(art._names("Pokémon Sword PT BR 1.3.2"), ["Pokémon Sword"])
        self.assertEqual(art._names("Homestead - A Cozy Survival Experience"), ["Homestead - A Cozy Survival Experience", "Homestead"])
        # A number is part of the name, and the art of the whole series is not the one of this game.
        self.assertEqual(art._names("Half-Life 2 - Episode One"), ["Half-Life 2 - Episode One"])

    def test_a_game_of_a_nintendo_console_gets_its_art_from_the_shop(self):
        picture = b"\xff\xd8" + b"x" * 2000
        base = "https://www.nintendo.com/eu/media/"
        docs = [{"title": "Pokémon Legends: Z-A", "image_url_sq_s": base + "no_image500w.jpg"},
                {"title": "Pokémon Legends: Arceus", "image_url_sq_s": base + "sq_image500w.jpg", "image_url_h2x1_s": base + "h2x1_image500w.jpg"}]
        self.shops({"https://searching.nintendo-europe.com/en/select?q=Pokemon+Arceus&": {"response": {"docs": docs}}, base + "sq_image500w": picture, base + "h2x1_image1600w": picture + b"large"})
        game = model.game("emu:/r/a.nsp", "Pokemon Arceus PTBR", "emu", system="switch", file="/r/a.nsp")
        out, all_answered = art.fetch(game, {})
        self.assertTrue(all_answered)
        self.assertEqual(sorted(out), ["cover", "hero"])
        self.assertTrue(Path(out["hero"]).read_bytes().endswith(b"large"))

    def test_a_new_game_of_steam_has_its_files_somewhere_else(self):
        picture, files = b"\xff\xd8" + b"x" * 2000, "https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/77/abc/"
        item = {"assets": {"asset_url_format": "steam/apps/77/${FILENAME}?t=1", "library_capsule": "abc/library_capsule.jpg"}}
        self.shops({
            "https://store.steampowered.com/api/storesearch/": {"items": [{"id": 9, "name": "Homestead Arcana"}, {"id": 77, "name": "Homestead"}]},
            "https://api.steampowered.com/IStoreBrowseService/GetItems/v1/": {"response": {"store_items": [item]}}, files + "library_capsule.jpg?t=1": picture,
            "https://store.steampowered.com/api/appdetails?appids=77": {"77": {"success": True, "data": {"screenshots": [{"path_full": files + "ss_1.1920x1080.jpg?t=1"}]}}},
            files + "ss_1.1920x1080.jpg?t=1": picture,
        })
        out, _ = art.fetch(model.game("lutris:1", "Homestead - A Cozy Survival Experience", "lutris"), {})
        self.assertEqual(sorted(out), ["cover", "hero"])

    def test_one_shop_that_does_not_answer_does_not_stop_the_others(self):
        picture, base = b"\x89PNG" + b"x" * 2000, "https://images.gog-statics.com/"
        self.shops({"https://store.steampowered.com/": None, "https://catalog.gog.com/": {"products": [{"title": "Stardew Valley", "coverHorizontal": base + "h.png", "coverVertical": base + "v.png"}]}, base: picture})
        out, all_answered = art.fetch(model.game("custom:1", "Stardew Valley", "custom"), {})
        self.assertEqual((sorted(out), all_answered), (["cover", "hero"], False))

    def test_a_program_of_the_system_is_not_a_game_with_the_same_name(self):
        asked = self.shops({})
        self.assertEqual(art.fetch(model.game("desktop:winemine", "WineMine", "desktop"), {}), ({}, True))
        self.assertEqual(asked, [])

    def test_what_was_not_found_before_is_asked_about_again_when_there_are_more_places(self):
        rom = write(self.home / "ROMs/gba/Jogo.gba", "x")
        library.scan()
        gid = f"emu:{rom}"
        old = write(art.folder() / f"{'a' * 16}-hero.png", "x" * 2000)
        paths.write_json(library.art_file(), {gid: {"asked": 9999999999, "hero": str(old)}})
        asked = self.shops({})
        art.run([], lambda line: None)
        self.assertTrue(asked)
        # The small picture of the game running is not the banner any more, and does not stay on the disk.
        self.assertNotIn("hero", paths.read_json(library.art_file())[gid])
        self.assertFalse(old.exists())
        asked.clear()
        art.run([], lambda line: None)
        self.assertEqual(asked, [])

    def test_a_favourite_chosen_while_the_library_is_read_is_kept(self):
        rom = write(self.home / "ROMs/gba/Jogo.gba", "x")
        library.scan()
        real = library.model.merge

        def merge(games):
            library.change(f"emu:{rom}", fav=True)
            return real(games)
        with mock.patch.object(library.model, "merge", merge):
            library.scan()
        self.assertTrue(paths.read_json(library.index_file())["games"][0]["fav"])


if __name__ == "__main__":
    unittest.main()
