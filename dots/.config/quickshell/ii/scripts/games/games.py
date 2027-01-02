#!/usr/bin/env python3
"""The games of this machine, for the gaming mode and for a terminal. Answers in JSON.

    scan                    reads every launcher and folder again
    list                    the library, as lists need it
    show ID                 all that is known of one game
    about ID [--language L] what the shops say of it: texts, pictures, trailers, reviews and news
    picture ID N            one of those pictures, in the size of the screen
    video ID                the beginning of its trailer in Steam's shop, for behind the hub
    launch ID               opens a game and follows it until it ends
    install ID              opens the launcher that installs a game of the account
    open LAUNCHER [PAGE]    opens a launcher or an emulator by itself: steam, heroic, retroarch…
    downloads [--wait S]    what the launchers are downloading, a line each time it changes, until nothing is
    explain ID              what launch would run, without running it
    status                  the games that are open, and the last one that closed
    stop|kill|pause|resume [ID]
    set ID KEY=VALUE ...    fav, hidden, title, options, emulator, gamemode, mangohud
    add FILE [--title T] [--options O] [--prefix P]
    remove ID               one that was added by hand
    art [ID ...]            downloads the covers and banners that are missing
    emulators               each system, and what runs it here
    programs SYSTEM [DIR]   what can be chosen to run a system: emulators, AppImages, or what is in a folder
    use SYSTEM FILE         checks a program somebody chose, and lets it run
    doctor                  for people: where games were looked for and what went wrong
"""

import argparse
import json
import os
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from ii_games import about, apps, art, emulators, launch, launchers, library, owned, paths, programs, steam, transfers, videos  # noqa: E402

KEYS = {"fav": bool, "hidden": bool, "title": str, "options": str, "emulator": str, "gamemode": bool, "mangohud": bool}


def say(value) -> None:
    print(json.dumps(value, ensure_ascii=False), flush=True)


def _setting(text: str) -> tuple[str, object]:
    key, equals, value = text.partition("=")
    if not equals or key not in KEYS:
        raise argparse.ArgumentTypeError(f"{text!r}: one of {', '.join(KEYS)} and its value, as fav=true")
    if KEYS[key] is not bool:
        return key, value
    if value not in ("true", "false", ""):
        raise argparse.ArgumentTypeError(f"{key} is true, false or nothing")
    # "gamemode=false" is a decision, and "gamemode=" goes back to the general one.
    return key, {"true": "on" if key in ("gamemode", "mangohud") else True, "false": "off" if key in ("gamemode", "mangohud") else False, "": None}[value]


def _page(text: str) -> str:
    if text not in ("", "downloads") and not re.fullmatch(r"store/\d+", text):
        raise argparse.ArgumentTypeError("the page is downloads or store/NUMBER")
    return text


def _summary(read: dict) -> dict:
    states: dict[str, int] = {}
    for g in read["games"].values():
        states[g["state"]] = states.get(g["state"], 0) + 1
    return {"ok": True, "games": len(read["games"]), "states": states, "sources": read["sources"]}


def _short(path) -> str:
    """From ~, since the home has the person's name."""
    return re.sub(rf"^{re.escape(str(paths.home()))}(?=/|$)", "~", str(path))


