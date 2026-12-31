# ii tools

The phone on the desktop: everything the Phone tab of the sidebar does, in a window with room for it.

```
qs -c ii ipc call iiToolsApp open                  # through the shell (reuses the open window)
qs -c ii ipc call iiToolsApp openPage gallery      # home, screen, camera, gallery, people, settings
scripts/iitools/launch.sh [--floating|--tiling|--toggle] [page]
scripts/iitools/menu_entry.sh install|uninstall    # the .desktop file; also in Settings → Apps & Overlays
```

## Where things come from

The app has no phone link, notification server or ADB poller. The shell already runs them, so it lends its view
through one local socket, `$XDG_RUNTIME_DIR/ii-tools-app.sock`:

- `services/PhoneAppLink.qml` listens. With no window open that is all there is.
- `services/phoneApp/PhoneAppBridge.qml` exists while one is. A *topic* is a view of a phone service and is sent
  again only when its text changes; a *command* is a call to one. Both lists are closed, and options can only be
  written under `phone` and `iiTools`, if they exist and keep their type.
- `PhoneLink.qml` is the app's end. A page names its topics with `Follow`; what nobody follows is not computed, so
  the gallery, the phone's performance and the microphone's level stop when their page goes.

Two things are read without the shell: the week's screen time (`iilink/phone_usage`) and the phone's wallpaper
(`iilink/phonewall/<phone>/index.json`), drawn inside `modules/common/widgets/PhoneMockup.qml`.

Music on the phone comes over MPRIS, from the player the shell publishes.

**With no shell running** every page but the settings gives way to a notice, and the window comes back by itself when
the shell does. The settings show the options as last read, and cannot change them.

## Parts

- `ToolsStore`: where the user is, what the app remembers (`apps/iitools.json` in the state folder) and its actions.
- `ToolsOptions`: every option, as data. `OptionSection` draws them in the settings and in the side sheets.
- `ToolsPlayer`, `ToolsFormat`, `ToolsShapes`: the phone's player; numbers and times; outlines.
- `pages/`, `sheets/`, `cards/`: one file each. Only the page and the sheet on screen exist.
- `components/`: the pieces. Type, colours and the basic cards are the System Monitor's (`qs.monitor`).

One neural surface per page, on the thing the page is about: the phone, the mirror, the camera, the pairing.

## The mirror

The picture on *Screen & apps* is a real scrcpy window that the shell's `PhoneMirrorService` puts over the page, as it
does over the sidebar: touches and keys reach the phone directly, and nothing is copied. The app sends its window's pid
and the rectangle; the sidebar wins when both ask.

## Tests

Without a phone, Hyprland or a GPU. They need Quickshell and `kwin_wayland` or `sway` (`--static` needs neither).

```
apps/iitools/tests/test_bridge.py            # commands, topics and options, against the real services
apps/iitools/tests/shots.py out/ home screen:mirror --light --size 760x1000
apps/iitools/tests/measure.py iitools gallery monitor
```

`fake_link.py` stands in for the link's helper and answers like a phone; `fixture.py` makes up the topics for pictures.

## Memory

`measure.py` on a machine without a GPU (software rendering, which adds to all three), December 2026:

| | Window opens | PSS | Anon | Children | CPU, idle |
|---|---|---|---|---|---|
| ii tools, Home with six cards | 272 ms | 267 MB | 163 MB | 0 | 0% |
| ii tools, after every page | | 291 MB | 190 MB | 0 | 0% |
| Gallery, empty | 330 ms | 237 MB | 143 MB | 0 | 0% |
| Weather | 378 ms | 237 MB | 144 MB | 0 | 0% |
| System Monitor | 290 ms | 215 MB | 129 MB | 1 | 93% |
