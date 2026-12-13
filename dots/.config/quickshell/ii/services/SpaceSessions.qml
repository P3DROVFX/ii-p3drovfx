pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs
import qs.services
import qs.modules.common
import "../modules/common/functions/SpaceSession.js" as Session

// Runtime belongs to the shell. Only an explicit start launches applications.
Singleton {
    id: root
    readonly property var current: Persistent.states.timer.spaceSession
    readonly property bool running: !!root.current && !root.current.end
    readonly property string ownedTimer: TimerService.focusSession?.spaceSessionId ?? ""

    function start(payload) {
        if (!Persistent.ready || root.current) return "busy";
        let data;
        try { data = JSON.parse(payload); } catch (_) { return "invalid"; }
        const p = data?.preferences;
        if (!Session.validId(data?.spaceId) || !Session.valid(p) || !Array.isArray(data.done) || !Array.isArray(data.tasks)) return "invalid";
        if (p.pomodoro && (TimerService.pomodoroRunning || TimerService.focusSessionActive)) return "timer";
        const id = "session_" + Date.now();
        Persistent.states.timer.spaceSession = {
            id, spaceId: data.spaceId, name: String(data.name), start: Date.now(),
            taskIds: data.tasks, alreadyDone: data.done, dnd: !!p.dnd, profile: p.profile, notes: p.notes, pomodoro: !!p.pomodoro
        };
        if (p.pomodoro)
            TimerService.startFocusSession(String(data.name), p.minutes * 60, TimerService.breakTime, 1,
                { type: "space", id: data.spaceId }, id);
        if (p.workspace) Hyprland.dispatch("hl.dsp.focus({workspace = " + p.workspace + "})");
        launch.preferences = p;
        launch.sessionId = id;
        launch.restart();
        return "ok";
    }

    Timer {
        id: launch
        property var preferences
        property string sessionId
        interval: 320
        onTriggered: {
            if (!root.running || root.current.id !== sessionId) return;
            const p = preferences;
            if (p.files) GlobalStates.openFileManagerApp("ii-workspace://" + p.files);
            if (p.project) Quickshell.execDetached(["code", "--new-window", p.project]);
            for (const url of p.tabs) Qt.openUrlExternally(url);
            if (p.notes.length) GlobalStates.openNotes("focus_" + sessionId);
            preferences = null;
        }
    }

    function finish(id, showCalendar) {
        if (!root.running || root.current.id !== id) return "stale";
        const ids = new Set(root.current.taskIds ?? []);
        const members = StudyAutomations.graph.members;
        for (const key in members)
            if (members[key].has(root.current.spaceId)) ids.add(key);
        const tasks = Array.from(Todo.list).filter(t => ids.has(t.id));
        const summary = Session.summary(root.current, tasks, Date.now());
        Persistent.states.timer.spaceSession = Object.assign({}, root.current, summary);
        if (root.ownedTimer === id) TimerService.resetPomodoro();
        if (showCalendar) GlobalStates.openCalendarDashboard("openSpace", root.current.spaceId);
        return "ok";
    }

    // Natural completion, reset or replacement of our own Pomodoro.
    onOwnedTimerChanged: reconcile.restart()
    Component.onCompleted: reconcile.restart()
    onRunningChanged: reconcile.restart()
    Timer {
        id: reconcile
        interval: 250
        onTriggered: {
            if (Persistent.ready && root.running && root.current.pomodoro && root.current.id !== root.ownedTimer)
                root.finish(root.current.id, true);
        }
    }

    IpcHandler {
        target: "spaceSession"
        function start(payload: string): string { return root.start(payload); }
        function finish(id: string): string { return root.finish(id, true); }
        function finishHere(id: string): string { return root.finish(id, false); }
        function acknowledge(id: string): string {
            if (!root.current?.end || root.current.id !== id) return "stale";
            Persistent.states.timer.spaceSession = null;
            return "ok";
        }
    }
}
