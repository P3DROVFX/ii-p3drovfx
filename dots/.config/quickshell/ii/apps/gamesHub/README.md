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

Keys become names, and each page knows what they mean for it: `up`, `down`, `left`, `right`, `accept`, `back`, `menu`, `previous`, `next`, `undo`. There is no Qt focus between the items, so a controller only has to send the same names:

```
qs -p ~/.config/quickshell/ii/apps/gamesHub/shell.qml ipc call gamesHub command down
```

| Key | What |
| --- | --- |
| Arrows, Enter, Escape | move, open, go back |
| Menu or F10 | the game's options |
| Any letter | search |
| Ctrl + Left and Right, Page Up and Down | the other page, or the next filter |
| Ctrl + Z | undo hiding a game |
