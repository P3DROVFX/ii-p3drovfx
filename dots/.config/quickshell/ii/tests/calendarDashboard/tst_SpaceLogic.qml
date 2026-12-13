import QtQuick
import QtTest
import "../../modules/common/functions/SpaceLogic.js" as Logic
import "../../apps/services/study/StudyStore.js" as Store

TestCase {
    name: "SpaceLogic"

    function graph() {
        return Logic.index(Store.migrate({
            spaces: [
                { id: "one", modeIds: ["study"], notebookId: "b", steps: [{ id: "step", taskId: "task", eventKey: "uid:step" }], milestone: { eventKey: "uid:goal" } },
                { id: "two", modeIds: ["work"] },
                { id: "old", archived: true, modeIds: ["old"] }
            ],
            links: [
                { a: { type: "event", id: "uid:x" }, b: { type: "task", id: "task" } },
                { b: { type: "event", id: "uid:x" }, a: { type: "space", id: "two" } },
                { a: { type: "event", id: "uid:x" }, b: { type: "space", id: "old" } },
                { a: { type: "event", id: "uid:x" }, b: { type: "focus", id: "task:task" } }
            ],
            eventSettings: {
                "uid:x": { modeIds: ["study", "quiet"], focus: { focusMin: 20, breakMin: 5, cycles: 3, notifyOnly: true, skipAt: 0 } },
                "uid:y": { modeIds: ["work"] }
            }
        }));
    }

    function test_membership() {
        const g = graph();
        compare(g.spaces.one.notebookId, "b");
        compare(Logic.modeIds(g, "x"), ["study", "work", "quiet"]);
        compare(Logic.modeIds(g, "goal"), ["study"]);
        compare(Logic.modeIds(g, "step"), ["study"]);
        compare(Logic.modeIds(g, "y"), ["work"]);
    }

    function test_overlap_and_end() {
        const events = [{ uid:"x", startDate:new Date(1), endDate:new Date(3) },
                        { uid:"y", startDate:new Date(2), endDate:new Date(4) }];
        compare(Logic.runningModes(graph(), events, new Date(2)), ["study", "quiet", "work"]);
        compare(Logic.runningModes(graph(), events, new Date(3)), ["work"]);
        compare(Logic.runningModes(graph(), events, new Date(4)), []);
        events[0].status = "CANCELLED";
        compare(Logic.runningModes(graph(), events, new Date(1)), []);
    }

    function test_plan() {
        const event = { uid:"x", startDate:new Date(0), endDate:new Date(45 * 60000) };
        const plan = Logic.focusPlan(graph(), event, 25, 5);
        compare(plan.owner.id, "task");
        compare(plan.cycles, 2);
        verify(plan.notifyOnly && plan.skipped);
        event.startDate = new Date(60000);
        verify(!Logic.focusPlan(graph(), event, 25, 5).skipped);
        event.allDay = true;
        compare(Logic.focusPlan(graph(), event, 25, 5), null);
    }
}
