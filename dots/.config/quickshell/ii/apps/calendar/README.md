# Calendar — Standalone Shell App

Calendar runs in its own Quickshell process. Three-day and week views share a Material 3 Expressive timeline. The month view and the event sidebar use the existing calendar components. Legacy requests for Day open the three-day view.

## How it runs

```bash
# Start directly (or reuse via IPC)
qs -p ~/.config/quickshell/ii/apps/calendar.qml
qs -p ~/.config/quickshell/ii/apps/calendar.qml ipc call calendar open week
qs -p ~/.config/quickshell/ii/apps/calendar.qml ipc call calendar open month
qs -p ~/.config/quickshell/ii/apps/calendar.qml ipc call calendar openDate 2026-12-25
qs -p ~/.config/quickshell/ii/apps/calendar.qml ipc call calendar quit

# Or via the running shell's IPC (respects Floating/Tiling setting and reuses an open window)
qs -c ii ipc call calendar open
qs -c ii ipc call calendar openMode week
qs -c ii ipc call calendar openDate 2026-12-25
qs -c ii ipc call calendar quit
```

When launched from the shell (`GlobalStates.openCalendarApp(dateStr, mode)`), it first attempts to focus/navigate an already-running `apps/calendar.qml` instance via IPC. If none is running, it spawns a detached `qs -p` process:
- **Floating (default):** launched via `hyprctl dispatch 'hl.dsp.exec_cmd("[float; center] ...")'` (with classic `hyprctl dispatch exec` fallback) at the Cheatsheet's screen-relative size (`~90% × 80%`, capped at `1820×960`).
- **Tiling:** launched directly as a normal tiled window.

## Architecture & isolation

Because Quickshell treats `apps/` as the `qs` root for `qs -p apps/calendar.qml`, the app never loads the shell's full singletons or background daemons:

| File | Role |
|---|---|
| `apps/calendar.qml` | Entrypoint `ApplicationWindow`, IPC handler (`calendar`), top bar (`TimetableViewSwitch` + `AppSettingsButton`), `AppSettingsHost`, Google reauth banner, and depth-animated view switcher. |
| `apps/calendar/*.qml`, `*.js` | `WeekView` hosts navigation and the editor. `TimetableGrid` owns the pointer, hit testing and overlays. `EventTimeline.js` projects occurrences into day segments and lays out overlaps; `EventBlock` renders a segment. |
| `apps/calendar/settings/TimetableSettings.qml`, `TimetableStatusCard.qml` | In-app settings sheet (display, notifications, Google colors, ICS/Outlook sources, `khal` setup guide). Mutations persist through the shell via `Config.setShellOption(...)` → `qs -c ii ipc call calendar setConfig`. |
| `apps/services/CalendarService.qml` | Lazy standalone `CalendarService` (`khal` + `ics.py` + `vdirsyncer`). Stays completely dormant until `activate()` is called by `apps/calendar.qml` so other apps in `apps/` (such as `email.qml`) pay **0 RAM / 0 processes**; notifies `qs -c ii ipc call calendar reload` after edits. |
| `apps/modules/common/Persistent.qml` | Stores the selected view and timeline zoom in `~/.local/state/quickshell/user/apps/calendar.json` without touching the shell's `states.json`. |
| `apps/services/{DateTime,Todo,RemindersService,Holidays,GoogleCalendarService,AtAGlanceService,BirthdaysService,PhoneContactsService,Weather,AlarmService,TimerService,NotesService,Ai,SportsService,CalendarIcsFileImport,CalendarSubscriptions,Outlook*}.qml` | Slim file-backed or IPC-bridged stand-ins with zero background daemons or shell-service fan-out. |

### Timeline data and verification

The local ICS collection and UID identify an event. Recurring instances carry their original recurrence ID even after rescheduling. Timed and all-day occurrences have an exclusive end. The timeline slices them at display boundaries, while the existing month and editor read a compatible per-day index. Local writes go through the serialized ICS bridge. The grid reconciles each change against the refreshed index and reports a failed write.

The ICS bridge accepts and returns optional `links` in event details. Each link has a `type` and an `id`, for example `{"type":"task","id":"task-123"}`. Links are stored in `X-II-RELATED-ITEMS` and survive local edits. Provider round-tripping of custom ICS properties depends on the provider.

Run `bash tests/calendarSandbox/run.sh` from the shell repository directory to test the real QML window offscreen with temporary state and a temporary khal calendar. The probe uses Qt mouse events in light and dark translucent themes. Run `node --test tests/calendar_timeline.test.cjs` for projection and gesture math.

### Shared state with the shell

