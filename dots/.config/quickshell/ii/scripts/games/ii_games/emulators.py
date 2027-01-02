"""Which emulator runs what, where it is, and how it is told to open a game and close after it.

Names, folders, file types and arguments follow the systems file of ES-DE, the frontend
that EmuDeck and RetroDECK set up, so a collection made for those is found as it is.
"""

import os
import re
from dataclasses import dataclass
from pathlib import Path

from . import apps, paths


@dataclass(frozen=True)
class Emulator:
    label: str
    names: tuple[str, ...]
    flatpaks: tuple[str, ...] = ()
    # How its AppImages are called, in any case, when it is not by one of `names`. None: it does not come as one.
    appimages: tuple[str, ...] = ()
    # What goes before the file. The game alone, full screen where the emulator has a way to say it.
    args: tuple[str, ...] = ()


EMULATORS: dict[str, Emulator] = {
    "retroarch": Emulator("RetroArch", ("retroarch",), ("org.libretro.RetroArch",), ("RetroArch*.AppImage",), ("-f",)),
    "duckstation": Emulator("DuckStation", ("duckstation-qt", "duckstation"), ("org.duckstation.DuckStation",), ("[Dd]uck[Ss]tation*.AppImage",), ("-batch", "-fullscreen", "--")),
    "pcsx2": Emulator("PCSX2", ("pcsx2-qt", "pcsx2"), ("net.pcsx2.PCSX2",), ("pcsx2*.AppImage",), ("-batch", "-fullscreen", "--")),
    "ppsspp": Emulator("PPSSPP", ("PPSSPPSDL", "ppsspp", "PPSSPPQt"), ("org.ppsspp.PPSSPP",), ("PPSSPP*.AppImage",), ("--fullscreen", "--pause-menu-exit")),
    "rpcs3": Emulator("RPCS3", ("rpcs3",), ("net.rpcs3.RPCS3",), ("rpcs3*.AppImage",), ("--no-gui",)),
    "shadps4": Emulator("shadPS4", ("shadps4",), (), ("[Ss]had[Pp][Ss]4*.AppImage",)),
    "dolphin": Emulator("Dolphin", ("dolphin-emu",), ("org.DolphinEmu.dolphin-emu",), ("Dolphin_Emulator*.AppImage",), ("-b", "-e")),
    "cemu": Emulator("Cemu", ("cemu", "Cemu"), ("info.cemu.Cemu",), ("Cemu*.AppImage",), ("-f", "-g")),
    "eden": Emulator("Eden", ("eden",), ("dev.eden_emu.eden",), ("eden[-_. ]*.AppImage",), ("-f", "-g")),
    "citron": Emulator("Citron", ("citron",), (), ("citron[-_. ]*.AppImage",), ("-f", "-g")),
    "suyu": Emulator("Suyu", ("suyu",), (), ("suyu[-_. ]*.AppImage",), ("-f", "-g")),
    "sudachi": Emulator("Sudachi", ("sudachi",), (), ("sudachi[-_. ]*.AppImage",), ("-f", "-g")),
    "yuzu": Emulator("yuzu", ("yuzu",), ("org.yuzu_emu.yuzu",), ("yuzu[-_. ]*.AppImage",), ("-f", "-g")),
    "ryujinx": Emulator("Ryujinx", ("ryujinx", "Ryujinx"), ("io.github.ryubing.Ryujinx", "org.ryujinx.Ryujinx"), ("*yujinx*.AppImage",), ("--fullscreen",)),
    "azahar": Emulator("Azahar", ("azahar",), ("org.azahar_emu.Azahar",), ("azahar[-_. ]*.AppImage",)),
    "lime3ds": Emulator("Lime3DS", ("lime3ds", "lime3ds-gui"), ("io.github.lime3ds.Lime3DS",), ("lime3ds*.AppImage",)),
    "citra": Emulator("Citra", ("citra-qt", "citra"), ("org.citra_emu.citra",), ("citra-qt*.AppImage",)),
    "melonds": Emulator("melonDS", ("melonDS", "melonds"), ("net.kuribo64.melonDS",), ("melonDS*.AppImage",), ("-f",)),
    "desmume": Emulator("DeSmuME", ("desmume",), ("org.desmume.DeSmuME",), ("desmume*.AppImage",)),
    "mgba": Emulator("mGBA", ("mgba-qt", "mgba"), ("io.mgba.mGBA",), ("mGBA*.AppImage",), ("-f",)),
    "sameboy": Emulator("SameBoy", ("sameboy",), ("io.github.sameboy.SameBoy",), (), ("-f",)),
    "mesen": Emulator("Mesen", ("mesen2", "mesen", "Mesen"), (), ("Mesen*.AppImage",), ("--fullscreen",)),
    "nestopia": Emulator("Nestopia UE", ("nestopia",), ("ca._0ldsk00l.Nestopia",), (), ("--fullscreen",)),
    "snes9x": Emulator("Snes9x", ("snes9x-gtk", "snes9x"), ("com.snes9x.Snes9x",), ("Snes9x*.AppImage",)),
    "bsnes": Emulator("bsnes", ("bsnes",), ("dev.bsnes.bsnes",), (), ("--fullscreen",)),
    "rmg": Emulator("Rosalie's Mupen GUI", ("RMG",), ("com.github.Rosalie241.RMG",), ("RMG*.AppImage",), ("--nogui", "-q")),
    "simple64": Emulator("simple64", ("simple64-gui",), ("io.github.simple64.simple64",), (), ("--nogui",)),
    "flycast": Emulator("Flycast", ("flycast",), ("org.flycast.Flycast",), ("flycast*.AppImage",)),
    "ymir": Emulator("Ymir", ("ymir-sdl3",), ("io.github.strikerx3.ymir",)),
    "blastem": Emulator("BlastEm", ("blastem",), ("com.retrodev.blastem",)),
    "xemu": Emulator("xemu", ("xemu",), ("app.xemu.xemu",), ("xemu*.AppImage",), ("-full-screen", "-dvd_path")),
    "mame": Emulator("MAME", ("mame",), ("org.mamedev.MAME",), ("MAME*.AppImage",)),
}


