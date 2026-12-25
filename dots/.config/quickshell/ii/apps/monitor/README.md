# ii System Monitor

Every resource of the computer, live: overview, processes, processor, memory, graphics cards, NPU, disks, network,
batteries, hardware and services.

```
qs -p apps/monitor.qml                          # open
qs -p apps/monitor.qml ipc call monitor page gpu   # open on a page
```

## Parts

- `scripts/sysmon/sysmon.cpp`: reads everything. One JSON message per line on stdout, commands on stdin (the
  header of the file lists both). `sysmon record`, run by the shell's `MonitorHistory` service, keeps the minute by minute history.
  The same process follows Bluetooth accessories (`accessories.log`): charge, time connected and time playing.
- `MonitorData`: runs the helper and holds its last messages and the last minute of samples.
- `MonitorDevices`: turns the readings into parts (`kind`, `name`, `art`, state, facts, who uses it).
- `MonitorProcesses`: the order, filter and search of the process list, and its tree: a closed branch shows the sum of
  everything in it, an open one the process alone. What systemd and the login manager launched stands at the top. `MonitorNames`: names and icons of programs.
- `MonitorSystem`: what the helper does not read (packages, screens, services, startup, users).
- `MonitorStore`: where the user is, the settings and every action.
- `MonitorStyle`, `MonitorFormat`, `MonitorShapes.js`, `MonitorArt.js`: colours and type, numbers, paths, drawings.
- `components/`: the pieces. `pages/`: one file per page and side sheet; every part uses `PartPage`.

A part that does not exist has no page, no rail entry and no overview card. A part without readings says why instead
of drawing a chart of zeros. Memory of a process is its RSS, as in btop and ps; a program counts the shared part once. A sleeping graphics card is never woken to be measured.

## Working on it

`tests/shots.py` renders pages off the screen, from a recorded machine or the real one:

```
python3 apps/monitor/tests/shots.py frames.json fixtures/ out/ [frame ...]
python3 apps/monitor/tests/shots.py --live out/ cpu disk
```

## Installing sysmon

The installer includes sysmon by default. On a fresh checkout, the history recorder or the app runs
`scripts/sysmon/run.sh auto`. It checks the installed helper, downloads the matching GitHub release
on x86_64 and verifies its checksum and libraries. If that fails, it builds locally. Previously local
builds try compilation first. A local build needs a C++20 compiler, pkg-config and GLib development
files (gio-2.0 and gio-unix-2.0).

If setup fails, choose **Download from GitHub** or **Compile locally** in the app. The monitor starts
reading immediately after a successful repair. The same commands are available in a terminal with
`bash scripts/cpp-helpers.sh fetch sysmon` or `bash scripts/cpp-helpers.sh build sysmon`.

Run `python3 scripts/tests/test_sysmon_setup.py` for offline installation tests and
`python3 scripts/tests/test_sysmon.py` for the built helper.

## Motion

- `ChartMotion` is the one clock of every scrolling chart: constant speed, corrected by at most 1.5% for early or late ticks.
  It steps with a timer, not with every frame, because the app must not load the machine it measures.
- Bars hold complete pairs of samples and keep them while they travel; the spare readings let them enter from outside.
- The process list never slides a row over another: a row fades in at its new place. Under the pointer the order is held.
- Choosing another device of the same kind (`PartPage`) grows its block into the hardware card while the old one takes the
  block's place.
- `Glide` moves usage bars: it eases out before the next sample and ignores changes under 3 px.
