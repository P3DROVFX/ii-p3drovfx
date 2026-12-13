pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions

/**
 * TickTick API integration service.
 * Uses the TickTick Open API v1 to sync tasks.
 * Credentials are loaded from .env file in the shell root.
 */
Singleton {
    id: root

    // ── State ─────────────────────────────────────────────────────
    property bool available: root.accessToken.length > 0
    // TickTick can also serve the AI contract, but the normal task refresh
    // should not run when the user selected Local or Google Tasks.
    readonly property bool selectedProvider: Config.options?.todo?.provider === "ticktick"
    property bool syncing: false
    property var tasks: []
    property string inboxProjectId: "inbox"
    // Why the last request failed, empty when it did not. The service used to
    // log "Task created." whatever came back, including an expired token.
    property string lastError: ""

    /** Emitted with the id TickTick assigned, so a caller can point at it. */
    signal taskCreated(string taskId, string title)
    signal requestFailed(string operation, string reason)
    signal taskUpdated(var task)
    /** Correlated provider contract used by the AI adapter. */
    signal aiOperationFinished(string operationId, string operation, bool ok, var data, string error)

    // ── Credentials (loaded from .env) ────────────────────────────
    property string clientId: ""
    property string clientSecret: ""
    property string accessToken: ""

    property bool _envLoading: false
    property bool _envLoaded: false

    readonly property string apiBase: "https://api.ticktick.com/open/v1"
    readonly property string envPath: Quickshell.shellPath(".env")
    readonly property string helperPath: FileUtils.trimFileProtocol(Quickshell.shellPath("scripts/ticktick/api.py"))

    // ── Refresh interval (5 minutes by default) ──────────────────
    readonly property int refreshInterval: Math.max(1, Config.options?.todo?.refreshIntervalMinutes ?? 5) * 60 * 1000

    // ── Public API ────────────────────────────────────────────────

    /**
     * Sends one request to the helper.
     *
     * The token and every field travel as JSON on the helper's stdin. Nothing
     * is interpolated into a command line: a task title is data, and a title
     * with an apostrophe in it — or a semicolon, which is the same bug with a
     * worse ending — has to stay data all the way to the API.
     */
    function send(process, payload) {
        if (!root.available) {
            root.lastError = qsTr("TickTick is not connected.");
            return false;
        }
        if (process.running) {
            root.lastError = qsTr("That request is already running.");
            return false;
        }
        process.running = true;
        process.write(JSON.stringify(Object.assign({
            token: root.accessToken,
            projectId: root.inboxProjectId
        }, payload)) + "\n");
        return true;
    }

    function refresh() {
        if (!root.available || root.syncing || fetchTasksProcess.running)
            return;
        root.syncing = true;
        root.fetchTasksFromInbox();
    }

    function fetchTasksFromInbox() {
        if (!root.send(fetchTasksProcess, { op: "list" }))
            root.syncing = false;
    }

    function createTask(title, extra = null, created = null) {
        const started = root.send(createTaskProcess, Object.assign({
            op: "create",
            title: String(title ?? "")
        }, extra ?? ({})));
        if (started)
            createTaskProcess.createdCallback = created;
        return started;
    }

    function setTaskDone(task, done) {
        if (!task || !task.id)
            return;

        if (done) {
            root.completeTask(task.id, task.containerId || task.projectId);
            return;
        }

        root.refresh();
    }

    function completeTask(taskId, projectId) {
        return root.send(completeTaskProcess, {
            op: "complete",
            taskId: String(taskId ?? ""),
            projectId: projectId || root.inboxProjectId
        });
    }

    function deleteTask(taskOrId, projectId) {
        const taskId = typeof taskOrId === "object" ? taskOrId?.id : taskOrId;
        const resolvedProjectId = (typeof taskOrId === "object"
            ? (taskOrId?.containerId || taskOrId?.projectId)
            : projectId) || root.inboxProjectId;
        if (!taskId)
            return false;
        return root.send(deleteTaskProcess, {
            op: "delete",
            taskId: String(taskId ?? ""),
            projectId: resolvedProjectId
        });
    }

    /** TickTick's Open API priority scale is 0 none / 1 low / 3 medium / 5 high. */
    function _clampPriority(value) {
        const raw = Number(value) || 0;
        return raw <= 0 ? 0 : (raw <= 2 ? 1 : (raw <= 4 ? 3 : 5));
    }

    function _ticktickDueDate(value) {
        const date = value instanceof Date ? value : new Date(value);
        if (isNaN(date.getTime()))
            return null;
        return Qt.formatDate(date, "yyyy-MM-dd") + "T00:00:00.000Z";
    }

    /**
     * Edits an existing TickTick task through its own id — nothing here
     * creates a task. `changes` holds only fields that actually differ;
     * an explicit null due date is forwarded rather than omitted.
     */
    function updateTask(task, changes) {
        if (!task || !task.id)
            return false;
        const payload = {
            op: "update",
            taskId: String(task.id),
            projectId: task.containerId || task.projectId || root.inboxProjectId
        };
        if (changes?.content !== undefined)
            payload.title = String(changes.content);
        if (changes?.notes !== undefined)
            payload.content = String(changes.notes);
        if (changes?.date !== undefined) {
            const due = changes.date === null ? null : root._ticktickDueDate(changes.date);
            if (changes.date !== null && !due)
                return false;
            payload.dueDate = due;
        }
        if (changes?.priority !== undefined)
            payload.priority = root._clampPriority(changes.priority);
        if (!root.send(updateTaskProcess, payload))
            return false;
        const updated = Object.assign({}, task);
        for (const field of ["content", "notes", "priority", "tags"]) {
            if (changes?.[field] !== undefined)
                updated[field] = changes[field];
        }
        if (changes?.date !== undefined) {
            updated.date = changes.date;
            updated.hasDate = changes.date !== null;
        }
        updateTaskProcess.updatedTask = updated;
        return true;
    }

    function _localDueDate(value) {
        const match = String(value ?? "").match(/^(\d{4})-(\d{2})-(\d{2})(?:[T\s](\d{2}):(\d{2})(?::(\d{2}))?)?/);
        if (!match)
            return new Date(value);
        const year = Number(match[1]);
        const month = Number(match[2]) - 1;
        const day = Number(match[3]);
        const hours = match[4] !== undefined ? Number(match[4]) : 0;
        const minutes = match[5] !== undefined ? Number(match[5]) : 0;
        const seconds = match[6] !== undefined ? Number(match[6]) : 0;
        if (!match[4] || (hours === 0 && minutes === 0 && seconds === 0)) {
            return new Date(year, month, day, 0, 0, 0);
        }
        const parsed = new Date(value);
        return isNaN(parsed.getTime()) ? new Date(year, month, day) : parsed;
    }

    function aiListTasks(operationId, projectId) {
        return root.aiRequest(operationId, "list", { projectId: projectId || root.inboxProjectId });
    }

    function aiCreateTask(operationId, input) {
        return root.aiRequest(operationId, "create", {
            projectId: input?.listId || root.inboxProjectId,
            title: String(input?.title ?? ""),
            content: String(input?.notes ?? ""),
            dueDate: input?.dueDate ?? null,
            priority: input?.priority
        });
    }

    function aiUpdateTask(operationId, ref, changes) {
        return root.aiRequest(operationId, "update", {
            projectId: ref?.listId || root.inboxProjectId,
            taskId: String(ref?.taskId ?? ref?.id ?? ""),
            title: changes?.title ?? changes?.content,
            content: changes?.notes ?? changes?.contentText,
            dueDate: changes?.dueDate,
            priority: changes?.priority
        });
    }

    function aiCompleteTask(operationId, ref) {
        return root.aiRequest(operationId, "complete", {
            projectId: ref?.listId || root.inboxProjectId,
            taskId: String(ref?.taskId ?? ref?.id ?? "")
        });
    }

    function aiDeleteTask(operationId, ref) {
        return root.aiRequest(operationId, "delete", {
            projectId: ref?.listId || root.inboxProjectId,
            taskId: String(ref?.taskId ?? ref?.id ?? "")
        });
    }

    function aiRequest(operationId, operation, payload) {
        if (!root.send(aiProcess, Object.assign({
            op: operation,
            callId: String(operationId ?? "")
        }, payload ?? ({}))))
            return false;
        aiProcess.operationId = String(operationId ?? "");
        aiProcess.operation = String(operation ?? "");
        return true;
    }

    /** Turns one helper reply into either an error or its payload. */
    function readReply(line, what): var {
        let reply = null;
        try {
            reply = JSON.parse(line);
        } catch (e) {
            root.lastError = qsTr("TickTick sent something unreadable.");
            console.warn("[TickTick] unreadable reply for", what, ":", String(line).substring(0, 200));
            return null;
        }
        if (!reply.ok) {
            root.lastError = String(reply.error ?? qsTr("The request failed."));
            console.warn("[TickTick]", what, "failed:", root.lastError);
            return null;
        }
        root.lastError = "";
        return reply;
    }

    // ── Init ──────────────────────────────────────────────────────

    Component.onCompleted: {
        loadCredentials();
    }

    Connections {
        target: KeyringStorage
        function onLoadedChanged() {
            if (KeyringStorage.loaded) {
                root.loadCredentials();
            }
        }
        function onDataChanged() {
            root.loadCredentials();
        }
    }

    function loadCredentials() {
        if (KeyringStorage.loaded) {
            let kr = KeyringStorage.keyringData?.apiKeys;
            if (kr && kr.ticktick_access_token) {
                const tokenChanged = root.accessToken !== (kr.ticktick_access_token || "");
                root.clientId = kr.ticktick_client_id || "";
                root.clientSecret = kr.ticktick_client_secret || "";
                root.accessToken = kr.ticktick_access_token || "";
                // Keyring emits both loadedChanged and dataChanged; only act on a real change
                if (!tokenChanged)
                    return;
                console.log("[TickTick] Credentials loaded from Gnome Keyring.");
                if (root.available && root.selectedProvider) {
                    root.refresh();
                }
                return;
            }
        }
        // Fallback to .env
        loadEnv();
    }

    function loadEnv() {
        // The keyring signals re-enter loadCredentials after startup; the .env file
        // only needs reading once per session.
        if (root._envLoading || root._envLoaded)
            return;
        root._envLoading = true;
        loadEnvProcess.running = true;
    }

    function parseEnv(text) {
        root._envLoading = false;
        root._envLoaded = true;
        let lines = text.split("\n");
        let envClientId = "";
        let envClientSecret = "";
        let envAccessToken = "";
        for (let i = 0; i < lines.length; i++) {
            let line = lines[i].trim();
            if (line.startsWith("#") || line.length === 0)
                continue;
            let eqIdx = line.indexOf("=");
            if (eqIdx < 0)
                continue;
            let key = line.substring(0, eqIdx).trim();
            let val = line.substring(eqIdx + 1).trim();
            if (key === "TICKTICK_CLIENT_ID")
                envClientId = val;
            else if (key === "TICKTICK_CLIENT_SECRET")
                envClientSecret = val;
            else if (key === "TICKTICK_ACCESS_TOKEN")
                envAccessToken = val;
        }

        // Only assign if we didn't load from Keyring or Keyring is not loaded/empty
        let kr = KeyringStorage.loaded ? KeyringStorage.keyringData?.apiKeys : null;
        if (!kr || !kr.ticktick_access_token) {
            root.clientId = envClientId;
            root.clientSecret = envClientSecret;
            root.accessToken = envAccessToken;
            if (root.available && root.selectedProvider) {
                console.log("[TickTick] Credentials loaded from .env (fallback), fetching tasks...");
                root.refresh();
            } else {
                console.log("[TickTick] No access token found in Gnome Keyring or .env. Service disabled.");
            }
        }
    }

    // ── Processes ─────────────────────────────────────────────────

    // Load .env
    Process {
        id: loadEnvProcess
        command: ["cat", FileUtils.trimFileProtocol(root.envPath)]
        stdout: StdioCollector {
            onStreamFinished: {
                root.parseEnv(text);
            }
        }
        onExited: (exitCode, exitStatus) => {
            // No .env is the normal case once the keyring holds the token.
            if (exitCode !== 0)
                root.parseEnv("");
        }
    }

    // Fetch tasks from inbox
    Process {
        id: fetchTasksProcess
        command: ["python3", root.helperPath]
        stdinEnabled: true
        stdout: StdioCollector {
            onStreamFinished: {
                const reply = root.readReply(text, "list");
                root.syncing = false;
                if (!reply) {
                    root.requestFailed("list", root.lastError);
                    return;
                }
                const data = reply.data ?? ({});
                const rawTasks = data.tasks || [];
                const parsed = [];
                for (let i = 0; i < rawTasks.length; i++) {
                    const task = rawTasks[i];
                    parsed.push({
                        "provider": "ticktick",
                        "id": task.id || "",
                        "containerId": task.projectId || root.inboxProjectId,
                        "projectId": task.projectId || root.inboxProjectId,
                        "content": task.title || "",
                        "done": (task.status !== undefined) ? (task.status === 2) : false,
                        "date": task.dueDate ? root._localDueDate(task.dueDate) : new Date(),
                        "hasDate": task.dueDate !== undefined && task.dueDate !== null,
                        "notes": String(task.content || ""),
                        "priority": Number.isInteger(task.priority) ? task.priority : 0,
                        // Read-only here: the Open API v1 offers no way to set
                        // tags on a created task, so the list shows them and
                        // the creation form never asks for them.
                        "tags": Array.isArray(task.tags) ? task.tags.map(String) : []
                    });
                }
                root.tasks = root.selectedProvider ? parsed : [];
                console.log("[TickTick] Fetched " + parsed.length + " tasks.");
            }
        }
    }

    // Create task
    Process {
        id: createTaskProcess
        property var createdCallback: null
        command: ["python3", root.helperPath]
        stdinEnabled: true
        stdout: StdioCollector {
            onStreamFinished: {
                const callback = createTaskProcess.createdCallback;
                createTaskProcess.createdCallback = null;
                const reply = root.readReply(text, "create");
                if (!reply) {
                    root.requestFailed("create", root.lastError);
                    return;
                }
                // The id TickTick assigned, rather than the assumption that
                // something was created because the process exited.
                const created = reply.data ?? ({});
                if (callback && created.id)
                    callback(String(created.id));
                root.taskCreated(String(created.id ?? ""), String(created.title ?? ""));
                console.log("[TickTick] Task created:", created.id ?? "(no id)");
                root.refresh();
            }
        }
    }

    // Complete task
    Process {
        id: completeTaskProcess
        command: ["python3", root.helperPath]
        stdinEnabled: true
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.readReply(text, "complete")) {
                    root.requestFailed("complete", root.lastError);
                    return;
                }
                console.log("[TickTick] Task completed. Refreshing...");
                root.refresh();
            }
        }
    }

    // Delete task
    Process {
        id: deleteTaskProcess
        command: ["python3", root.helperPath]
        stdinEnabled: true
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.readReply(text, "delete")) {
                    root.requestFailed("delete", root.lastError);
                    return;
                }
                console.log("[TickTick] Task deleted. Refreshing...");
                root.refresh();
            }
        }
    }

    // Update task
    Process {
        id: updateTaskProcess
        command: ["python3", root.helperPath]
        stdinEnabled: true
        property var updatedTask: null
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.readReply(text, "update")) {
                    root.requestFailed("update", root.lastError);
                    return;
                }
                console.log("[TickTick] Task updated. Refreshing...");
                root.taskUpdated(updateTaskProcess.updatedTask);
                root.refresh();
            }
        }
    }
    // One correlated request for the AI provider contract. The broker keeps
    // mutations serial, so one process is sufficient and late replies retain
    // their operation id instead of being guessed from the active UI task.
    Process {
        id: aiProcess
        command: ["python3", root.helperPath]
        stdinEnabled: true
        property string operationId: ""
        property string operation: ""
        stdout: StdioCollector {
            id: aiCollector
            onStreamFinished: {
                let reply = null;
                try {
                    reply = JSON.parse(String(aiCollector.text ?? ""));
                } catch (error) {
                    root.aiOperationFinished(aiProcess.operationId, aiProcess.operation, false, null, qsTr("TickTick sent an unreadable response."));
                    return;
                }
                if (!reply.ok) {
                    root.lastError = String(reply.error ?? qsTr("The TickTick request failed."));
                    root.aiOperationFinished(aiProcess.operationId, aiProcess.operation, false, null, root.lastError);
                    return;
                }
                root.lastError = "";
                root.aiOperationFinished(aiProcess.operationId, aiProcess.operation, true, reply.data ?? ({}), "");
            }
        }
    }

    // ── Auto-refresh timer ────────────────────────────────────────
    Timer {
        running: root.available && root.selectedProvider
        repeat: true
        interval: root.refreshInterval
        onTriggered: root.refresh()
    }

    onSelectedProviderChanged: {
        if (root.selectedProvider) {
            if (root.available)
                root.refresh();
        } else {
            root.tasks = [];
            root.syncing = false;
        }
    }
}
