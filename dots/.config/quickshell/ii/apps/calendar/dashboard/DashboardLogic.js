.pragma library

// QML hands nested arrays of `var` properties over as sequence wrappers, for
// which Array.isArray is false. Accept both.
function isList(value) {
    return Array.isArray(value) || (value !== null && typeof value === "object" && typeof value.length === "number" && typeof value !== "string");
}

function asList(value) {
    return Array.isArray(value) ? value : isList(value) ? Array.from(value) : [];
}

// Pure functions behind the calendar dashboard. No Qt, no services, no locale:
// every input is passed in, so tests/calendarDashboard/tst_DashboardLogic.qml
// can pin each rule down, including month turns and DST days.

const WEEKDAY_CODES = ["SU", "MO", "TU", "WE", "TH", "FR", "SA"];

function pad(value) {
    return value < 10 ? "0" + value : String(value);
}

// Local calendar day of a Date, "YYYY-MM-DD".
function dateKey(date) {
    if (!(date instanceof Date) || isNaN(date.getTime()))
        return "";
    return date.getFullYear() + "-" + pad(date.getMonth() + 1) + "-" + pad(date.getDate());
}

// "YYYY-MM-DD" (or a longer ISO string) to local midnight. Invalid → null.
function parseDateKey(text) {
    const match = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(text ?? ""));
    if (!match)
        return null;
    const date = new Date(Number(match[1]), Number(match[2]) - 1, Number(match[3]));
    return isNaN(date.getTime()) ? null : date;
}

function startOfDay(date) {
    return new Date(date.getFullYear(), date.getMonth(), date.getDate());
}

// Calendar arithmetic through the Date constructor, never through 24 h
// multiples: a DST day is 23 or 25 hours long.
function addDays(date, days) {
    return new Date(date.getFullYear(), date.getMonth(), date.getDate() + days);
}

// Whole calendar days from `from` to `to` (to - from), ignoring the time of day.
function dayDiff(from, to) {
    const a = Date.UTC(from.getFullYear(), from.getMonth(), from.getDate());
    const b = Date.UTC(to.getFullYear(), to.getMonth(), to.getDate());
    return Math.round((b - a) / 86400000);
}

function sameDay(a, b) {
    return a instanceof Date && b instanceof Date && dayDiff(a, b) === 0;
}

function weekdayCode(date) {
    return WEEKDAY_CODES[date.getDay()];
}

// First day of the week containing `date`. `firstDay` follows JS getDay()
// (0 = Sunday, 1 = Monday), the value Qt.locale().firstDayOfWeek gives modulo 7.
function weekStart(date, firstDay) {
    const first = ((Number(firstDay) % 7) + 7) % 7;
    const offset = (date.getDay() - first + 7) % 7;
    return addDays(date, -offset);
}

// ── Habits ──────────────────────────────────────────────────────────────

function isScheduled(habit, date) {
    const days = habit?.schedule?.byDay;
    if (!isList(days) || days.length === 0)
        return false;
    return days.indexOf(weekdayCode(date)) >= 0;
}

function isDone(habit, date) {
    return (habit?.log ?? {})[dateKey(date)] === "done";
}

function createdDay(habit) {
    const created = habit?.createdAt ? new Date(habit.createdAt) : null;
    return created && !isNaN(created.getTime()) ? startOfDay(created) : null;
}

// Consecutive scheduled days with a check-in, counted back from today. Today
// still pending does not break it; unscheduled days are skipped.
function streak(habit, today) {
    let count = 0;
    const limit = 3660;
    for (let i = 0; i < limit; i++) {
        const day = addDays(today, -i);
        if (!isScheduled(habit, day))
            continue;
        if (isDone(habit, day)) {
            count++;
            continue;
        }
        if (i === 0)
            continue;
        break;
    }
    return count;
}