The shell keeps its own `services/CalendarService.qml` active **only** for shell integrations that run independently of the app window (desktop widgets, `AtAGlanceService`, `CalendarNotifier`, `CalendarEventRows`, `Clock`, AI integrations):

- **Events & sync:** both read/write the same `khal` calendars and `vdirsyncer` config. After mutations in the standalone app, `apps/services/CalendarService.qml` calls `qs -c ii ipc call calendar reload` so the shell refreshes immediately.
- **Google reauthorization:** `scripts/calendar/vdirsyncer_reauth.py` sends `calendar onGoogleAuthComplete` over IPC to **both** the main shell (`qs -c ii`) and `apps/calendar.qml`.
- **UI state:** stored in `~/.local/state/quickshell/user/apps/calendar.json`.
- **Live theme & shell config:** `apps/modules/common/Appearance.qml` watches `colors.json` (matugen) and `apps/modules/common/Config.qml` reads a minimal read-only slice of `config.json`.

## Painel (Dashboard)

The top bar's section tabs (Ctrl+1 / Ctrl+2 / Ctrl+3) switch between the
calendar, the Painel and Vida. The Painel: today's overview, tasks, study spaces and habits, all linked to
events. See [`dashboard/README.md`](dashboard/README.md).

## Vida (Life)

The third tab (Ctrl+3; Ctrl+V switches its views): people & dates (birthdays,
anniversaries, countdowns, phone contacts) and wellbeing (bedtime, screen time,
breaks, water).

## Shell integration (no `.desktop` file)

Calendar is registered as a first-class shell app without generating any `.desktop` entry:

- **Search / Launcher:** registered in `modules/common/ShellActionRegistry.qml` (`id: "calendar"`, included in `appIds`), appearing in the **Apps** section when searching for `calendar`, `calendário`, `timetable`, `agenda`, or `events`.
- **Settings → Apps & Overlays:** has its own `AppCard` (`modules/settings/configs/OverlaysConfig.qml`) with enable switch (`Config.options.calendarApp.enable`), **Floating / Tiling** chip (`Config.options.calendarApp.openFloating`), live shortcut display, **Set shortcut** link to Hyprland Shortcuts, and **Open** button.
- **Settings → Hyprland → Shortcuts:** includes a 1-click toggle to bind/unbind `Super + Alt + C` to the shell's `GlobalShortcut` (`quickshell:calendarOpen`), staged into `~/.config/hypr/custom/keybinds.lua` via `HyprlandBinds`.
- **Widgets & notifications:** `GlobalStates.openTimetableAt(...)`, `GlobalStates.openCheatsheet("timetable")`, `CalendarEventRows`, `CalendarNotifier`, `AtAGlanceService`, and Clock strips now open the standalone Calendar app directly.

## Memory measurements (2026-11-27)

Measured via `/proc/<pid>/smaps_rollup` and `pgrep -P <pid>` in a floating `1728×864` window:

| State | PSS | Pss_Anon | RSS | Child processes |
|---|---|---|---|---|
| Initial (Month view) | 168.1 MB | 115.7 MB | 306.5 MB | 0 steady (1 transient `khal`/`vdirsyncer` during sync) |
| After IPC `open week` | 208.6 MB | 155.7 MB | 349.0 MB | 0 |
| After IPC `openDate 2026-12-25` | 223.8 MB | 168.1 MB | 375.5 MB | 0 steady (1 transient during range fetch) |
| After closing / IPC `quit` | **0 MB in shell** | **0 MB** | — | **0** |

## Known limitations

- **Wayland `app_id` / Hyprland `class`:** Quickshell sets `class = org.quickshell` for all `qs -p` windows (`title = "Calendar"`). Without a `.desktop` file, the dock/taskbar cannot assign a custom system icon or pin it via `pinnedApps`. Custom Hyprland rules should match `class:^(org\.quickshell)$, title:^(Calendar)$`.
- **Phone calendars (`ii tools` / `IiLinkService`) & live ESPN sports:** intentionally excluded from the standalone app process so it never boots `IiLinkService` (`avahi-browse`) or background ESPN polling. Phone calendars and sports remain active in the shell's own services.
- **Weather forecast badges in header:** `apps/services/Weather.qml` is a lightweight no-polling stand-in, so live weather icons in `TimetableHeader` are not fetched inside the standalone Calendar process.
- **Cross-app actions (Alarms, Timers, Notes, AI):** creating an alarm, countdown, note, or AI prompt from the EventSidebar forwards via IPC to open the corresponding shell panel (`clock`, `notes`, `sidebarLeft`).
