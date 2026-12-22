pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common

/**
 * The Programs app's state: the list, the removal plan of the open program and the removal
 * itself. Everything it knows comes from scripts/programs/programs.py; no process runs
 * while the app is idle.
 */
Singleton {
    id: root

    readonly property string script: `${Directories.scriptPath}/programs/programs.py`

    property var programs: []
    property bool loading: true
    property bool failed: false
    /// "rpm", "pacman", "apt" or "portage": what this system installs packages with.
    property string manager: ""

    // ── The open program ────────────────────────────────────────────────
    property string selectedKey: ""
    readonly property var selected: root.programs.find(p => p.key === root.selectedKey) ?? null
    /// What removing `selected` would do; null while it is being worked out.
    property var plan: null

    // ── The removal ─────────────────────────────────────────────────────
    property string removingKey: ""
    readonly property bool busy: root.removingKey.length > 0
    property string step: ""

    /// { ok, blocked, detail, handoff, freed, kept } of a finished removal.
    signal finished(var program, var result)
    signal loaded()

    function refresh(): void {
        if (listProc.running)
            return;
        root.loading = true;
        root.failed = false;
        listProc.running = true;
    }

    function select(key: string): void {
        root.selectedKey = key;
        root.requestPlan();
    }

    function requestPlan(): void {
        root.plan = null;
        // A plan still running for another program is asked again when it ends.
        if (root.selectedKey.length === 0 || planProc.running)
            return;
        planProc.key = root.selectedKey;
        planProc.running = true;
    }

    function byDesktopId(id: string): var {
        const wanted = id.replace(/\.desktop$/, "").toLowerCase();
        return root.programs.find(p => p.desktopIds.some(d => d.toLowerCase() === wanted)) ?? null;
    }

    function uninstall(program: var, leftovers: var): void {
        if (root.busy || !root.plan || root.plan.key !== program.key || root.plan.blocked)
            return;
        const command = ["python3", root.script, "uninstall", program.key, "--token", root.plan.token];
        for (const path of leftovers)
            command.push("--leftover", path);
        root.step = "remove";
        root.removingKey = program.key;
        removeProc.program = program;
        removeProc.result = null;
        removeProc.command = command;
        removeProc.running = true;
    }

    function parse(line: string): var {
        try {
            return JSON.parse(line);
        } catch (e) {
            console.warn("[Programs] unreadable answer:", line.slice(0, 200));
            return null;
        }
    }

    Component.onCompleted: root.refresh()

    Process {
        id: listProc
        command: ["python3", root.script, "list"]
        environment: ({ II_PROGRAMS_LANG: Translation.languageCode })
        stdout: SplitParser {
            onRead: line => {
                const answer = root.parse(line);
                if (answer?.type === "programs") {
                    root.manager = answer.manager;
                    root.programs = answer.programs;
                    root.loading = false;
                    root.loaded();
                } else if (answer?.type === "sizes" && Object.keys(answer.sizes).length > 0) {
                    root.programs = root.programs.map(p => answer.sizes[p.key] ? Object.assign({}, p, { size: answer.sizes[p.key] }) : p);
                }
            }
        }
        stderr: SplitParser {
            onRead: line => console.warn("[Programs]", line)
        }
        onExited: code => {
            root.failed = code !== 0;
            root.loading = false;
        }
    }

    Process {
        id: planProc
        property string key: ""
        property var answer: null
        command: ["python3", root.script, "plan", planProc.key]
        stdout: SplitParser {
            onRead: line => planProc.answer = root.parse(line)
        }
        onExited: {
            const answer = planProc.answer;
            planProc.answer = null;
            if (planProc.key !== root.selectedKey) {
                root.requestPlan();
                return;
            }
            root.plan = answer?.type === "plan" ? answer
                : { key: planProc.key, blocked: answer?.blocked ?? "error", detail: "", removes: [], files: [], leftovers: [] };
        }
    }

    Process {
        id: removeProc
        property var program: null
        property var result: null
        stdout: SplitParser {
            onRead: line => {
                const answer = root.parse(line);
                if (answer?.type === "step")
                    root.step = answer.step;
                else if (answer?.type === "done")
                    removeProc.result = answer;
            }
        }
        onExited: {
            const result = removeProc.result ?? { ok: false, blocked: "error", detail: "" };
            root.removingKey = "";
            root.step = "";
            root.finished(removeProc.program, result);
            root.refresh();
            if (!result.ok)
                root.requestPlan();
        }
    }
}
