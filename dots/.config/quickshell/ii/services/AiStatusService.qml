pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import qs.modules.common.functions
import qs
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property var cliAgents: []
    property var agents: []
    readonly property bool hasActiveAgents: agents.length > 0
    readonly property var primaryAgent: hasActiveAgents ? agents[0] : null
    readonly property int agentCount: agents.length

    property int _internalStartTime: 0

    // Wall clock in seconds, and the only thing that moves while an agent works.
    // `agents` used to be rebuilt every second just to carry a new runtime; because the
    // island keys its Repeater off that array, every widget was destroyed and recreated
    // once a second, which restarted their entry animations and their internal state.
    // Consumers now render `runtimeFor(agent)` against this tick instead.
    property int nowSeconds: Math.floor(Date.now() / 1000)

    // Live token counts for the built-in chat. Kept out of `agents` so a streaming
    // response does not count as a change to the agent set.
    readonly property int internalTokensIn: (typeof Ai !== "undefined" && Ai.tokenCount.input > 0) ? Ai.tokenCount.input : 0
    readonly property int internalTokensOut: (typeof Ai !== "undefined" && Ai.tokenCount.output > 0) ? Ai.tokenCount.output : 0

    /**
     * Go to where an agent is running: its terminal's window, on whatever workspace
     * that is. Only a CLI has one - the built-in chat has no process - and the return
     * value says whether there was anywhere to go.
     */
    function focusAgent(agent): bool {
        const pid = agent?.pid ?? 0;
        if (pid <= 0)
            return false;
        const hints = [agent.name ?? "", (agent.cwd ?? "").split("/").pop()].filter(hint => hint !== "");
        Quickshell.execDetached(["python3", `${Directories.scriptPath}/ai/focus_agent_window.py`,
            String(pid)].concat(hints));
        return true;
    }

    /** Whether there is anywhere to go for an agent, and going there. */
    function canOpen(agent): bool {
        return agent?.source === "internal" || (agent?.pid ?? 0) > 0;
    }
    function openAgent(agent): void {
        if (!root.focusAgent(agent) && agent?.source === "internal")
            AiAttentionService.open("sidebar");
    }
    function openLabel(agent): string {
        if (agent?.requiresAttention === true)
            return agent.state === "needsAction" ? Translation.tr("Review") : Translation.tr("Reply");
        return agent?.source === "internal" ? Translation.tr("Open chat")
            : agent?.source === "desktop" ? Translation.tr("Open app") : Translation.tr("Go to terminal");
    }

    readonly property var busyStates: ["working", "thinking", "streaming", "tool", "compacting", "running"]
    function isBusy(agent): bool {
        return agent?.requiresAttention !== true && root.busyStates.indexOf(agent?.state ?? "") !== -1;
    }
    function iconFor(agent): string {
        const name = agent?.icon || "google-gemini-symbolic.svg";
        return name.endsWith(".svg") ? name : name + ".svg";
    }
    /** The project it works on, which tells two sessions apart; its own name without one. */
    function placeOf(agent): string {
        const folder = String(agent?.cwd ?? "").split("/").filter(part => part !== "").pop() ?? "";
        return folder !== "" ? folder : (agent?.name || Translation.tr("AI Agent"));
    }
    /** Everything else known about it, on one line. */
    function detailsOf(agent): string {
        const metrics = root.metricsFor(agent);
        const place = root.placeOf(agent), name = agent?.name || Translation.tr("AI Agent");
        const context = root.formatTokens(metrics.tokensIn), out = root.formatTokens(metrics.tokensOut);
        return [name, place !== name ? place : "", metrics.model,
            context !== "" ? Translation.tr("%1 ctx").arg(context) : "",
            out !== "" ? Translation.tr("%1 out").arg(out) : ""].filter(part => part !== "").join("  ·  ");
    }
    function clockText(seconds): string {
        const pad = value => String(value).padStart(2, "0");
        const total = Math.max(0, seconds || 0), hours = Math.floor(total / 3600);
        return (hours > 0 ? hours + ":" + pad(Math.floor(total / 60) % 60) : pad(Math.floor(total / 60))) + ":" + pad(total % 60);
    }

    /** A tool call as what it is for; the tool's own name only when that says more. */
    function toolLabel(tool): string {
        switch (tool) {
        case "Bash": case "BashOutput": case "KillShell":
        case "run_command": case "shell": case "exec_command": case "command_status":
            return Translation.tr("Running a command");
        case "Read": case "NotebookRead":
        case "read_file": case "view_file": case "view_file_outline": case "view_code_item":
            return Translation.tr("Reading files");
        case "Grep": case "Glob": case "LS":
        case "grep_search": case "find_by_name": case "list_dir":
            return Translation.tr("Searching files");
        case "Edit": case "MultiEdit": case "Write": case "NotebookEdit":
        case "edit_file": case "write_file": case "write_to_file":
        case "replace_file_content": case "multi_replace_file_content": case "apply_patch":
            return Translation.tr("Editing files");
        case "WebSearch": case "WebFetch":
        case "search_web": case "read_url_content":
            return Translation.tr("Searching the web");
        case "Task": case "Agent": case "invoke_subagent":
            return Translation.tr("Running subagents");
        case "AskUserQuestion": case "ask_question":
            return Translation.tr("Waiting for your answer");
        case "":
            return Translation.tr("Running a tool");
        }
        // mcp__server__tool
        const name = tool.startsWith("mcp__") ? tool.split("__")[1].replace(/^claude_ai_/, "").replace(/_/g, " ") : tool;
        return Translation.tr("Running %1").arg(name);
    }

    /** Specific file, command or pattern the agent is touching right now (or just touched). */
    function toolDetailFor(agent): string {
        if (!agent)
            return "";
        const pending = root.pendingRequestFor(agent);
        if (pending && pending.detail)
            return String(pending.detail);
        const metrics = root.metricsFor(agent);
        if (metrics.toolDetail)
            return String(metrics.toolDetail);
        if ((agent.state === "working" || agent.state === "thinking") && metrics.lastToolDetail) {
            return Translation.tr("Last: %1").arg(metrics.lastToolDetail);
        }
        return "";
    }

    // Track requests already answered from the UI so buttons update immediately before
    // the next monitor sample arrives.
    property var _answeredRequests: ({})

    function pendingRequestFor(agent) {
        const pending = agent?.pendingRequest;
        if (!pending || !pending.id)
            return null;
        if (root._answeredRequests[pending.id])
            return null;
        return pending;
    }

    function respondToRequest(agent, action, answers): bool {
        const pending = root.pendingRequestFor(agent);
        if (!pending)
            return false;
        const reqId = String(pending.id);
        const next = Object.assign({}, root._answeredRequests);
        next[reqId] = true;
        root._answeredRequests = next;

        const args = ["python3", `${Directories.scriptPath}/ai/ai_status_respond.py`, reqId, String(action)];
        if (answers && typeof answers === "object")
            args.push(JSON.stringify(answers));
        Quickshell.execDetached(args);

        if (action === "terminal")
            root.openAgent(agent);
        return true;
    }

    /**
     * What an agent is doing, in words.
     *
     * The island used to show a name and a clock and nothing else, so "thinking",
     * "running a command", "waiting for you to answer" and "finished" all looked
     * identical. The CLI reports these through its hooks; the built-in chat reports the
     * same vocabulary, so one function covers both.
     */
    function statusLabel(agent) {
        if (!agent)
            return "";
        const tool = agent.tool ?? "";
        switch (agent.state) {
        case "working":
            return Translation.tr("Working");
        case "thinking":
            return Translation.tr("Thinking");
        case "streaming":
            return Translation.tr("Answering");
        case "tool":
            return root.toolLabel(tool);
        case "asking":
            return Translation.tr("Waiting for your answer");
        case "needsAction":
            return Translation.tr("Needs your approval");
        case "compacting":
            return Translation.tr("Compacting");
        case "interrupted":
            return Translation.tr("Interrupted");
        case "done":
            return Translation.tr("Done");
        case "waitingInput":
            return Translation.tr("Waiting for you");
        case "running":
            // The CPU fallback knows only that something is happening.
            return Translation.tr("Working");
        }
        return Translation.tr("Active");
    }

    /** A token count at a glance: three significant figures at most, never a wall. */
    function formatTokens(count) {
        const value = count ?? 0;
        if (value <= 0)
            return "";
        if (value < 1000)
            return String(value);
        if (value < 1000000)
            return (value / 1000).toFixed(value < 10000 ? 1 : 0) + "k";
        return (value / 1000000).toFixed(1) + "M";
    }

    function runtimeFor(agent) {
        if (!agent)
            return 0;
        const startedAt = agent.startedAtEpoch ?? 0;
        if (startedAt > 0)
            return Math.max(0, root.nowSeconds - startedAt);
        return agent.runtime ?? 0;
    }

    // What the island actually distinguishes. Runtime and token counts are excluded on
    // purpose: they change constantly and would defeat the whole point.
    function agentsSignature(list) {
        return list.map(agent => [
            agent.id, agent.state, agent.tool ?? "", agent.requiresAttention === true, agent.name,
            agent.announce === true, agent.pendingRequest?.id ?? ""
        ].join(":")).join("|");
    }

    property string _agentsSignature: ""

    /**
     * The numbers that move while an agent works, keyed by agent id.
     *
     * Kept out of `agents` deliberately. That array is only reassigned when the *set*
     * changes, because the island keys a Repeater off it and a new array rebuilds every
     * delegate; token counts change several times a turn and would do exactly that. The
     * presentations read these through `metricsFor()` instead, so a growing count
     * repaints a label and nothing else.
     */
    property var agentMetrics: ({})

    readonly property var emptyMetrics: ({
        tokensIn: 0, tokensOut: 0, model: "", tool: "", cwd: "",
        toolDetail: "", lastTool: "", lastToolDetail: ""
    })

    function metricsFor(agent) {
        if (!agent || !agent.id)
            return root.emptyMetrics;
        return root.agentMetrics[agent.id] ?? root.emptyMetrics;
    }

    function updateMetrics(list) {
        const next = {};
        for (let i = 0; i < list.length; i++) {
            const agent = list[i];
            next[agent.id] = {
                tokensIn: agent.tokensIn ?? 0,
                tokensOut: agent.tokensOut ?? 0,
                model: agent.model ?? "",
                tool: agent.tool ?? "",
                cwd: agent.cwd ?? "",
                toolDetail: agent.toolDetail ?? "",
                lastTool: agent.lastTool ?? "",
                lastToolDetail: agent.lastToolDetail ?? ""
            };
        }
        root.agentMetrics = next;
    }

    // Monitor for CLI AI agents
    Process {
        id: monitorProc
        running: Config.ready && (!Config.options?.bar?.floatingNotch?.disableAiStatus)
        command: ProcUtils.pdeath(["python3", Quickshell.shellPath("services/ai_status_monitor.py")])

        stdout: SplitParser {
            onRead: line => {
                if (!line || line.length === 0)
                    return;
                try {
                    let data = JSON.parse(line);
                    if (data && Array.isArray(data.agents)) {
                        root.cliAgents = data.agents;
                        root.updateCombinedAgents();
                    }
                } catch (e) {
                    console.warn("[AiStatusService] JSON parse error:", e.message);
                }
            }
        }
    }

    // Monitor internal built-in Ai service activity
    readonly property bool internalAiActive: AiAttentionService.active

    onInternalAiActiveChanged: {
        if (internalAiActive) {
            root._internalStartTime = Math.floor(Date.now() / 1000);
        } else {
            root._internalStartTime = 0;
        }
        root.updateCombinedAgents();
    }

    // A session resting on a finished turn shows a stopped clock, and can sit there for
    // hours; only a turn that is still running has anything to count.
    readonly property bool hasRunningClock: agents.some(agent => (agent.startedAtEpoch ?? 0) > 0)

    Timer {
        id: ticker
        interval: 1000
        repeat: true
        triggeredOnStart: true
        running: root.hasRunningClock
        onTriggered: root.nowSeconds = Math.floor(Date.now() / 1000)
    }

    function updateCombinedAgents() {
        let list = [];

        // 1. Internal built-in AI agent (if active)
        if (root.internalAiActive && typeof Ai !== "undefined") {
            let lastId = Ai.messageIDs[Ai.messageIDs.length - 1];
            let msg = Ai.messageByID[lastId];
            let nowSecs = Math.floor(Date.now() / 1000);
            let runtime = root._internalStartTime > 0 ? (nowSecs - root._internalStartTime) : 0;
            const attention = AiAttentionService.snapshot();

            list.push({
                "id": "internal_ai",
                "pid": 0,
                "name": "ii AI Chat",
                "icon": "google-gemini-symbolic",
                "color": Appearance.colors.colPrimary,
                "runtime": runtime,
                "startedAtEpoch": root._internalStartTime,
                "state": attention.needsAction ? "needsAction" : ((msg && msg.thinking) ? "thinking" : "working"),
                "tool": "",
                "priority": attention.needsAction ? 0 : 10,
                "requiresAttention": attention.needsAction,
                "deepLink": attention.deepLink,
                "source": "internal",
                "model": Ai.currentModelEntry?.title || "built-in",
                "tokensIn": Ai.tokenCount.input > 0 ? Ai.tokenCount.input : 0,
                "tokensOut": Ai.tokenCount.output > 0 ? Ai.tokenCount.output : 0
            });
        }

        // 2. Add CLI agents
        for (let i = 0; i < root.cliAgents.length; i++) {
            list.push(root.cliAgents[i]);
        }

        list.sort((left, right) => Number(left.priority ?? 20) - Number(right.priority ?? 20));

        // Always, even when the set is unchanged: this is the channel the live numbers
        // travel on.
        root.updateMetrics(list);

        const signature = root.agentsSignature(list);
        if (signature === root._agentsSignature)
            return;
        root._agentsSignature = signature;
        root.agents = list;
    }
}