// Longest run of scheduled days with a check-in, from the first check-in to today.
function bestStreak(habit, today) {
    const keys = Object.keys(habit?.log ?? {}).filter(key => habit.log[key] === "done").sort();
    if (keys.length === 0)
        return 0;
    const end = today instanceof Date ? today : parseDateKey(keys[keys.length - 1]);
    let day = parseDateKey(keys[0]);
    let run = 0;
    let best = 0;
    for (let guard = 0; guard < 36600 && dayDiff(day, end) >= 0; guard++) {
        if (isScheduled(habit, day)) {
            if (isDone(habit, day)) {
                run++;
                best = Math.max(best, run);
            } else if (dayDiff(day, end) !== 0) {
                run = 0;
            }
        }
        day = addDays(day, 1);
    }
    return best;
}

// "done" | "missed" | "pending" | "off" | "future"
// future = a scheduled day still ahead (the heatmap draws it at 7 %).
function dotState(habit, date, today) {
    if (!isScheduled(habit, date))
        return "off";
    if (isDone(habit, date))
        return "done";
    const diff = dayDiff(today, date);
    if (diff === 0)
        return "pending";
    if (diff > 0)
        return "future";
    const created = createdDay(habit);
    if (created && dayDiff(created, date) < 0)
        return "off";
    return "missed";
}

// Check-ins of the week that starts on `start`, counting scheduled days up to today.
function weekCheckins(habits, start, today) {
    const perDay = [];
    let done = 0;
    let total = 0;
    for (let i = 0; i < 7; i++) {
        const day = addDays(start, i);
        const future = dayDiff(today, day) > 0;
        let dayDone = 0;
        let dayTotal = 0;
        for (const habit of habits ?? []) {
            if (!habit || habit.archived || !isScheduled(habit, day))
                continue;
            dayTotal++;
            if (isDone(habit, day))
                dayDone++;
        }
        perDay.push({ key: dateKey(day), done: dayDone, total: dayTotal, future: future, today: dayDiff(today, day) === 0 });
        if (!future) {
            done += dayDone;
            total += dayTotal;
        }
    }
    return { done: done, total: total, perDay: perDay };
}

function monthCheckins(habit, today) {
    let done = 0;
    let total = 0;
    for (let day = new Date(today.getFullYear(), today.getMonth(), 1); dayDiff(day, today) >= 0; day = addDays(day, 1)) {
        if (!isScheduled(habit, day))
            continue;
        total++;
        if (isDone(habit, day))
            done++;
    }
    return { done: done, total: total };
}

// Next occurrences of a weekly schedule at `time` ("HH:mm"), from `now` on.
function nextOccurrences(byDay, time, now, count) {
    const out = [];
    if (!isList(byDay) || byDay.length === 0 || !/^\d{2}:\d{2}$/.test(String(time ?? "")))
        return out;
    const hours = Number(time.slice(0, 2));
    const minutes = Number(time.slice(3, 5));
    for (let i = 0; i < 400 && out.length < count; i++) {
        const day = addDays(now, i);
        if (byDay.indexOf(weekdayCode(day)) < 0)
            continue;
        const at = new Date(day.getFullYear(), day.getMonth(), day.getDate(), hours, minutes);
        if (at.getTime() <= now.getTime())
            continue;
        out.push(at);
    }
    return out;
}

// ── Spaces ──────────────────────────────────────────────────────────────

// 0..1. Steps done over steps; with no steps, the space's tasks done over its tasks.
// `taskDone(taskId)` answers whether a task is done (true/false), or null when unknown.
function spaceProgress(space, taskDone, spaceTasks) {
    const steps = isList(space?.steps) ? space.steps : [];
    if (steps.length > 0) {
        let done = 0;
        for (const step of steps) {
            if (step?.taskId && taskDone(step.taskId) === true)
                done++;
        }
        return done / steps.length;
    }
    const tasks = asList(spaceTasks);
    if (tasks.length === 0)
        return 0;
    return tasks.filter(task => task?.done === true).length / tasks.length;
}

// Calendar days until `at` (0 on the day itself, negative once past).
function daysLeft(at, now) {
    const target = at instanceof Date ? at : new Date(at);
    if (isNaN(target.getTime()))
        return null;
    return dayDiff(now, target);
}