@dataclass(frozen=True)
class System:
    label: str
    # The folders its games are kept in.
    folders: tuple[str, ...]
    # Types of its own, good in any folder; and types that many systems share, good only in its folders.
    own: tuple[str, ...]
    shared: tuple[str, ...]
    emulators: tuple[str, ...]
    cores: tuple[str, ...] = ()
    # The name of its box art at thumbnails.libretro.com.
    art: str = ""


_DISC = ("iso", "chd", "cue", "m3u")
_ZIP = ("zip", "7z")
_SWITCH = ("eden", "citron", "ryujinx", "sudachi", "suyu", "yuzu")

SYSTEMS: dict[str, System] = {
    "ps1": System("PlayStation", ("psx", "ps1", "playstation"), (), (*_DISC, "pbp", "ccd", "ecm"), ("duckstation",), ("swanstation", "mednafen_psx_hw", "mednafen_psx", "pcsx_rearmed"), "Sony - PlayStation"),
    "ps2": System("PlayStation 2", ("ps2", "playstation2"), (), (*_DISC, "cso", "zso", "gz"), ("pcsx2",), ("pcsx2",), "Sony - PlayStation 2"),
    "ps3": System("PlayStation 3", ("ps3", "playstation3"), (), ("iso",), ("rpcs3",), (), "Sony - PlayStation 3"),
    "ps4": System("PlayStation 4", ("ps4", "playstation4"), (), (), ("shadps4",)),
    "psp": System("PSP", ("psp",), (), ("iso", "cso", "chd", "pbp"), ("ppsspp",), ("ppsspp",), "Sony - PlayStation Portable"),
    "gc": System("GameCube", ("gc", "ngc", "gamecube"), ("gcm", "gcz", "rvz"), ("iso", "ciso", "m3u", "wia"), ("dolphin",), ("dolphin",), "Nintendo - GameCube"),
    "wii": System("Wii", ("wii",), ("wbfs",), ("iso", "rvz", "ciso", "m3u", "wia", "wad"), ("dolphin",), ("dolphin",), "Nintendo - Wii"),
    "wiiu": System("Wii U", ("wiiu",), ("wua", "wux", "wud", "wuhb"), ("rpx",), ("cemu",), (), "Nintendo - Wii U"),
    "switch": System("Switch", ("switch", "nx"), ("nsp", "xci", "nsz", "xcz"), ("nro",), _SWITCH),
    "3ds": System("Nintendo 3DS", ("n3ds", "3ds"), ("3ds", "cci", "cxi", "zcci"), ("app", "3dsx"), ("azahar", "lime3ds", "citra"), ("azahar", "citra"), "Nintendo - Nintendo 3DS"),
    "ds": System("Nintendo DS", ("nds", "ds"), ("nds",), _ZIP, ("melonds", "desmume"), ("melondsds", "melonds", "desmume"), "Nintendo - Nintendo DS"),
    "gba": System("Game Boy Advance", ("gba",), ("gba",), _ZIP, ("mgba",), ("mgba", "vba_next"), "Nintendo - Game Boy Advance"),
    "gbc": System("Game Boy Color", ("gbc",), ("gbc",), ("gb", *_ZIP), ("mgba", "sameboy"), ("gambatte", "sameboy", "mgba"), "Nintendo - Game Boy Color"),
    "gb": System("Game Boy", ("gb",), ("gb",), _ZIP, ("mgba", "sameboy"), ("gambatte", "sameboy", "mgba"), "Nintendo - Game Boy"),
    "nes": System("NES", ("nes", "famicom", "fds"), ("nes", "fds", "unf", "unif"), _ZIP, ("mesen", "nestopia"), ("mesen", "nestopia", "fceumm"), "Nintendo - Nintendo Entertainment System"),
    "snes": System("Super Nintendo", ("snes", "sfc", "snesna"), ("sfc", "smc"), ("fig", "swc", *_ZIP), ("snes9x", "bsnes", "mesen"), ("snes9x", "bsnes"), "Nintendo - Super Nintendo Entertainment System"),
    "n64": System("Nintendo 64", ("n64",), ("z64", "n64", "v64"), _ZIP, ("rmg", "simple64"), ("mupen64plus_next", "parallel_n64"), "Nintendo - Nintendo 64"),
    "virtualboy": System("Virtual Boy", ("virtualboy", "vb"), ("vb",), _ZIP, (), ("mednafen_vb",), "Nintendo - Virtual Boy"),
    "megadrive": System("Mega Drive", ("megadrive", "genesis", "md"), (), ("md", "gen", "smd", "bin", *_ZIP), ("blastem",), ("genesis_plus_gx", "picodrive"), "Sega - Mega Drive - Genesis"),
    "segacd": System("Mega CD", ("segacd", "megacd"), (), _DISC, ("blastem",), ("genesis_plus_gx", "picodrive"), "Sega - Mega-CD - Sega CD"),
    "sega32x": System("32X", ("sega32x", "32x"), ("32x",), ("bin", "md", *_ZIP), (), ("picodrive",), "Sega - 32X"),
    "mastersystem": System("Master System", ("mastersystem", "sms"), ("sms",), _ZIP, ("mesen",), ("genesis_plus_gx", "smsplus", "picodrive"), "Sega - Master System - Mark III"),
    "gamegear": System("Game Gear", ("gamegear", "gg"), ("gg",), _ZIP, ("mesen",), ("genesis_plus_gx", "smsplus"), "Sega - Game Gear"),
    "saturn": System("Saturn", ("saturn", "saturnjp"), (), (*_DISC, "ccd"), ("ymir",), ("mednafen_saturn", "kronos", "yabasanshiro"), "Sega - Saturn"),
    "dreamcast": System("Dreamcast", ("dreamcast", "dc"), ("gdi", "cdi"), _DISC, ("flycast",), ("flycast",), "Sega - Dreamcast"),
    "pcengine": System("PC Engine", ("pcengine", "tg16", "pcenginecd", "tg-cd", "tgcd"), ("pce", "sgx"), ("cue", "chd", *_ZIP), ("mesen",), ("mednafen_pce", "mednafen_pce_fast"), "NEC - PC Engine - TurboGrafx 16"),
    "neogeo": System("Neo Geo", ("neogeo",), ("neo",), _ZIP, (), ("fbneo", "geolith"), "SNK - Neo Geo"),
    "ngp": System("Neo Geo Pocket", ("ngp", "ngpc"), ("ngp", "ngc"), _ZIP, (), ("mednafen_ngp", "race"), "SNK - Neo Geo Pocket Color"),
    "wonderswan": System("WonderSwan", ("wonderswan", "wonderswancolor", "wswan", "wswanc"), ("ws", "wsc"), _ZIP, ("mesen",), ("mednafen_wswan",), "Bandai - WonderSwan Color"),
    "atari2600": System("Atari 2600", ("atari2600",), ("a26",), ("bin", *_ZIP), (), ("stella", "stella2014"), "Atari - 2600"),
    "atari7800": System("Atari 7800", ("atari7800",), ("a78",), ("bin", *_ZIP), (), ("prosystem",), "Atari - 7800"),
    "lynx": System("Atari Lynx", ("atarilynx", "lynx"), ("lnx",), _ZIP, (), ("mednafen_lynx", "handy"), "Atari - Lynx"),
    "3do": System("3DO", ("3do",), (), _DISC, (), ("opera",), "The 3DO Company - 3DO"),
    "arcade": System("Arcade", ("arcade", "mame", "fbneo", "fba", "cps1", "cps2", "cps3", "naomi"), (), _ZIP, ("mame",), ("fbneo", "mame", "mame2003_plus"), "MAME"),
    "xbox": System("Xbox", ("xbox",), ("xiso",), ("iso",), ("xemu",), (), "Microsoft - Xbox"),
}

