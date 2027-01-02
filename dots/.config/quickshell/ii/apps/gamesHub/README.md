# Gaming mode

The library of games in place of the desktop. It is a process of its own: `scripts/gameMode/swap.sh` ends the full shell and starts `shell.qml` from here, and the other way round when leaving. Super + Shift + G, the button in the game overlay's bar, or `qs -c ii ipc call gamesHub toggle` enter it.

## Small on purpose

This folder is a root of its own, as `apps/settingsApp` is: `qs.` is only what is here, and the one link is to `scripts`. Do not add `Config`, `Appearance` or the shared widgets. QML loads the code of every singleton that an import could reach, used or not, so a single link would bring back most of what was taken out. `scripts/tests/test_gaming_mode_contract.py` checks it.

What is drawn is only in memory while it can be seen. It goes as soon as a game covers the hub, and half a minute after any other window does. Lists and covers out of sight are not kept, and art is read at the size it is shown.

## What is where

| Folder | What |
| --- | --- |
| `services/` | The library, the game that is open, settings, where the person is, colours and texts. No interface |
| `ui/` | `HubSurface` is the window, `Hub` chooses the page and hands out the commands, `HubHome` and `HubLibrary` are the pages, `HubStatus` is a game that opens, runs or failed, `HubSheet` is the sheet on the right, `HubBar` is the bar |
| `ui/translations/` | One file for each language. English is in the code |
| `../../scripts/games/` | Reading the launchers and opening the games: see its README |

## Commands

Everything can be reached with the keyboard alone and with a controller alone, and it has to stay so: what can be clicked also needs a command that gets to it. Keys and buttons become the same names, and each page knows what they mean for it. There is no Qt focus between the items.

| Command | Keyboard | Xbox | PlayStation | Nintendo |
| --- | --- | --- | --- | --- |
| move | WASD or arrows | cross, left stick | the same | the same |
| `accept` | Enter, Space | A | ✕ | A |
| `back` | Escape, Backspace | B | ○ | B |
| `favorite` | F | X | □ | Y |
| `search` | / or Ctrl + F | Y | △ | X |
| `menu`, the game's options | M, Menu, F10 | Menu | Options | + |
| `tabPrevious`, `tabNext`, home and library | Q and E, Tab, Ctrl + arrows | LB and RB | L1 and R1 | L and R |
| `previous`, `next`, a page of covers or a filter | Page Up and Down | LT and RT | L2 and R2 | ZL and ZR |
| `undo` | Ctrl + Z | View | Create | − |
| `home`, from a game to the hub and back | | middle button | the same | the same |

Letters move and do things, so a search is opened first. Inside it every letter is written, and Enter goes to the results, where they move again. With a controller the letters are on the screen.

Above the navigation there is the bar, with the workspaces and the volume. In a sheet, left and right change the value of a row.

`scripts/games/gamepad.py` reads the controllers, from `/dev/input`, and only while the hub is in front. With a game in front the kernel passes on nothing but the middle button. To try the commands without a controller:

```
qs -p ~/.config/quickshell/ii/apps/gamesHub/shell.qml ipc call gamesHub command down
```
