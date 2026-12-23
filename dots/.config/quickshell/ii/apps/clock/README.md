# Clock — Standalone Shell App

Standalone Clock app ported from `modules/ii/clock` to the isolated `apps/` runtime. It preserves the exact Material 3 Expressive UI, animations, and tabs (Alarms, World Clock, Timer, Stopwatch, Pomodoro, Bedtime, Reminders), while running in its own `qs -p` process so closing the window returns **100% of its memory** to the OS.

All background services (`TimerService`, `AlarmService`, `WorldClockService`, `BedtimeService`, `RemindersService`, `RemindersSync`, `PhoneAlarmService`) stay active in the main shell (`qs -c ii`). Starting a timer, alarm, stopwatch, or pomodoro in the Clock app and closing the window keeps it running in the shell and broadcasting to the bar, popups, desktop widgets, overview, and AI; reopening the Clock app immediately reflects the live state.

## How it runs

```bash
# Start directly (or reuse via IPC)
qs -p ~/.config/quickshell/ii/apps/clock.qml
qs -p ~/.config/quickshell/ii/apps/clock.qml ipc call clock open timer
qs -p ~/.config/quickshell/ii/apps/clock.qml ipc call clock open alarms
qs -p ~/.config/quickshell/ii/apps/clock.qml ipc call clock quit

# Or via the running shell's IPC (respects Floating/Tiling setting and reuses an open window)
qs -c ii ipc call clock open
qs -c ii ipc call clock openTab timer
qs -c ii ipc call clock toggle
qs -c ii ipc call clock quit
```

When launched from the shell (`GlobalStates.openClockApp(tab)`), it first attempts to focus/navigate an already-running `apps/clock.qml` instance via IPC. If none is running, it spawns a detached `qs -p` process:
- **Floating (default):** launched via `hyprctl dispatch 'hl.dsp.exec_cmd("[float; center] ...")'` (with classic `hyprctl dispatch exec` fallback) at the shell app family size (`92% × 62%` clamped to `900–1500 × 460–700`, plus frame).
- **Tiling:** launched directly as a normal tiled window.

## Architecture & isolation

| File | Role |
|---|---|
| `apps/clock.qml` | Entrypoint `ApplicationWindow`, `ScreenFitScale` wrapper, IPC handler (`clock`), `onClosing: Qt.quit()`. |
| `apps/clock/**` | Full Clock UI (`ClockAppContent`, `components/`, `tabs/`, `reminders/`). |
| `apps/modules/common/Persistent.qml` | Read-only `FileView` watching the shell's `states.json` so timers, alarms, stopwatch, pomodoro, and bedtime history stay live. |
| `apps/services/TimerService.qml` | Reads live countdown/stopwatch/pomodoro state from `Persistent.states.timer`, ticks UI locally while open, and forwards all mutations to the shell via `qs -c ii ipc call timerService callJson ...`. |
| `apps/services/AlarmService.qml` | Reads live alarms/missed state from `Persistent.states` and forwards all mutations via `qs -c ii ipc call alarmService callJson ...`. |
| `apps/services/WorldClockService.qml` | Reads `Config.options.time.worldClocks` and writes changes back to the shell via `Config.setShellOption("time.worldClocks", ...)`. |
| `apps/services/BedtimeService.qml` | Reads bedtime config and night history from `Config` and `Persistent.states.bedtime`. |
| `apps/services/RemindersService.qml` | Reads `reminders.json` directly and forwards all mutations via `qs -c ii ipc call reminders callJson ...`. |
| `apps/services/RemindersSync.qml` | IPC bridge forwarding manual syncs to `qs -c ii ipc call remindersSync sync`. |
| `apps/services/PhoneAlarmService.qml` | Read-only bridge forwarding refresh requests to `qs -c ii ipc call phoneAlarm refresh`. |

## Shell integration (no `.desktop` file)

- **Search / Launcher:** registered in `modules/common/ShellActionRegistry.qml` (`id: "clock"`, included in `appIds`).
- **GlobalStates & Hyprland:** `GlobalStates.openClockApp(tab)`, `IpcHandler` (`target: "clock"`), and `GlobalShortcut` (`quickshell:clockOpen`, `quickshell:clockToggle`, `quickshell:clockClose`). The old in-process `PanelUrlLoader` for `modules/ii/clock/ClockApp.qml` was removed from `panelFamilies/IllogicalImpulseFamily.qml`.
- **Settings → Apps & Overlays:** `AppCard` in `modules/settings/configs/OverlaysConfig.qml` with enable switch (`Config.options.clockApp.enable`), **Floating / Tiling** chip (`Config.options.clockApp.openFloating`), **Set shortcut** chip linking to **Settings → Hyprland → Shortcuts**, and **Open** button.
- **Settings → Hyprland → Shortcuts:** 1-click toggle in `modules/settings/configs/hyprland/HyprShortcutsPage.qml` to bind/unbind `Super + Alt + T` (`quickshell:clockOpen`) in `custom/keybinds.lua`.

## Verification & footprint

Measured on `qs -p apps/clock.qml` (after opening Alarms, Timer, and Stopwatch tabs via IPC):

| Metric | Value |
|---|---|
| Logs | 0 warnings, 0 errors |
| PSS (while open) | ~220 MB (`225033 kB`) |
| Pss_Anon (while open) | ~93 MB (`95360 kB`) |
| Child processes | `0` |
| After closing (`ipc call clock quit`) | Process exits cleanly; `0` bytes retained in shell |
