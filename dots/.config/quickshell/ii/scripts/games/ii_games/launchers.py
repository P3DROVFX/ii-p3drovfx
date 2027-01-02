"""The programs that games come from, to open them by themselves: launchers, emulators and the like."""

import os
import re
import shutil
import subprocess

from . import apps, emulators, model, paths, shops
from .emulators import Emulator as Client

# The ones that are not read, or that other files here find in their own way, are here too:
# this is only for opening them.
CLIENTS: dict[str, Client] = {
    "steam": Client("Steam", ("steam", "steam-runtime", "steam-native"), ("com.valvesoftware.Steam",)),
    "heroic": Client("Heroic", ("heroic", "heroic-games-launcher", "heroic-games-launcher-bin"), ("com.heroicgameslauncher.hgl",), ("Heroic*.AppImage", "heroic*.AppImage")),
    "lutris": Client("Lutris", ("lutris",), ("net.lutris.Lutris",)),
    "bottles": Client("Bottles", ("bottles",), (shops.BOTTLES,)),
    "itch": Client("itch", ("itch",), (shops.ITCH,)),
    "prismlauncher": Client("Prism Launcher", ("prismlauncher",), ("org.prismlauncher.PrismLauncher",), ("PrismLauncher*.AppImage",)),
    "multimc": Client("MultiMC", ("multimc",)),
    "minecraft-launcher": Client("Minecraft", ("minecraft-launcher",), ("com.mojang.Minecraft",)),
    "omikuji": Client("Omikuji", ("omikuji",)),
    "rare": Client("Rare", ("rare",), ("io.github.dummerle.rare",), ("Rare*.AppImage",)),
    "minigalaxy": Client("Minigalaxy", ("minigalaxy",), ("io.github.sharkwouter.Minigalaxy",)),
    "faugus": Client("Faugus Launcher", ("faugus-launcher",), ("io.github.Faugus.faugus-launcher",)),
    "cartridges": Client("Cartridges", ("cartridges",), ("page.kramo.Cartridges",)),
    "es-de": Client("ES-DE", ("es-de", "emulationstation"), (), ("ES-DE*.AppImage", "EmulationStation*.AppImage")),
    "retrodeck": Client("RetroDECK", ("retrodeck",), ("net.retrodeck.retrodeck",)),
    "moonlight": Client("Moonlight", ("moonlight", "moonlight-qt"), ("com.moonlight_stream.Moonlight",), ("Moonlight*.AppImage",)),
    "chiaki": Client("chiaki-ng", ("chiaki",), ("io.github.streetpea.Chiaki4deck",), ("chiaki-ng*.AppImage",)),
    "sober": Client("Sober", ("sober",), ("org.vinegarhq.Sober",)),
}
# Where a launcher's games are, when it is not by its own name.
_SOURCE = {"prismlauncher": "minecraft", "multimc": "minecraft"}


def program(key: str) -> apps.Program | None:
    if key in emulators.EMULATORS:
        return emulators.program(key)
    client = CLIENTS.get(key)
    if not client:
        return None
    return apps.find(list(client.names), list(client.flatpaks), list(client.appimages)) or (shops.itch_own() if key == "itch" else None)


def label(key: str) -> str:
    return (CLIENTS.get(key) or emulators.EMULATORS[key]).label


def _icon(client: Client, found: apps.Program, entries: list[apps.Entry]) -> str:
    """The one it has in the menus, by who it is there: its Flatpak, its command or its own name."""
    names = {n.lower() for n in (*client.names, *client.flatpaks)}
    own = [e for e in entries if e.stem.lower() in names]
    # An entry of a game is also "steam", with the game after it, and has the game's icon.
    for entry in entries:
        runs = [a for a in entry.argv if a != "env" and not re.match(r"^\w+=", a)]
        if runs and not any(not a.startswith("-") for a in runs[1:]) and (os.path.basename(runs[0]).lower() in names or runs[0] == found.argv[0] and not found.flatpak):
            own.append(entry)
    return next((e.icon for e in own if e.icon), found.flatpak or client.names[0])


def scan(games: list[dict]) -> list[dict]:
    """A row for each one that is here, as a list draws a game. The launchers first, then the emulators."""
    entries, out = apps.desktop_entries(), []
    for key, client in {**CLIENTS, **emulators.EMULATORS}.items():
        found = program(key)
        if not found:
            continue
        emulator = key in emulators.EMULATORS
        if emulator:
            mine = [g for g in games if g["source"] == "emu" and g["runner"] == client.label]
        else:
            source = _SOURCE.get(key, key)
            mine = [g for g in games if g["source"] == source and g["state"] != model.AVAILABLE and (source != "minecraft" or g["launch"]["program"] == key)]
        out.append({"id": f"launcher:{key}", "title": client.label, "source": "launcher", "state": "launcher", "icon": _icon(client, found, entries),
                    "platform": "Emulator" if emulator else "", "count": len(mine)})
    return out


def command(key: str, page: str = "") -> list[str]:
    """`page` is "downloads" or "store/NUMBER", which only Steam has a link for. The others open where they were."""
    found = program(key)
    if page.startswith("store/"):
        number = page.removeprefix("store/")
        return found.command([f"steam://store/{number}"]) if found else ["xdg-open", f"https://store.steampowered.com/app/{number}/"] if shutil.which("xdg-open") else []
    if key == "steam":
        # Without the link, one that was opened with no window says nothing.
        url = f"steam://open/{page or 'main'}"
        return found.command([url]) if found else ["xdg-open", url] if shutil.which("xdg-open") else []
    return found.command([]) if found else []


def open_it(key: str, page: str = "") -> dict:
    if key not in CLIENTS and key not in emulators.EMULATORS:
        return {"ok": False, "code": "notFound", "error": f"{key} is not a launcher known here"}
    argv = command(key, page)
    if not argv:
        return {"ok": False, "code": "noLauncher", "error": f"{label(key)} is not installed"}
    subprocess.Popen(argv, env=apps.game_env(), cwd=str(paths.home()), stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    return {"ok": True, "id": key, "cmd": argv}
