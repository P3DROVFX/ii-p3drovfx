# Gaming mode

The library of games in place of the desktop. It is a process of its own: `scripts/gameMode/swap.sh` ends the full shell and starts `shell.qml` from here, and the other way round when leaving. Super + Shift + G, the button in the game overlay's bar, or `qs -c ii ipc call gamesHub toggle` enter it.

## Small on purpose

This folder is a root of its own, as `apps/settingsApp` is: `qs.` is only what is here. QML loads the code of every singleton that an import could reach, used or not, so importing the shell's own folders would bring back most of what was taken out.

The pieces of the shell are used one by one. `modules/common/widgets/` has a link to the file of each one that the hub needs (switch, button, icon, text, keyboard key), and `modules/common/Appearance.qml` is a small one of its own, with only the names that those files ask for: its colours come from `HubTheme`, and its motion has the values of the shell's. To use one more, link its file, and add what it asks for to that `Appearance`. Do not link the shell's `Appearance`, `Config` or a whole folder. `scripts/tests/test_gaming_mode_contract.py` checks all of it, the values of the motion too.

They are not free: `RippleButton` and `StyledSwitch` bring Qt Quick Controls, and the hub took about 15 MB more with them than with plain rectangles.

The hub is only on the workspaces that are empty. On the ones with windows there is the wallpaper of the shell, still and by itself: some windows are transparent and others float, and the hub would be seen through them.

What is drawn is only in memory while it can be seen. It goes as soon as a game covers the hub, and half a minute after any other window does. Lists and covers out of sight are not kept, and art is read at the size it is shown.

## What is where

| Folder | What |
| --- | --- |
| `services/` | The library, the programs, the game that is open, settings, where the person is, sounds, colours and texts. No interface |
| `ui/` | `HubSurface` is the window, `Hub` chooses the page and hands out the commands, `HubHome`, `HubLibrary` and `HubProgramsPage` are the pages, `HubDetails` is the page of one game, `HubStatus` is a game that opens, runs or failed, `HubSheet` is the sheet on the right, `HubBar` is the bar, `TrayWindow` and `TrayMenu` are the menus of the tray, `MenuWindow` and `GameMenu` are the menu over the game |
| `modules/` | The pieces of the shell, by link, and the `Appearance` they ask for |
| `sounds/` | The sounds, and `make.py`, which makes them |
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
| `details`, the page of a game | I | right stick, pressed | R3 | the same |
| `tabPrevious`, `tabNext`, home, library and programs | Q and E, Tab, Ctrl + arrows | LB and RB | L1 and R1 | L and R |
| `previous`, `next`, a page of covers or a filter | Page Up and Down | LT and RT | L2 and R2 | ZL and ZR |
| `undo` | Ctrl + Z | View | Create | − |
| `home`, the menu over a game, and from the hub back to the game | Super + G | middle button | the same | the same |

Letters move and do things, so a search is opened first. Inside it every letter is written, and Enter goes to the results, where they move again. With a controller the letters are on the screen.

The keys are in `services/HubKeys.qml`, and the buttons in `scripts/games/gamepad.py`.

Above the navigation there is the bar, with the workspaces, the programs of the tray and the volume. On a program of the tray `accept` is a click and `menu` opens its menu. In a sheet, left and right change the value of a row.

The search is the page's own: of games, or of programs in the programs page.

## Launchers

The list of launchers and emulators opens them by themselves. Their banners are drawn by `LauncherArt`: shapes in a colour for each one, and the icon it has in the menus. Nobody's artwork is in the repository, so a new one needs nothing but its line in `scripts/games/ii_games/launchers.py`, and a hue if the one that comes from its name does not suit it.

## Choosing the program of a system

An emulator is found by itself as a command, a Flatpak, a menu entry or an AppImage anywhere in the home. When none opens a system, the page that says so has "Choose the program", which is also in the options of the game. `ProgramSheet` shows what `games.py programs` found, and the folders as rows: a file dialog cannot be used with a controller. What is chosen is kept in `emulators` of the settings, for all of that system.

## The video behind the home

When the focus rests for four seconds on a game of Steam, the beginning of its trailer takes the place of the art, with no sound (`HubVideo`, `BackdropVideo`). `games.py video` takes its first forty seconds from the store, in 720 lines at most, as a file: played again it costs no network. It goes as soon as the game is another one, the page changes, a window covers the hub, the screen is locked or a game opens, and after four times with nobody touching anything. `videos` in the settings turns it off.

`HubBackdrop` names `BackdropVideo.qml` as a text, so Qt Multimedia is not loaded before the first video. Over sway and with no graphics card, private memory went up by about 40 MB with the video and came back to what it would be without it, with the allocator options that `swap.sh` gives this process. The decoding is done by the processor, as in the rest of the shell.

## The system tray

This process shows the tray while the full shell is not here (`HubTray`). The menus are read with `QsMenuOpener` and drawn as rows of a sheet, so that QtWidgets is not loaded and a controller can use them.

## The page of a game

`HubDetails` shows what `games.py about` says, and `HubAbout` forgets it when the page closes. Trailers are opened with `mpv`, or in the page of the shop without it.

## Games that are not installed

They are in a list of their own. When it is empty it says why: no account, files that could not be read, or everything installed. Installing always goes through the launcher, which asks where to and starts it: Steam has no way for another program to do that, or to pause a download, so the hub shows no button for it. What it shows is how the download goes (`HubDownloads`), and "See the download" opens the launcher where it can be paused or cancelled.

## Motion

Everything that moves uses `HubMove`, and every colour `HubTint`, with the motions of `Appearance.animation`. What comes in is slower than what goes out, as in the shell.

## Sounds

`HubSound` plays one short sound when the person moves, chooses, changes the page, opens or closes something, and when the mode opens and ends. They can be turned off in the settings, and are at a quarter of the volume at first (`sounds` and `soundVolume`). `sounds/make.py` makes all of them from sine waves; none comes from a console or from another program. `pw-play` plays each one and ends, so there is no audio library in memory.

## The menu over the game

It pauses, changes the volume, goes to the library and closes the game. Its window exists only while it is open, and is as large as what is in it. Going back to the game always resumes it, since nothing in a game says that it is paused. Going to the library leaves it paused. `pauseInMenu` in the settings pauses whenever the menu opens, and is off because a game that is online can lose its connection.

Closing takes a second press. A game that is still there five seconds later can be forced with a third.

Games read the controller whether or not they have the focus, so while the menu, or the hub with a game open, is in front, `gamepad.py` takes the controller for itself (`EVIOCGRAB`) and gives it back after. It waits for every button to be let go first. A game that reads the device in another way (`hidraw`, as some do with PlayStation controllers) still hears it.

## Controllers

`scripts/games/gamepad.py` reads them, from `/dev/input`, and only while the hub is in front. With a game in front the kernel passes on nothing but the middle button. To try the commands without a controller:

```
qs -p ~/.config/quickshell/ii/apps/gamesHub/shell.qml ipc call gamesHub command down
```
