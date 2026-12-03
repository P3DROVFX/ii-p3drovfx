pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common

/**
 * Standalone IPC proxy for the shell's `AiTextTask`.
 *
 * Preserves the exact public API of `services/ai/AiTextTask.qml` (`start`,
 * `cancel`, `running`, `status`, `resultText`, `errorText`, `chunk`,
 * `finished`, `failed`, `modelName`, `isLocal`, `toolMode`, `estimateTokens`)
 * while executing the actual LLM request inside the main shell (`qs -c ii`).
 * Progress streams back through a tmpfs file in `$XDG_RUNTIME_DIR` watched by
 * `FileView`, avoiding per-token process spawns and keeping 0 AI overhead in
 * the standalone app's memory.
 */
QtObject {
    id: root

    property string taskName: ""
    property string systemPrompt: ""
    property string userText: ""
    property string targetModelId: ""
    property string thinkingLevel: ""
    property real temperature: 0.3
    property string scriptName: "text_task"
    property string toolMode: "none"
    property var toolDomains: null

    readonly property int policy: Number(Config.options?.policies?.ai ?? 1)
    readonly property bool allowed: root.policy !== 0
    readonly property bool localOnly: root.policy === 2

    readonly property var model: Ai.currentModelEntry
    readonly property string modelName: _remoteModelName.length > 0
        ? _remoteModelName
        : (root.model ? (root.model.title || root.model.name || Ai.currentModel) : (root.localOnly ? Translation.tr("A local model is required") : Translation.tr("No model")))
    readonly property bool isLocal: _hasRemoteInfo ? _remoteIsLocal : (root.model ? Ai.catalog.isModelLocal(root.model) : false)
    readonly property int charCount: root.systemPrompt.length + root.userText.length

    property string status: "idle" // "idle" | "running" | "done" | "error" | "aborted"
    property string resultText: ""
    property string errorText: ""
    readonly property bool running: root.status === "running"

    signal chunk(string text)
    signal finished(string result)
    signal failed(string error)

    property string _taskId: ""
    property string _reqPath: ""
    property string _resPath: ""
    property string _remoteModelName: ""
    property bool _remoteIsLocal: false
    property bool _hasRemoteInfo: false
    property bool _settled: false

    readonly property string _runtimeBase: {
        const dir = String(Quickshell.env("XDG_RUNTIME_DIR") ?? "").trim();
        return dir.length > 0 ? dir : "/tmp";
    }

    function _cleanupFiles(): void {
        const files = [];
        if (root._reqPath)
            files.push(root._reqPath);
        if (root._resPath)
            files.push(root._resPath);
        if (files.length > 0)
            Quickshell.execDetached(["rm", "-f"].concat(files));
    }

    function start(sysPrompt, text, modelId): bool {
        if (root.running)
            root.cancel();

        if (sysPrompt !== undefined)
            root.systemPrompt = String(sysPrompt);
        if (text !== undefined)
            root.userText = String(text);
        if (modelId)
            root.targetModelId = String(modelId);

        if (!root.allowed) {
            root.status = "error";
            root.errorText = Translation.tr("The AI features are switched off in the shell's settings.");
            root.failed(root.errorText);
            return false;
        }

        root._cleanupFiles();
        const id = `${Date.now()}_${Math.floor(Math.random() * 100000)}`;
        root._taskId = id;
        root._reqPath = `${root._runtimeBase}/ii-notes-ai-${id}.req.json`;
        root._resPath = `${root._runtimeBase}/ii-notes-ai-${id}.res.json`;
        root._settled = false;
        root._remoteModelName = "";
        root._hasRemoteInfo = false;
        root.resultText = "";
        root.errorText = "";
        root.status = "running";

        const spec = {
            taskId: id,
            taskName: root.taskName,
            scriptName: root.scriptName,
            systemPrompt: root.systemPrompt,
            userText: root.userText,
            targetModelId: root.targetModelId,
            thinkingLevel: root.thinkingLevel,
            temperature: root.temperature,
            toolMode: root.toolMode,
            resultPath: root._resPath
        };

        reqWriter.path = root._reqPath;
        resWatcher.path = root._resPath;
        reqWriter.setText(JSON.stringify(spec));

        dispatchTimer.restart();
        pollTimer.start();
        return true;
    }

    function cancel(): void {
        pollTimer.stop();
        dispatchTimer.stop();
        const activeId = root._taskId;
        if (activeId && root.running) {
            Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "aiTask", "cancel", activeId]);
        }
        root._settled = true;
        root.status = "aborted";
        root._cleanupFiles();
    }

    function estimateTokens(text): int {
        return Ai.estimateTokens(text);
    }

    function _applyResultPayload(raw: string): void {
        if (root._settled || !raw || !raw.trim())
            return;
        let data = null;
        try {
            data = JSON.parse(raw);
        } catch (e) {
            return; // Mid-write
        }
        if (!data || data.taskId !== root._taskId)
            return;

        if (data.modelName) {
            root._remoteModelName = String(data.modelName);
            root._remoteIsLocal = Boolean(data.isLocal);
            root._hasRemoteInfo = true;
        }

        const nextText = String(data.resultText ?? "");
        if (nextText.length > root.resultText.length && nextText.startsWith(root.resultText)) {
            const delta = nextText.slice(root.resultText.length);
            root.resultText = nextText;
            root.chunk(delta);
        } else if (nextText !== root.resultText) {
            root.resultText = nextText;
            if (nextText.length > 0)
                root.chunk(nextText);
        }

        const st = String(data.status ?? "running");
        if (st === "done") {
            root._settled = true;
            pollTimer.stop();
            root.status = "done";
            root.finished(root.resultText);
            root._cleanupFiles();
        } else if (st === "error") {
            root._settled = true;
            pollTimer.stop();
            root.status = "error";
            root.errorText = String(data.errorText ?? Translation.tr("AI request failed."));
            root.failed(root.errorText);
            root._cleanupFiles();
        } else if (st === "aborted") {
            root._settled = true;
            pollTimer.stop();
            root.status = "aborted";
            root._cleanupFiles();
        }
    }

    property FileView reqWriter: FileView {
        id: reqWriter
        watchChanges: false
    }

    property FileView resWatcher: FileView {
        id: resWatcher
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root._applyResultPayload(text())
    }

    // Small delay ensures reqWriter finishes flushing to disk before shell reads it.
    property Timer dispatchTimer: Timer {
        id: dispatchTimer
        interval: 25
        repeat: false
        onTriggered: {
            if (!root.running || !root._taskId || !root._reqPath)
                return;
            startProc.command = ["qs", "-c", "ii", "ipc", "call", "aiTask", "start", root._taskId, root._reqPath];
            startProc.running = true;
        }
    }

    property Process startProc: Process {
        id: startProc
        stdout: StdioCollector {
            id: startOut
            onStreamFinished: {
                const ans = startOut.text.trim();
                if (ans !== "ok" && root.running && !root._settled) {
                    root._settled = true;
                    pollTimer.stop();
                    root.status = "error";
                    root.errorText = Translation.tr("Could not reach the shell AI service.");
                    root.failed(root.errorText);
                    root._cleanupFiles();
                }
            }
        }
    }

    // Fallback poll in case inotify misses rapid tmpfs creation/update.
    property Timer pollTimer: Timer {
        id: pollTimer
        interval: 200
        repeat: true
        onTriggered: {
            if (!root.running || root._settled) {
                pollTimer.stop();
                return;
            }
            resWatcher.reload();
        }
    }

    Component.onDestruction: {
        if (root.running)
            root.cancel();
        else
            root._cleanupFiles();
    }
}