def doctor() -> None:
    read = library.scan()
    print(f"{len(read['games'])} games\n")
    for name, source in read["sources"].items():
        print(f"{name:10} {'found' if source['found'] else 'not here':9} {source['games']:5} games {source['ms']:6} ms")
        for path in source["away"]:
            print(f"{'':10} not connected: {_short(path)}")
        for error in source["errors"]:
            print(f"{'':10} error: {error}")
    for one in steam.installs():
        # Without who the account is of: this is made to be copied and sent.
        print(f"\nthe Steam account, in {_short(one.root)}")
        for line in owned.explain(one.root):
            print(f"  {line}")
    status = emulators.status()
    runners = [s for s in status if s["choices"]]
    print("\nemulators")
    for system in runners:
        print(f"  {system['label']:24} {', '.join(c['label'] + (' ' + c['core'] if c['core'] else '') for c in system['choices'])}")
    lost = sorted({g["platform"] for g in read["games"].values() if g["source"] == "emu" and not g["runner"]})
    if lost:
        print(f"\ngames with no emulator: {', '.join(lost)}")
    print("\nwhere each emulator is")
    for key, emulator in emulators.EMULATORS.items():
        found = emulators.program(key)
        if found:
            print(f"  {emulator.label:24} {' '.join(_short(a) for a in found.argv)}")
    files = [f for f in apps.loose_files() if f.lower().endswith(".appimage")]
    print(f"\n{len(files)} AppImages")
    for file in files[:60]:
        kind = emulators.known(file)
        print(f"  {_short(file)}{'  (' + emulators.EMULATORS[kind].label + ')' if kind else ''}{'' if os.access(file, os.X_OK) else '  not allowed to run'}")
    print(f"\nsettings  {_short(paths.settings_file())}\nlibrary   {_short(library.library_file())}\ndecisions {_short(library.store_file())}")


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True, metavar="COMMAND")
    for name in ("scan", "list", "status", "emulators", "doctor"):
        commands.add_parser(name)
    for name in ("show", "launch", "install", "explain", "remove", "video"):
        commands.add_parser(name).add_argument("id")
    one = commands.add_parser("open")
    one.add_argument("id")
    one.add_argument("page", nargs="?", default="", type=_page)
    one = commands.add_parser("about")
    one.add_argument("id")
    one.add_argument("--language", default="en")
    one = commands.add_parser("picture")
    one.add_argument("id")
    one.add_argument("index", type=int)
    commands.add_parser("downloads").add_argument("--wait", type=float, default=0.0)
    for name in ("stop", "kill", "pause", "resume"):
        commands.add_parser(name).add_argument("id", nargs="?", default="")
    one = commands.add_parser("set")
    one.add_argument("id")
    one.add_argument("values", nargs="+", type=_setting, metavar="KEY=VALUE")
    one = commands.add_parser("add")
    one.add_argument("file")
    for option in ("--title", "--options", "--prefix"):
        one.add_argument(option, default="")
    one = commands.add_parser("programs")
    one.add_argument("system", choices=list(emulators.SYSTEMS))
    one.add_argument("folder", nargs="?", default="")
    one = commands.add_parser("use")
    one.add_argument("system", choices=list(emulators.SYSTEMS))
    one.add_argument("file")
    commands.add_parser("art").add_argument("ids", nargs="*")
    args = parser.parse_args(argv)

    out: dict = {"ok": True}
    if args.command == "doctor":
        doctor()
        return 0
    if args.command == "scan":
        out = _summary(library.scan())
    elif args.command == "list":
        library.load()
        out = paths.read_json(library.index_file(), {"games": []})
    elif args.command == "show":
        found = library.details(args.id)
        out = {"ok": True, "game": found} if found else {"ok": False, "code": "notFound", "error": f"{args.id} is not in the library"}
    elif args.command == "launch":
        out = launch.launch(args.id)
    elif args.command == "install":
        out = launch.install(args.id)
    elif args.command == "open":
        out = launchers.open_it(args.id.removeprefix("launcher:"), args.page)
    elif args.command == "about":
        out = about.show(args.id, args.language, say)
    elif args.command == "picture":
        out = about.picture(args.id, args.index)
    elif args.command == "video":
        out = videos.get(args.id)
    elif args.command == "downloads":
        out = transfers.follow(say, args.wait)
    elif args.command == "explain":
        out = launch.explain(args.id)
    elif args.command == "status":
        out["sessions"] = launch.sessions()
    elif args.command in ("stop", "kill", "pause", "resume"):
        out = launch.tell(args.command, args.id)
    elif args.command == "set":
        out["game"] = library.change(args.id, **dict(args.values))
    elif args.command == "add":
        try:
            out["game"] = library.add(args.file, args.title, args.options, args.prefix)
        except FileNotFoundError as exc:
            out = {"ok": False, "code": "missing", "error": str(exc)}
    elif args.command == "remove":
        if not library.remove(args.id):
            out = {"ok": False, "code": "notCustom", "error": "Only games that were added by hand can be removed. Others can be hidden"}
    elif args.command == "art":
        out = art.run(args.ids, say)
    elif args.command == "emulators":
        out["systems"] = emulators.status()
    elif args.command == "programs":
        out = programs.show(args.system, args.folder)
    elif args.command == "use":
        out = programs.use(args.system, args.file)
    say(out)
    return 0 if out.get("ok", True) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
