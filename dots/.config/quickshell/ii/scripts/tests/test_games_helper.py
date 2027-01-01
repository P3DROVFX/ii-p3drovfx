#!/usr/bin/env python3
"""The Games page's helper, on a made-up home: what it finds, what it matches and what it runs."""

import importlib.util
import json
import os
import stat
import tempfile
import unittest
from pathlib import Path
from unittest import mock

SCRIPT = Path(__file__).resolve().parents[1] / "filemanager/games_helper.py"


def write(path, text="", run=False):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(text if isinstance(text, bytes) else text.encode())
    if run:
        path.chmod(path.stat().st_mode | stat.S_IXUSR)
    return path


class GamesHelperTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        self.bin = self.home / "path"
        self.bin.mkdir()
        env = {"HOME": tmp.name, "PATH": str(self.bin), "XDG_DATA_DIRS": str(self.home / "usr"), "QML_IMPORT_PATH": "/shell", "QT_QUICK_CONTROLS_STYLE": "Basic"}
        patch = mock.patch.dict(os.environ, env, clear=True)
        patch.start()
        self.addCleanup(patch.stop)
        spec = importlib.util.spec_from_file_location("games_helper", SCRIPT)
        self.g = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(self.g)
        # Not the drives of the machine the test runs on.
        real = self.g.glob.glob
        patch = mock.patch.object(self.g.glob, "glob", lambda p, **k: real(p, **k) if p.startswith(tmp.name) else [])
        patch.start()
        self.addCleanup(patch.stop)

    def steam(self, games, more=""):
        root = self.home / ".local/share/Steam"
        for appid, (name, state) in games.items():
            write(root / f"steamapps/appmanifest_{appid}.acf", f'"AppState"\n{{\n"appid" "{appid}"\n"name" "{name}"\n"StateFlags" "{state}"\n}}')
        write(root / "steamapps/libraryfolders.vdf", f'"libraryfolders"\n{{\n"0"\n{{\n"path" "{root}"\n"apps"\n{{\n}}\n}}\n{more}}}')
        return root

    # ── What is there ───────────────────────────────────────────────────

    def test_only_installed_steam_games(self):
        self.steam({"10": ("Here", 4), "11": ("Updating", 1030), "12": ("Queued", 1026), "13": ("Proton 9.0", 4)})
        _, games, reach = self.g.discover_steam_games()
        self.assertEqual([x["title"] for x in games], ["Here", "Updating"])
        self.assertEqual(reach, {"complete": True, "elsewhere": []})

    def test_games_of_a_drive_that_is_away_are_told(self):
        self.steam({"10": ("Here", 4)}, '"1"\n{\n"path" "/nowhere/SteamLibrary"\n"apps"\n{\n"730" "123"\n}\n}\n')
        self.assertEqual(self.g.discover_steam_games()[2], {"complete": True, "elsewhere": ["730"]})

    def test_steam_shortcuts(self):
        exe = write(self.home / "Games/Red Game 2/bin/RG2.exe")
        item = b"\x02appid\x00" + (2327558538).to_bytes(4, "little") + b"\x01AppName\x00RG2.exe\x00\x01Exe\x00\"" + str(exe).encode() + b"\"\x00\x02LastPlayTime\x00" + (1700000000).to_bytes(4, "little")
        write(self.steam({}) / "userdata/1/config/shortcuts.vdf", b"\x00shortcuts\x00\x000\x00" + item + b"\x08\x08\x08")
        game = self.g.discover_steam_games()[1][0]
        self.assertEqual((game["title"], game["missing"], game["last"]), ("Red Game 2", False, 1700000000000))
        self.assertEqual(game["gameid"], str((2327558538 << 32) | 0x02000000))

    def test_lutris_entries_of_games_steam_removed(self):
        lutris = [{"source": "lutris", "runner": "Lutris · Steam", "appid": a} for a in ("1", "2", "3")] + [{"source": "lutris", "runner": "Lutris · Wine", "appid": ""}]
        kept = self.g.without_uninstalled(lutris, {"1"}, {"complete": True, "elsewhere": ["2"]})
        self.assertEqual([x["appid"] for x in kept], ["1", "2", ""])

    def test_roms(self):
        for name in ("switch/Game One [0100000011D90000][v0].nsp", "switch/Game One [0100000011D90800][v65536].nsp", "switch/Game One [DLC].nsp",
                     "ps1/Disc (USA).cue", "ps2/Other.iso", "stuff/linux.iso", "3ds/Hand (USA) (En,Fr).3ds", "gba/Same (USA).gba", "gba/Same (Europe).gba"):
            write(self.home / "ROMs" / name, "x")
        games, reach = self.g.discover_roms()
        self.assertEqual(sorted((x["title"], x["platform"]) for x in games), [("Disc", "PS1"), ("Game One", "Switch"), ("Hand", "3DS"), ("Other", "PS2"), ("Same", "GBA"), ("Same", "GBA")])
        self.assertIn(str(self.home / "ROMs"), reach["roots"])
        self.assertEqual(len(self.g.deduplicate_and_merge_games(games)), 6)

    def test_one_entry_for_a_game_in_two_launchers(self):
        games = [{"id": "steam:1", "appid": "1", "title": "A", "source": "steam"}, {"id": "lutris:9", "appid": "1", "title": "A™", "source": "lutris", "playtime": 5}]
        merged = self.g.deduplicate_and_merge_games(games)
        self.assertEqual([(x["id"], x["aka"], x["alsoIn"], x["playtime"]) for x in merged], [("steam:1", ["lutris:9"], ["Lutris"], 5)])

    def test_files_gone_is_not_a_drive_away(self):
        write(self.home / "Games/other")
        (self.home / "drive").mkdir()
        self.assertTrue(self.g.files_gone(str(self.home / "Games/Deleted/a.exe")))
        self.assertFalse(self.g.files_gone(str(self.home / "drive/Game/a.exe")))
        self.assertFalse(self.g.files_gone("/mnt/no-such-drive/Game/a.exe"))

    # ── Emulators ───────────────────────────────────────────────────────

    def test_an_appimage_is_found_by_its_menu_entry(self):
        app = write(self.home / "AppImages/citron.appimage", run=True)
        write(self.bin / "env", run=True)
        write(self.home / ".local/share/applications/citron.desktop", f"[Desktop Entry]\nName=citron\nExec=env DESKTOPINTEGRATION=1 {app} %f\nTryExec={app}\n")
        self.assertEqual(self.g.emulator_for("Switch"), ("citron", ["env", "DESKTOPINTEGRATION=1", str(app), "%f"]))

    def test_an_appimage_with_no_entry(self):
        app = write(self.home / "Applications/Eden-v0.2.1-linux.AppImage", run=True)
        self.assertEqual(self.g.emulator_for("Switch"), ("eden", [str(app), "%f"]))

    def test_an_entry_whose_program_is_gone(self):
        write(self.home / ".local/share/applications/citron.desktop", "[Desktop Entry]\nName=citron\nExec=/gone/citron %f\n")
        self.assertEqual(self.g.emulator_for("Switch"), ("", []))

    def test_retroarch_only_with_a_core(self):
        write(self.bin / "retroarch", run=True)
        self.assertEqual(self.g.emulator_for("GBA")[0], "")
        core = write(self.home / ".config/retroarch/cores/mgba_libretro.so")
        self.assertEqual(self.g.emulator_for("GBA")[1][1:], ["-L", str(core), "%f"])

    # ── Running ─────────────────────────────────────────────────────────

    def test_options_as_steam_reads_them(self):
        env = {}
        self.assertEqual(self.g.with_options(["game"], "DXVK=1 wrap %command% -w", env), ["wrap", "game", "-w"])
        self.assertEqual(env, {"DXVK": "1"})
        self.assertEqual(self.g.with_options(["game"], "--full", {}), ["game", "--full"])

    def test_a_game_runs_in_its_folder_without_the_shells_settings(self):
        game = write(self.home / "My Game/run me.sh", '#!/bin/sh\npwd > out\necho "$1 [$QML_IMPORT_PATH$QT_QUICK_CONTROLS_STYLE]" >> out\n', run=True)
        os.environ["PATH"] += ":/usr/bin:/bin"
        with mock.patch.object(self.g.shutil, "which", lambda name: None if name == "gamemoderun" else f"/usr/bin/{name}"):
            self.assertTrue(self.g.launch_game({"source": "exe", "file": str(game), "launch": "--go"})["ok"])
        self.assertEqual((game.parent / "out").read_text().splitlines(), [str(game.parent), "--go []"])

    def test_what_goes_wrong_is_said(self):
        bad = write(self.home / "bad.sh", "#!/bin/sh\necho no display >&2\nexit 3\n", run=True)
        self.assertEqual(self.g.launch_game({"source": "exe", "file": str(bad)})["error"], "no display")
        self.assertIn("is not there", self.g.launch_game({"source": "exe", "file": "/mnt/x/a.exe"})["error"])
        rom = write(self.home / "a.nsp")
        self.assertIn("No emulator for Switch", self.g.launch_game({"source": "emu", "file": str(rom), "platform": "Switch", "runner": "citron"})["error"])
        self.assertIn("not there any more", self.g.launch_game({"source": "lutris", "lutrisId": "4", "missing": True, "title": "A"})["error"])

    # ── Covers ──────────────────────────────────────────────────────────

    def test_names_that_are_the_same_game(self):
        for wanted, found in (("Pokemon Sword", "Pokémon Sword and Shield"), ("Pokemon Arceus", "Pokémon Legends: Arceus"), ("The Forest", "The Forest")):
            self.assertTrue(self.g.same_game(wanted, found), (wanted, found))
        for wanted, found in (("Camaleon", "Chameleon"), ("Forest", "Forest Ranger Life"), ("Red Dead Redemption 2", "Red Dead Redemption")):
            self.assertFalse(self.g.same_game(wanted, found), (wanted, found))

    def test_a_page_that_is_not_a_game_gives_no_cover(self):
        pages = {"1": {"index": 1, "title": "Camaleon", "description": "American actor", "thumbnail": {"source": "http://x/a.jpg"}}}
        with mock.patch.object(self.g, "_get_json", return_value={"query": {"pages": pages}}), mock.patch.object(self.g, "_download_file") as get:
            self.assertEqual(self.g.resolve_cover({"title": "Camaleon", "source": "lutris"}, None), "")
            get.assert_not_called()

    def test_no_network_is_not_no_cover(self):
        with mock.patch.object(self.g, "_get", side_effect=self.g.Unreachable):
            self.assertIsNone(self.g.resolve_cover({"title": "Some Game", "source": "exe"}, None))
        self.assertFalse(list(self.g.COVER_CACHE.glob("*.none")))


if __name__ == "__main__":
    unittest.main()
