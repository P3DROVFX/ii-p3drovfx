import QtQuick
import QtTest
import "../../apps/services/study/StudyStore.js" as Store

TestCase {
    name: "StudyStore"

    function test_defaults_when_empty_or_missing() {
        const empty = Store.parse("");
        compare(empty.corrupt, false);
        compare(empty.data.version, 1);
        compare(empty.data.links.length, 0);
        compare(empty.data.ui.tasksView, "board");
    }

    function test_corrupt_file_falls_back() {
        const broken = Store.parse("{ not json");
        compare(broken.corrupt, true);
        compare(broken.data.spaces.length, 0);
        // Valid JSON of the wrong shape is not corrupt, just migrated to defaults.
        const wrong = Store.parse("[1, 2, 3]");
        compare(wrong.corrupt, false);
        compare(wrong.data.habits.length, 0);
    }

    function test_migrate_keeps_known_and_drops_broken() {
        const data = Store.migrate({
            ui: { tasksView: "nonsense", boardId: "bd_1" },
            boards: [{ id: "bd_1", name: "TCC", order: { doing: ["t1"] } }, { name: "no id" }],
            taskMeta: { t1: { status: "weird", subtasks: [{ text: "a" }, { text: "" }, "x"] } },
            spaces: [{ id: "sp_1", name: "Cálculo II", milestone: { kind: "exam", at: "2026-12-19T08:00" }, extra: 7 }, null],
            habits: [{ id: "hb_1", name: "Inglês", schedule: { byDay: ["MO", "XX"], durationMin: 999 }, log: { "2026-12-10": "done", "bad": "done", "2026-12-11": "skip" } }],
            focusSessions: [{ at: "2026-12-10T10:00", minutes: 25 }, { minutes: 25 }]
        });
        compare(data.ui.tasksView, "board");
        compare(data.ui.boardId, "bd_1");
        compare(data.boards.length, 1);
        compare(data.boards[0].columns.length, 4);
        compare(data.boards[0].order.doing, ["t1"]);
        compare(data.boards[0].order.todo, []);
        compare(data.taskMeta.t1.status, "todo");
        compare(data.taskMeta.t1.subtasks.length, 1);
        compare(data.spaces.length, 1);
        compare(data.spaces[0].extra, 7);
        compare(data.spaces[0].milestone.kind, "exam");
        compare(data.habits[0].schedule.byDay, ["MO"]);
        compare(data.habits[0].schedule.durationMin, 180);
        compare(Object.keys(data.habits[0].log), ["2026-12-10"]);
        compare(data.focusSessions.length, 1);
    }

    function test_links_dedupe_reversed_and_invalid() {
        const links = Store.dedupeLinks([
            { id: "ln_1", a: { type: "task", id: "t1" }, b: { type: "event", id: "uid:x" } },
            { id: "ln_2", a: { type: "event", id: "uid:x" }, b: { type: "task", id: "t1" } },
            { id: "ln_3", a: { type: "task", id: "t1" }, b: { type: "task", id: "t1" } },
            { id: "ln_4", a: { type: "bogus", id: "1" }, b: { type: "task", id: "t1" } },
            { id: "ln_5", a: { type: "task", id: "t1" }, b: { type: "note", id: "n1" } }
        ]);
        compare(links.map(l => l.id), ["ln_1", "ln_5"]);
    }

    function test_linksOf_both_directions() {
        const links = Store.dedupeLinks([
            { id: "ln_1", a: { type: "task", id: "t1" }, b: { type: "event", id: "uid:x" } },
            { id: "ln_2", a: { type: "space", id: "sp_1" }, b: { type: "task", id: "t1" } }
        ]);
        const index = Store.buildIndex(links);
        const ofTask = Store.linksOf(index, { type: "task", id: "t1" }).map(Store.keyOf).sort();
        compare(ofTask, ["event:uid:x", "space:sp_1"]);
        compare(Store.linksOf(index, { type: "event", id: "uid:x" }).map(Store.keyOf), ["task:t1"]);
        compare(Store.linksOf(index, { type: "note", id: "none" }).length, 0);
    }

    function test_event_uid_domain_and_occurrence() {
        compare(Store.parseEventId("uid:ii-123@local"), { uid: "ii-123@local", recurrenceId: "" });
        compare(Store.parseEventId("uid:a@google.com@2026-12-12T14:00:00"),
            { uid: "a@google.com", recurrenceId: "2026-12-12T14:00:00" });
    }

    function test_custom_categories_and_date_view() {
        for (const view of ["date", "byDate"]) {
            const data = Store.migrate({ ui: { tasksView: view }, habits: [{ id: "h", category: "Team" }],
                spaces: [{ id: "s", milestone: { kind: "custom", title: "Launch" } }] });
            compare(data.ui.tasksView, "date");
            compare(data.habits[0].category, "Team");
            compare(data.spaces[0].milestone.title, "Launch");
            compare(data.spaces[0].milestone.kind, "custom");
        }
    }

    function test_keys_round_trip() {
        compare(Store.refFromKey("event:uid:abc@2026-12-12T14:00:00"), { type: "event", id: "uid:abc@2026-12-12T14:00:00" });
        compare(Store.edgeKey({ type: "task", id: "a" }, { type: "note", id: "b" }),
            Store.edgeKey({ type: "note", id: "b" }, { type: "task", id: "a" }));
    }

    function test_newId_shape() {
        const id = Store.newId("sp", 1765500000000, () => 0.5);
        verify(/^sp_[0-9a-z]+$/.test(id));
        compare(id.slice(-4), "iiii");
    }
}