FOLDERS = {folder: key for key, system in SYSTEMS.items() for folder in system.folders}
_OWN = {ext: key for key, system in SYSTEMS.items() for ext in system.own}
# The ones no other kind of file uses. A .3ds is also a 3D model and a .vb a program's source.
CLEAR = {"nsp", "xci", "nsz", "xcz", "cci", "cxi", "gba", "gbc", "gb", "nes", "sfc", "smc", "z64", "n64", "v64", "nds", "wbfs", "rvz", "gcm", "wua", "gdi"}


def system_of(name: str, folders: list[str]) -> str:
    """The system of a file, by the nearest folder that names one and then by its type.

    The folder first: a .chd is of six systems and a .zip of twenty. Nothing when neither
    says: a guess would open a disc in the wrong emulator.
    """
    ext = name.rsplit(".", 1)[-1].lower()
    for folder in reversed(folders):
        key = FOLDERS.get(re.sub(r"[^a-z0-9-]", "", folder.lower()))
        if key:
            system = SYSTEMS[key]
            if ext in system.own or ext in system.shared:
                return key
            return _OWN.get(ext, "")
    return _OWN.get(ext, "")


# ── What is installed ───────────────────────────────────────────────────────

_found: dict[str, apps.Program | None] = {}


def program(key: str) -> apps.Program | None:
    """Looked up once: the same few are asked about for every game."""
    if key not in _found:
        emulator = EMULATORS.get(key)
        _found[key] = apps.find(list(emulator.names), list(emulator.flatpaks), list(emulator.appimages)) if emulator else None
    return _found[key]