// Even due dates for `count` steps between `from` and `to` (both included).
function distributeDue(count, from, to) {
    const out = [];
    if (count <= 0)
        return out;
    const span = Math.max(0, dayDiff(from, to));
    for (let i = 0; i < count; i++) {
        const offset = count === 1 ? span : Math.round(i * span / (count - 1));
        out.push(dateKey(addDays(from, offset)));
    }
    return out;
}

// ── Events ──────────────────────────────────────────────────────────────

function eventStart(event) {
    return event?.startDate instanceof Date ? event.startDate : new Date(event?.start ?? NaN);
}

function eventEnd(event) {
    return event?.endDate instanceof Date ? event.endDate : new Date(event?.end ?? NaN);
}

// The event under way (or the next one) today, timed events only, plus the
// following ones. `isExcluded(event)` drops birthdays, sports and the like.
function nextUp(events, now, isExcluded) {
    const candidates = (events ?? []).filter(event => {
        if (!event || event.allDay === true)
            return false;
        if (typeof isExcluded === "function" && isExcluded(event))
            return false;
        const start = eventStart(event);
        const end = eventEnd(event);
        if (isNaN(start.getTime()) || isNaN(end.getTime()))
            return false;
        return sameDay(start, now) && end.getTime() > now.getTime();
    }).sort((a, b) => eventStart(a).getTime() - eventStart(b).getTime());
    if (candidates.length === 0)
        return { event: null, ongoing: false, later: [] };
    const current = candidates[0];
    return {
        event: current,
        ongoing: eventStart(current).getTime() <= now.getTime(),
        later: candidates.slice(1, 3)
    };
}

// Minutes as display parts: { hours, minutes } (hours 0 under one hour).
function durationParts(totalMinutes) {
    const minutes = Math.max(0, Math.round(totalMinutes));
    return { hours: Math.floor(minutes / 60), minutes: minutes % 60 };
}

// ── Tasks ───────────────────────────────────────────────────────────────

// { overdue, today, week, later, undated }. Open tasks go by due day; done
// tasks only show on the day they were due or completed (today).
function groupTasks(tasks, today, firstDay) {
    const groups = { overdue: [], today: [], week: [], later: [], undated: [] };
    const weekEnd = addDays(weekStart(today, firstDay), 6);
    for (const task of tasks ?? []) {
        if (!task)
            continue;
        const due = task.due instanceof Date ? task.due : parseDateKey(task.dueKey);
        if (task.done) {
            const completed = task.completedAt ? new Date(task.completedAt) : null;
            if ((due && sameDay(due, today)) || (completed && !isNaN(completed.getTime()) && sameDay(completed, today)))
                groups.today.push(task);
            continue;
        }
        if (!due) {
            groups.undated.push(task);
            continue;
        }
        const diff = dayDiff(today, due);
        if (diff < 0)
            groups.overdue.push(task);
        else if (diff === 0)
            groups.today.push(task);
        else if (dayDiff(due, weekEnd) >= 0)
            groups.week.push(task);
        else
            groups.later.push(task);
    }
    const byDue = (a, b) => {
        const ad = a.due instanceof Date ? a.due.getTime() : Infinity;
        const bd = b.due instanceof Date ? b.due.getTime() : Infinity;
        return ad - bd;
    };
    groups.overdue.sort(byDue);
    groups.week.sort(byDue);
    groups.later.sort(byDue);
    groups.today.sort((a, b) => (a.done === b.done ? byDue(a, b) : (a.done ? 1 : -1)));
    return groups;
}

// ── Focus ───────────────────────────────────────────────────────────────

// Reserve breaks between blocks. A shorter slot gets one shortened focus phase.
function focusPlan(durationMin, focusSec, breakSec) {
    const focusMin = Math.max(1, Math.round(Number(focusSec || 1500) / 60));
    const breakMin = Math.max(0, Math.round(Number(breakSec || 300) / 60));
    const duration = Math.max(0, Number(durationMin) || 0);
    return { cycles: Math.max(1, Math.floor((duration + breakMin) / (focusMin + breakMin))),
        focusMin: duration ? Math.min(duration, focusMin) : focusMin, breakMin: breakMin };
}
