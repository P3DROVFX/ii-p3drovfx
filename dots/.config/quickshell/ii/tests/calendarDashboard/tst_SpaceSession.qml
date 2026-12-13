import QtQuick
import QtTest
import "../../modules/common/functions/SpaceSession.js" as Session
import "../../apps/services/study/StudyStore.js" as Store

TestCase {
    name: "SpaceSession"
    function preferences() {
        return { files: "ws-1", notes: ["nt_1"], workspace: 3, project: "/home/test/My Project",
            profile: "quiet", pomodoro: true, minutes: 25, tabs: ["https://example.org"] };
    }
    function test_launch_inputs() {
        verify(Session.valid(preferences()));
        for (const patch of [{ workspace: 101 }, { workspace: -2 }, { minutes: 0 }, { project: "--help" },
                { files: "../file" }, { notes: ["bad id"] }, { tabs: ["file:///tmp/demo"] }, { profile: "other" }])
            verify(!Session.valid(Object.assign(preferences(), patch)));
        compare(Session.urls(" https://example.org\nhttps://example.org  https://example.com "), ["https://example.org", "https://example.com"]);
    }
    function test_completed_only_during_session() {
        const s = Session.summary({ id: "s", start: 500, alreadyDone: ["a"] }, [
            { id: "a", done: true, content: "Before" }, { id: "b", done: false, content: "Open" },
            { id: "c", done: true, content: "New" }], 120500);
        compare(s.completed, ["New"]);
        compare(s.minutes, 2);
    }
    function test_per_space() {
        const data = Store.migrate({ spaces: [{ id: "one", sessionPreferences: preferences(), sessionHistory: [{ result: "Done" }] }, { id: "two" }] });
        compare(data.spaces[0].sessionPreferences, preferences());
        compare(data.spaces[0].sessionHistory[0].result, "Done");
        verify(!data.spaces[1].sessionPreferences);
    }
}