def forget() -> None:
    _found.clear()
    apps.forget()


def known(file: str) -> str:
    """Which emulator a file is, by its name: what somebody points at is opened as that one is."""
    return next((k for k, e in EMULATORS.items() if apps.is_called(file, list(e.names), list(e.appimages))), "")


def asleep(system: str) -> list[str]:
    """The files of its emulators that are here and are not allowed to run."""
    return [f for key in SYSTEMS[system].emulators for f in apps.files_of(list(EMULATORS[key].names), list(EMULATORS[key].appimages)) if EMULATORS[key].appimages and not os.access(f, os.X_OK)]


def _core_dirs() -> list[Path]:
    home = paths.home()
    dirs = []
    for config in (paths.config_home() / "retroarch", paths.flatpak_app("org.libretro.RetroArch") / "config/retroarch"):
        # Where this RetroArch was told to keep them, which is not always the usual place.
        try:
            m = re.search(r'(?m)^libretro_directory\s*=\s*"([^"]+)"', (config / "retroarch.cfg").read_text(encoding="utf-8", errors="replace"))
            if m and not m.group(1).startswith(("/app/", "/var/config/")):
                dirs.append(Path(os.path.expanduser(m.group(1))))
        except OSError:
            pass
        dirs.append(config / "cores")
    dirs += [home / "snap/retroarch/current/.config/retroarch/cores", *sorted((home / "Applications").glob("RetroArch*.home/.config/retroarch/cores"))]
    dirs += [Path(p) for p in ("/usr/lib/libretro", "/usr/lib64/libretro", "/usr/lib/x86_64-linux-gnu/libretro", "/usr/lib/aarch64-linux-gnu/libretro",
                               "/run/current-system/sw/lib/retroarch/cores")]
    return [*dirs, home / ".nix-profile/lib/retroarch/cores"]


