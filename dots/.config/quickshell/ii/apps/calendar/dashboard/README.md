# Calendar › Dashboard

The "Painel" section of the standalone Calendar app (`apps/calendar.qml`):
an overview of today, tasks (list, board, by date), study spaces and habits,
all linked to calendar events, notes, files, emails and reminders.

## Layout

| Folder | What lives there |
|---|---|
| `DashboardHost.qml` | The section root: top bar, page stack (`DashboardNav`), side sheet slot, menus, date/time pickers, toasts, `startFocus`. |
| `DashboardData.qml` | Derived data for every page: today's events/tasks, habits, space helpers, `scheduleReview`, link sync. |
| `DashboardLogic.js` | Pure functions (streaks, week/month check-ins, focus plan, next occurrences, due distribution). Unit-tested. |
| `DashboardStyle.qml`, `DashboardFormat.qml` | Tokens (measures, colour roles, shapes, motion) and text formatting. |
| `components/` | Shared building blocks, including `DashboardCard` and `CardHeader`. |
| `overview/`, `tasks/`, `spaces/`, `habits/`, `links/` | One folder per feature. |
| `pages/` | One page per route: Overview, Tasks, Space, Habits. |

Pages and sheets load through `Qt.resolvedUrl` from `DashboardHost`
(`sheetUrls`). `apps/calendar.qml` imports every `qs.calendar.dashboard.*`
submodule explicitly, because the module scanner only sees imported modules.

## Data

- `study.json` (`Directories.studyPath`) holds spaces, habits, boards,
  `taskMeta`, `links`, `labels` and `focusSessions`. `apps/services/StudyService.qml`
  owns it in the app.
- Event links are mirrored into the event as `X-II-RELATED-ITEMS`;
  `StudyService.syncEventLinks(event)` merges them back once per snapshot.
- Remote tasks (Google Tasks, TickTick) come from the shell's `Todo`
  through `todo_remote.json` and `ipc call todo callJson`.

## Automations (shell side)

`services/StudyAutomations.qml`, loaded by `DeferredServices` when
`calendar.dashboard.automations` is on (default; the toggle is in the Calendar
settings as "Dashboard automations"). It watches `study.json` and keeps no
timer when nothing in it asks for an automation.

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
- Emails come only from links and stored labels: there is no local mail
  cache to read, so `emailRule` matching is not done.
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
`search:<text>`, `resize:WxH`, `close`, `calendar`.

The sandbox uses the software renderer, which does not clip `Shape` items
(dashed borders) inside a clipped `Flickable`; that overlap does not happen on
the GPU renderer.
