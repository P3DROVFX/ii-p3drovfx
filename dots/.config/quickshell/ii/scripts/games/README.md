# Games

The library of games of the gaming mode (`apps/gamesHub`): finding them, opening them, and knowing when they end. It needs only Python, and works from a terminal without the shell.

```
python3 games.py doctor          what was looked for, what was found and what went wrong
python3 games.py scan            reads every launcher and folder again
python3 games.py list            the library
python3 games.py explain ID      the command, folder and environment launch would use
python3 games.py launch ID       opens the game and follows it
python3 games.py install ID      opens the launcher that installs a game of the account
python3 games.py downloads       how the downloads of Steam and Heroic go, until they end
python3 games.py about ID        what the shops say of a game
python3 games.py video ID        the beginning of its trailer, without sound, for behind the hub
python3 games.py programs switch what can be chosen to open the games of a system
python3 games.py open steam      opens a launcher or an emulator by itself
python3 games.py --help          the rest
```

When a game does not open, `explain` shows what would run and `status` shows the error with the path of its log.

## What is read

| Source | From |
| --- | --- |
| Steam | `libraryfolders.vdf`, `appmanifest_*.acf`, `localconfig.vdf`, `shortcuts.vdf`, native and Flatpak apart. What is on the account and not installed, from `packageinfo.vdf` and `appinfo` |
| Heroic | Epic, GOG, Amazon and added games, installed or only in the account |
| Lutris | `pga.db`, read only, with the games of the accounts that were connected in it |
| Bottles, itch, Prism Launcher, MultiMC, Omikuji | their own files |
| Desktop entries | the ones in the Game category that are not a launcher |
| Emulators | folders of ROMs, by the names ES-DE, RetroDECK, EmuDeck and Batocera use |
| Added by hand | `games.py add` |

A game that two sources have is one game, and the one that can open it wins. A drive that is not connected leaves its games in the library as `offline`.

## The account of Steam

`ii_games/owned.py` reads the files where the client keeps what the account has and what each thing is called. No key, password or session is asked for or read. Steam changes the form of these files now and then: the ones known are the ones of 2022 to 2024 (one `appinfo.vdf`) and the one of December 2026 (256 files, each with its own index and names, as [SteamAppInfo](https://github.com/xPaw/SteamAppInfo) describes them). Where an index begins is checked by the SHA-1 of the first thing in it, and without an index the things are read one after the other. With a form it does not know, the numbers come from what the client has seen (its pictures and the options of each game) and the names from Steam's shop, if downloading art is allowed.

`note` in the source is why there is nothing to install: `noAccount`, `unread` or `allHere`. `doctor` prints the size and the first bytes of each file and how many things came out of it. It prints no e-mail, no name of the account and no token, and `~` in place of the home, so that it can be copied and sent.

## Where emulators are looked for

In this order: a command (also in the folders of the home that a session may not have in its `PATH`), a Flatpak, an entry of the menus that opens the program and not a game, and an AppImage anywhere in the home, three folders deep, in `/opt` and in other drives. What says that a file is an emulator is the beginning of its name, whatever version or machine comes after it. The newest one wins. One that is not allowed to run is not used, and launching says so (`asleep`).

The folders of games that were added in Eden, Citron, yuzu, Azahar, Citra or Ryujinx are read from their own settings, whatever they are called.

## Downloads

`ii_games/transfers.py` reads them from the disk. `BytesDownloaded` in Steam's manifest does not move until the end, so what counts is the space that `steamapps/downloading/ID` takes, over `BytesToStage`. Of Heroic, its queue and its log. Steam writes the same when a download is paused and when it waits for another.

## The page of a game

`ii_games/about.py` asks Steam's shop and public API, with no key: texts, pictures, trailers, reviews, news and how many are playing. A game of another launcher is looked for there by its name, a game of a Nintendo console in Nintendo's European store, and of the rest there is what the launcher wrote. It is asked when the page is opened, and kept for three days, of the last forty games. The achievements that the person has are the ones the client wrote on the disk.

## How a game is opened

Steam, Heroic, Lutris and the other launchers open their own games. One that is closed is opened together with the game, without its window where it allows that. Emulators and games added by hand are run directly, each emulator with its flags for full screen and for closing with the game.

`ii_games/watch.py` follows the game in a process of its own, so that it goes on when the shell restarts. It sleeps until the kernel says something changed, and writes `sessions.json`, which `apps/gamesHub/services/GameSession.qml` reads.

`gamepad.py` is apart from the rest: it reads the controllers for the interface. See `apps/gamesHub/README.md`.

## Covers and banners

`ii_games/art.py` uses what the launcher already has on the disk. What is missing is asked online, once for each game, in the background:

| Game | Where |
| --- | --- |
| Of Steam | Steam's own images, and a screenshot when there is no banner |
| With another launcher, or added by hand | Steam and GOG, by the name |
| ROM of a Nintendo console | Nintendo's European store by the name, then the box art of libretro |
| Other ROMs | the box art and a screen of libretro, then Steam and GOG |

Only the name of the game, its console or its Steam number are sent. Tags of region, translation and version in the name of a ROM are taken out first, and a result whose name is not the same is not used. "Not found" is kept, so that it is not asked again; `SEARCH` in `art.py` goes up when the search changes, and then it is. Programs of the Game category are not searched, since they are often not games.

## Files

| Path | What |
| --- | --- |
| `~/.config/illogical-impulse/gaming-mode.json` | settings: `romFolders`, `emulators`, `sourcesOff`, `gamemode`, `mangohud` and the ones of the interface |
| `~/.local/state/quickshell/user/games/` | favorites, hidden games, games added by hand and the hours played |
| `~/.cache/quickshell/games/` | `index.json` for the lists, `library.json` with everything, covers and logs. Can be deleted |
| `$XDG_RUNTIME_DIR/ii-games/sessions.json` | the games that are open |

## Adding a source

A source is a module in `ii_games/` with a function that returns `found`, `games` (made by `model.game()`) and `away` (folders of drives that are not connected), added to `readers` in `library.scan()`. How its games open goes in `launch.py`. Errors inside it are kept for `doctor` and do not stop the others. An emulator is one line in `EMULATORS`, and a system one in `SYSTEMS`, both in `emulators.py`.

Tests: `python3 ../tests/test_games_library.py`.
