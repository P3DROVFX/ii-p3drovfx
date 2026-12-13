import QtQuick
import QtTest
import "../../apps/calendar/dashboard/DashboardLogic.js" as Logic

TestCase {
    name: "DashboardLogic"

    function d(y, m, day, h = 0, min = 0) {
        return new Date(y, m - 1, day, h, min);
    }

    function habit(byDay, log, createdAt = "2026-01-01T00:00:00") {
        return { id: "hb_1", schedule: { byDay: byDay }, log: log ?? {}, createdAt: createdAt };
    }

    readonly property var weekdays: ["MO", "TU", "WE", "TH", "FR"]
    readonly property var everyDay: ["MO", "TU", "WE", "TH", "FR", "SA", "SU"]

    // ── dates ───────────────────────────────────────────────────────────
    function test_addDays_crosses_month_and_year() {
        compare(Logic.dateKey(Logic.addDays(d(2026, 1, 31), 1)), "2026-02-01");
        compare(Logic.dateKey(Logic.addDays(d(2026, 12, 31), 1)), "2027-01-01");
        compare(Logic.dateKey(Logic.addDays(d(2026, 3, 1), -1)), "2026-02-28");
    }

    function test_dayDiff_ignores_time_and_dst() {
        // 2026-10-25 is a 25 h day in Europe, 2026-03-08 a 23 h day in the US.
        compare(Logic.dayDiff(d(2026, 10, 24, 23, 59), d(2026, 10, 26, 0, 1)), 2);
        compare(Logic.dayDiff(d(2026, 3, 7, 12), d(2026, 3, 9, 1)), 2);
        compare(Logic.dayDiff(d(2026, 12, 12, 23), d(2026, 12, 12, 1)), 0);
    }

    function test_weekStart_monday_and_sunday() {
        const friday = d(2026, 12, 11);
        compare(Logic.dateKey(Logic.weekStart(friday, 1)), "2026-12-07");
        compare(Logic.dateKey(Logic.weekStart(friday, 0)), "2026-12-06");
        compare(Logic.dateKey(Logic.weekStart(d(2026, 12, 6), 0)), "2026-12-06");
        compare(Logic.dateKey(Logic.weekStart(d(2026, 12, 6), 1)), "2026-11-30");
    }

    // ── habits ──────────────────────────────────────────────────────────
    function test_streak_counts_scheduled_days_only() {
        // Fri 2026-12-11 is today; Mon–Thu done, the weekend before is unscheduled.
        const h = habit(weekdays, {
            "2026-12-04": "done", "2026-12-07": "done", "2026-12-08": "done",
            "2026-12-09": "done", "2026-12-10": "done"
        });
        compare(Logic.streak(h, d(2026, 12, 11)), 5);
    }

    function test_streak_today_pending_does_not_break() {
        const h = habit(everyDay, { "2026-12-10": "done", "2026-12-09": "done" });
        compare(Logic.streak(h, d(2026, 12, 11)), 2);
        h.log["2026-12-11"] = "done";
        compare(Logic.streak(h, d(2026, 12, 11)), 3);
    }

    function test_streak_breaks_on_missed_day() {
        const h = habit(everyDay, { "2026-12-10": "done", "2026-12-08": "done" });
        compare(Logic.streak(h, d(2026, 12, 11)), 1);
    }

    function test_streak_crosses_month() {
        const h = habit(everyDay, { "2026-11-30": "done", "2026-12-01": "done", "2026-12-02": "done" });
        compare(Logic.streak(h, d(2026, 12, 2)), 3);
    }

    function test_habit_without_scheduled_days() {
        const h = habit([], { "2026-12-10": "done" });
        compare(Logic.streak(h, d(2026, 12, 11)), 0);
        compare(Logic.dotState(h, d(2026, 12, 11), d(2026, 12, 11)), "off");
        compare(Logic.bestStreak(h, d(2026, 12, 11)), 0);
        compare(Logic.weekCheckins([h], d(2026, 12, 7), d(2026, 12, 11)).total, 0);
    }

    function test_bestStreak() {
        const h = habit(everyDay, {
            "2026-12-01": "done", "2026-12-02": "done", "2026-12-03": "done",
            "2026-12-05": "done", "2026-12-06": "done"
        });
        compare(Logic.bestStreak(h, d(2026, 12, 11)), 3);
    }

    function test_dotState_four_states() {
        const today = d(2026, 12, 11);
        const h = habit(weekdays, { "2026-12-10": "done" });
        compare(Logic.dotState(h, d(2026, 12, 10), today), "done");
        compare(Logic.dotState(h, d(2026, 12, 9), today), "missed");
        compare(Logic.dotState(h, today, today), "pending");
        compare(Logic.dotState(h, d(2026, 12, 13), today), "off");
        compare(Logic.dotState(h, d(2026, 12, 14), today), "future");
    }

    function test_dotState_before_creation_is_off() {
        const h = habit(everyDay, {}, "2026-12-10T08:00:00");
        compare(Logic.dotState(h, d(2026, 12, 9), d(2026, 12, 11)), "off");
        compare(Logic.dotState(h, d(2026, 12, 10), d(2026, 12, 11)), "missed");
    }

    function test_weekCheckins_counts_until_today() {
        const today = d(2026, 12, 9);
        const a = habit(everyDay, { "2026-12-07": "done", "2026-12-08": "done", "2026-12-09": "done" });
        const b = habit(weekdays, { "2026-12-07": "done" });
        const week = Logic.weekCheckins([a, b], d(2026, 12, 7), today);
        compare(week.total, 6);
        compare(week.done, 4);
        compare(week.perDay.length, 7);
        compare(week.perDay[2].today, true);
        compare(week.perDay[3].future, true);
    }

    function test_nextOccurrences() {
        const now = d(2026, 12, 12, 20, 0); // Saturday evening
        const next = Logic.nextOccurrences(["MO", "WE", "FR"], "19:00", now, 3);
        compare(next.length, 3);
        compare(Logic.dateKey(next[0]), "2026-12-14");
        compare(Logic.dateKey(next[2]), "2026-12-18");
        compare(Logic.nextOccurrences([], "19:00", now, 3).length, 0);
        compare(Logic.nextOccurrences(["MO"], null, now, 3).length, 0);
    }

    // ── spaces ──────────────────────────────────────────────────────────
    function test_spaceProgress_by_steps() {
        const space = { steps: [{ taskId: "a" }, { taskId: "b" }, { taskId: "c" }, { taskId: "d" }] };
        const done = { a: true, b: true };
        compare(Logic.spaceProgress(space, id => done[id] === true, []), 0.5);
    }

    function test_spaceProgress_without_steps() {
        compare(Logic.spaceProgress({ steps: [] }, () => false, [{ done: true }, { done: false }]), 0.5);
        compare(Logic.spaceProgress({ steps: [] }, () => false, []), 0);
    }

    function test_daysLeft() {
        const now = d(2026, 12, 12, 23, 0);
        compare(Logic.daysLeft(d(2026, 12, 19, 8), now), 7);
        compare(Logic.daysLeft(d(2026, 12, 12, 8), now), 0);
        compare(Logic.daysLeft(d(2026, 12, 10, 8), now), -2);
        compare(Logic.daysLeft(d(2027, 1, 4, 0, 30), now), 23);
        compare(Logic.daysLeft("not a date", now), null);
    }

    function test_distributeDue() {
        const days = Logic.distributeDue(3, d(2026, 12, 12), d(2026, 12, 18));
        compare(days, ["2026-12-12", "2026-12-15", "2026-12-18"]);
        compare(Logic.distributeDue(1, d(2026, 12, 12), d(2026, 12, 18)), ["2026-12-18"]);
        compare(Logic.distributeDue(0, d(2026, 12, 12), d(2026, 12, 18)), []);
        compare(Logic.distributeDue(2, d(2026, 12, 30), d(2027, 1, 2)), ["2026-12-30", "2027-01-02"]);
    }

    // ── events ──────────────────────────────────────────────────────────
    function test_nextUp_picks_ongoing_then_later() {
        const now = d(2026, 12, 12, 14, 10);
        const events = [
            { content: "allday", allDay: true, startDate: d(2026, 12, 12), endDate: d(2026, 12, 13) },
            { content: "past", startDate: d(2026, 12, 12, 9), endDate: d(2026, 12, 12, 10) },
            { content: "class", startDate: d(2026, 12, 12, 14), endDate: d(2026, 12, 12, 15, 30) },
            { content: "group", startDate: d(2026, 12, 12, 16), endDate: d(2026, 12, 12, 17) },
            { content: "gym", startDate: d(2026, 12, 12, 19, 30), endDate: d(2026, 12, 12, 20, 30) },
            { content: "late", startDate: d(2026, 12, 12, 21), endDate: d(2026, 12, 12, 22) },
            { content: "tomorrow", startDate: d(2026, 12, 13, 9), endDate: d(2026, 12, 13, 10) }
        ];
        const result = Logic.nextUp(events, now);
        compare(result.event.content, "class");
        compare(result.ongoing, true);
        compare(result.later.map(e => e.content), ["group", "gym"]);
    }

    function test_nextUp_excludes_and_empty() {
        const now = d(2026, 12, 12, 8);
        const events = [{ content: "bday", kind: "birthday", startDate: d(2026, 12, 12, 9), endDate: d(2026, 12, 12, 10) }];
        compare(Logic.nextUp(events, now, e => e.kind === "birthday").event, null);
        compare(Logic.nextUp(events, now).ongoing, false);
        compare(Logic.nextUp([], now).event, null);
    }

    // ── tasks ───────────────────────────────────────────────────────────
    function test_groupTasks() {
        const today = d(2026, 12, 11); // Friday
        const tasks = [
            { id: "o", done: false, due: d(2026, 12, 10) },
            { id: "t", done: false, due: d(2026, 12, 11, 23, 59) },
            { id: "w", done: false, due: d(2026, 12, 13) },
            { id: "l", done: false, due: d(2026, 12, 20) },
            { id: "u", done: false, due: null },
            { id: "dt", done: true, due: d(2026, 12, 11) },
            { id: "old", done: true, due: d(2026, 12, 1) }
        ];
        const monday = Logic.groupTasks(tasks, today, 1);
        compare(monday.overdue.map(t => t.id), ["o"]);
        compare(monday.today.map(t => t.id), ["t", "dt"]);
        compare(monday.week.map(t => t.id), ["w"]);
        compare(monday.later.map(t => t.id), ["l"]);
        compare(monday.undated.map(t => t.id), ["u"]);
        // A week starting on Sunday ends on Saturday: Sunday the 13th is later.
        const sunday = Logic.groupTasks(tasks, today, 0);
        compare(sunday.week.length, 0);
        compare(sunday.later.map(t => t.id), ["w", "l"]);
    }

    // ── focus ───────────────────────────────────────────────────────────
    function test_focusPlan() {
        compare(Logic.focusPlan(55, 1500, 300), { cycles: 2, focusMin: 25, breakMin: 5 });
        compare(Logic.focusPlan(60, 1500, 300).cycles, 2);
        compare(Logic.focusPlan(15, 1500, 300).focusMin, 15);
        compare(Logic.focusPlan(50, 1500, 300).cycles, 1);
        compare(Logic.focusPlan(90, 3000, 600), { cycles: 1, focusMin: 50, breakMin: 10 });
    }
}
