import QtQuick
import QtTest
import "../../services/dates/SpecialDatesLogic.js" as Logic

TestCase {
    name: "SpecialDatesLogic"

    function entry(fields) {
        return Logic.normalize(Object.assign({ id: "a", kind: "countdown", title: "X", date: "2026-12-25" }, fields));
    }

    function test_parse() {
        compare(Logic.parse("2026-02-29"), null);
        compare(Logic.parse("2026-13-01"), null);
        compare(Logic.parse("--02-29").day, 29);
        compare(Logic.parse("--02-29").year, 0);
        compare(Logic.parse("1990-05-01").year, 1990);
    }

    function test_normalize() {
        compare(entry({ title: "  " }), null);
        compare(entry({ date: "soon" }), null);
        compare(entry({ kind: "party" }).kind, "countdown");
        compare(entry({ remind: [7, 0, 7, -1, "x"] }).remind.join(), "0,7");
        compare(entry({}).remind.join(), "0");
        compare(entry({ remind: [] }).remind.length, 0);
        // No year means it can only repeat.
        verify(entry({ date: "--12-25" }).yearly);
        verify(entry({ kind: "birthday" }).yearly);
    }

    function test_next_once() {
        const trip = entry({});
        compare(Logic.key(Logic.next(trip, new Date(2026, 11, 25, 23))), "2026-12-25");
        compare(Logic.next(trip, new Date(2026, 11, 26)), null);
    }

    function test_next_yearly() {
        const ana = entry({ kind: "birthday", date: "1996-02-29" });
        compare(Logic.key(Logic.next(ana, new Date(2027, 0, 1))), "2027-02-28");
        compare(Logic.key(Logic.next(ana, new Date(2027, 2, 1))), "2028-02-29");
        compare(Logic.years(ana, new Date(2028, 1, 29)), 32);
        compare(Logic.years(entry({ kind: "birthday", date: "--03-01" }), new Date(2028, 2, 1)), -1);
        // A yearly date that has not started yet waits for its first year.
        compare(Logic.key(Logic.next(entry({ yearly: true, date: "2030-01-10" }), new Date(2026, 5, 1))), "2030-01-10");
    }

    function test_occurs() {
        const ana = entry({ kind: "birthday", date: "1996-02-29" });
        verify(Logic.occursOn(ana, new Date(2027, 1, 28)));
        verify(!Logic.occursOn(ana, new Date(2028, 1, 28)));
        verify(!Logic.occursOn(ana, new Date(1995, 1, 28)));
        verify(!Logic.occursOn(entry({}), new Date(2027, 11, 25)));
    }

    function test_upcoming_and_reminders() {
        const list = [entry({}), entry({ id: "b", title: "B", kind: "birthday", date: "2000-12-30", remind: [0, 7] }), entry({ id: "c", date: "2020-01-01" })];
        const next = Logic.upcoming(list, new Date(2026, 11, 23, 18));
        compare(next.map(item => item.entry.id + item.days).join(), "a2,b7");
        const due = Logic.remindersOn(list, new Date(2026, 11, 23));
        compare(due.length, 1);
        compare(due[0].entry.id + due[0].days + ":" + due[0].years, "b7:26");
    }

    function test_contacts() {
        const known = Logic.fromContact({ id: "7", displayName: "Ana", birthday: { year: 1990, month: 5, day: 3 } });
        compare(known.date, "1990-05-03");
        compare(known.id, "contact:7");
        compare(Logic.fromContact({ id: "7", displayName: "Ana", birthday: { month: 5, day: 3 } }).date, "--05-03");
        compare(Logic.fromContact({ id: "7", displayName: "Ana", birthday: null }), null);
        compare(Logic.fromContact({ id: "7", nameless: true, displayName: "1", birthday: { month: 5, day: 3 } }), null);
    }

    function test_legacy() {
        const list = Logic.fromLegacy([{ title: "Trip", date: "2027-06-06", yearly: false }, { title: "Bad", date: "" }]);
        compare(list.length, 1);
        compare(list[0].id + list[0].title, "legacy-0Trip");
    }
}
