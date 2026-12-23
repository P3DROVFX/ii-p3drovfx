# Calendar › Dashboard

The "Painel" section of the standalone Calendar app (`apps/calendar.qml`):
an overview of today, tasks (list, board, by date), spaces and habits,
all linked to calendar events, notes, files, emails and reminders.

## Layout

| Folder | What lives there |
|---|---|
| `DashboardHost.qml` | The section root: top bar, page stack (`DashboardNav`), side sheet slot, menus, date/time pickers, toasts, `startFocus`. |
| `DashboardData.qml` | Derived data for every page: today's events/tasks, habits, space helpers, `scheduleReview`, link sync. |
| `DashboardLogic.js` | Pure functions (streaks, week/month check-ins, focus plan, next occurrences, due distribution). Unit-tested. |
| `DashboardStyle.qml`, `DashboardFormat.qml` | Tokens (measures, colour roles, shapes, motion) and text formatting. |
| `components/` | Shared building blocks, including `DashboardCard` and `CardHeader`. |
| `overview/`, `tasks/`, `spaces/`, `habits/`, `dates/`, `wellbeing/`, `links/` | One folder per feature. |
| `pages/` | One page per route: Overview, Tasks, Space, Habits, Dates, Wellbeing. |

Pages and sheets load through `Qt.resolvedUrl` from `DashboardHost`
(`sheetUrls`). `apps/calendar.qml` imports every `qs.calendar.dashboard.*`
submodule explicitly, because the module scanner only sees imported modules.

## The Life section

People & dates and Wellbeing are not part of the Dashboard: they are the views
of a third section (Ctrl+3), which is this same host with `life: true`. Its
`DashboardNav` is `flat` (no history, no back button), the top bar shows the
view switcher instead of a title, and there is no search.

## Data

- `study.json` (`Directories.studyPath`) holds spaces, habits, boards,
  `taskMeta`, `links`, `labels` and `focusSessions`. `apps/services/StudyService.qml`
  owns it in the app.
- Event links are mirrored into the event as `X-II-RELATED-ITEMS`;
  `StudyService.syncEventLinks(event)` merges them back once per snapshot.
- Remote tasks (Google Tasks, TickTick) come from the shell's `Todo`
  through `todo_remote.json` and `ipc call todo callJson`.

- `special-dates.json` holds birthdays, anniversaries, celebrations and
  countdowns; `SpecialDates` is the shell's own file, symlinked into
  `apps/services`. Holidays join the Dates page only for display.
- `WellbeingService` asks the shell for a snapshot (`ipc call wellbeing
  snapshot`) once a minute while the Wellbeing page is on screen.

## Spaces and tasks

- Spaces can have no goal or a named milestone. Creating a calendar event
  for a new milestone and scheduling review events are opt-in.
- Each step uses a Todo task. Check it off from either list, the board or
  the shell. Progress counts steps when present and otherwise counts tasks.
  The task sheet can add or remove a task from the plan.
- The ToDo widget reads spaces and boards from the same file. After task
  creation, `scripts/calendar/link_task.py` assigns the local or provider ID.
- Schedule an event or Pomodoro from a space or a task. Scheduled Pomodoros
  have an event link to `focus` whose ID points to the owning task or space.
  Select one in Upcoming events to change its time or disable automatic focus.
- The Files card watches the file manager's tags and folder styles and uses
  its FolderArt and FileThumb components. The link picker also searches the
  loaded calendar snapshot, Todo, Notes, Reminders and connected Gmail inboxes.

## Shared spaces

`SpacesService` projects the same study file for Notes, Calendar and Clock.
`SpaceLogic.js` resolves membership through boards, tasks, steps, milestones
and direct links. The Notes rail groups by space ID and optional notebook ID.
Linking a note preserves its original notebook. A step is addressed by its
task ID. Archiving a space hides the group without deleting notes.