def core(system: str, wanted: str = "") -> str:
    """The RetroArch core for a system. Without one RetroArch opens its menu, and not the game."""
    dirs = [d for d in _core_dirs() if d.is_dir()]
    for name in dict.fromkeys(([wanted] if wanted else []) + list(SYSTEMS[system].cores if system in SYSTEMS else ())):
        for folder in dirs:
            path = folder / f"{name}_libretro.so"
            if path.is_file():
                return str(path)
    return ""


def choices(system: str) -> list[dict]:
    """Every emulator here that runs this system, the one that will be used first."""
    out = []
    if system in SYSTEMS:
        for key in SYSTEMS[system].emulators:
            if program(key):
                out.append({"key": key, "label": EMULATORS[key].label, "core": ""})
        found = core(system) if program("retroarch") else ""
        if found:
            out.append({"key": "retroarch", "label": EMULATORS["retroarch"].label, "core": re.sub(r"_libretro\.so$", "", os.path.basename(found))})
    return out


def choose(system: str, wanted: str = "") -> dict | None:
    """`wanted` is what somebody chose: an emulator's name, "retroarch:core", or a program of their own."""
    key, _, named = wanted.partition(":") if not os.path.isabs(wanted) else (wanted, "", "")
    if key == "retroarch" and program("retroarch"):
        found = core(system, named)
        if found:
            return {"key": key, "label": "RetroArch", "core": re.sub(r"_libretro\.so$", "", os.path.basename(found))}
    elif key in EMULATORS and program(key):
        return {"key": key, "label": EMULATORS[key].label, "core": ""}
    elif key and key not in EMULATORS:
        own = apps.at_path(wanted)
        if own:
            return {"key": wanted, "label": EMULATORS[known(wanted)].label if known(wanted) else own.label, "core": ""}
    return next(iter(choices(system)), None)


def command(system: str, file: str, wanted: str = "") -> list[str]:
    picked = choose(system, wanted)
    if not picked:
        return []
    folder = os.path.dirname(file)
    key = picked["key"]
    if key not in EMULATORS:
        kind = EMULATORS.get(known(key))
        return apps.at_path(key).command([*(kind.args if kind and known(key) != "retroarch" else ()), file], [folder])
    args = list(EMULATORS[key].args)
    if key == "retroarch":
        args += ["-L", core(system, picked["core"])]
    if key == "mame":
        # MAME takes the name of the set, and where to look for it.
        return program(key).command(["-rompath", folder, os.path.splitext(os.path.basename(file))[0]], [folder])
    return program(key).command([*args, file], [folder])


def status() -> list[dict]:
    """For a page of emulators: each system, and what runs it here."""
    return [{"system": key, "label": s.label, "choices": choices(key), "knows": [EMULATORS[e].label for e in s.emulators] + (["RetroArch"] if s.cores else [])}
            for key, s in SYSTEMS.items()]


def entry_names() -> set[str]:
    """Their names in the menus, for who lists the games of the menus."""
    return {n.lower() for e in EMULATORS.values() for n in (*e.names, *e.flatpaks)}