Space defaults live in `spaces[].modeIds`. Additional event modes and focus
settings live in `eventSettings["uid:" + uid]`, local to this shell and shared
by the series. The Clock agenda uses full calendar occurrences. Skipping
stores the occurrence start time. Cancelling focus keeps the calendar event.
History records minutes for completed phases and zero for skipped or
interrupted phases.

## Focus sessions by space

Start a session from the space header. Its local `sessionPreferences` store
a Files workspace ID, note IDs, a Code folder, browser URLs, the Hyprland
workspace and temporary notification and Pomodoro settings. Starting is
explicit. Reopening Calendar or reloading the shell never relaunches tools.
Notes opens the first available selection and groups the rest in its rail.

The shell owns one session in `timer.spaceSession`. End it from Calendar
or Clock. An optional Pomodoro ends the session when completed, reset or
replaced. The summary records elapsed time and newly completed tasks.
Saving the recap writes `sessionHistory` on the space before clearing
the pending summary. Open Start session to review previous entries.

## Automations (shell side)

`services/StudyAutomations.qml`, loaded by `DeferredServices`, watches the store when
`calendar.dashboard.automations` is on (default; the toggle is in the Calendar
settings as "Dashboard automations"). It watches `study.json` and keeps no
timer when nothing in it asks for an automation.

- **Modes:** with Modes & Routines enabled, the engine combines selected
  actions for active events, restores its snapshot at the end and respects
  manual modes. The event picker shows inherited modes as well as local ones.
- **Focus at event start:** at the minute an event starts, if it is linked to
  a task with focus on, to a habit with the pomodoro automation, or to
  `{type:"focus"}`, it calls `TimerService.startFocusSession` and posts
  "Focus started · <event>" with "Open Clock". Fired keys persist in
  `Persistent.states.cheatsheet.studyFocusFired`.
- **Habit reminders:** once a day it creates the "N min before" reminders of
  the next 14 days in `RemindersService` (keys in `studyHabitReminders`).
- **Focus sessions:** `TimerService.startFocusSession(label, focusSec,
  breakSec, cycles, link)` overrides the configured pomodoro durations until
  its cycles end or the pomodoro is reset; each finished focus phase is
  appended to `study.json › focusSessions` by an atomic read-modify-write in
  a separate process.

## Deviations from the handoff

- `DashboardCard` and `CardHeader` live in `components/`, not per feature.
- The month heatmap is part of `HabitHero` (no separate `HabitHeatmap.qml`).
- The Space page grid is 3 columns × 2 rows (as in the HTML handoff), not 2.
- Sheets keep the side sheet width on narrow windows instead of going full
  width below 700 px; the 960 px window minimum makes that case rare.
- Task groups add a `later` group for tasks due after next week.
- Inbox suggestions use Gmail and previously saved labels. The space inbox
  shows explicitly linked messages.
- Opening an email uses the new `email openMessage(account, messageId)` IPC;
  the shell opens the Email app first and retries the call for up to 6 s.
- Every check-in is manual; finished focus sessions do not check habits in.

## Testing

```sh
# Pure logic
QT_QPA_PLATFORM=offscreen /usr/lib64/qt6/bin/qmltestrunner -input tests/calendarDashboard/tst_DashboardLogic.qml

# Offscreen sandbox with seeded data; screenshots per step
II_DASH_SHOTS=/tmp/shots II_DASH_STEPS="overview,tasks:board,habits,space:s_calc,sheet:habit" \
    bash tests/calendarDashboard/run.sh
```

Steps: `overview`, `tasks[:view]`, `habits`, `space:<id>`,
`sheet:<kind>[|<id>]`, `link:<taskId>[|query]`, `task:<id>`, `key:<name>`,
`search:<text>`, `resize:WxH`, `close`, `calendar`, `dates`, `wellbeing`,
`savedate`; after `calendar`: `night`, `marked`, `marked:day`.

The sandbox uses the software renderer, which does not clip `Shape` items
(dashed borders) inside a clipped `Flickable`; that overlap does not happen on
the GPU renderer.
