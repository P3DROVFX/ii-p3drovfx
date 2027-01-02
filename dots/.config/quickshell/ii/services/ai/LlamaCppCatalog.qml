pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services

/**
 * The llama.cpp provider's local catalogue and its running-model view.
 *
 * Unlike Ollama, llama-server does not manage a model library: the model is
 * whatever `llama-server` was started with. So this catalogue curates the
 * popular local GGUF families, discovers the models actually loaded on the
 * loopback server (`/props`), and lets a running model be picked with one
 * tap. Downloading GGUFs stays out of scope; it is a deliberate omission —
 * a large transfer belongs in the user's own tooling.
 */
Singleton {
    id: root

    readonly property string defaultEndpoint: "http://127.0.0.1:8080"

    readonly property int propsTimeoutMs: 10000
    readonly property int notificationTimeoutMs: 7000
    readonly property int notificationUpdateIntervalMs: 400

    /** Curated families a local llama-server commonly serves. */
    readonly property var models: [
        {
            name: "qwen4",
            title: "Qwen 4 · 35B",
            description: Translation.tr("Flagship local assistant served by llama-server"),
            category: Translation.tr("Assistant"),
            provider: Translation.tr("llama.cpp")
        },
        {
            name: "qwen3.5",
            title: "Qwen 3.5",
            description: Translation.tr("Balanced local assistant for chat and shell tools"),
            category: Translation.tr("Assistant"),
            provider: Translation.tr("llama.cpp")
        },
        {
            name: "gemma3",
            title: "Gemma 3",
            description: Translation.tr("Compact general-purpose local model"),
            category: Translation.tr("Assistant"),
            provider: Translation.tr("llama.cpp")
        },
        {
            name: "llama3.2",
            title: "Llama 3.2",
            description: Translation.tr("Fast, small model for everyday local chat"),
            category: Translation.tr("Lightweight"),
            provider: Translation.tr("llama.cpp")
        },
        {
            name: "qwen2.5-coder",
            title: "Qwen 2.5 Coder",
            description: Translation.tr("Local coding and terminal-oriented conversations"),
            category: Translation.tr("Coding"),
            provider: Translation.tr("llama.cpp")
        },
        {
            name: "deepseek-r1",
            title: "DeepSeek R1",
            description: Translation.tr("Reasoning-focused local model"),
            category: Translation.tr("Reasoning"),
            provider: Translation.tr("llama.cpp")
        },
        {
            name: "mistral",
            title: "Mistral",
            description: Translation.tr("Versatile local model for everyday work"),
            category: Translation.tr("Assistant"),
            provider: Translation.tr("llama.cpp")
        },
        {
            name: "phi4",
            title: "Phi 4",
            description: Translation.tr("Small but capable Microsoft model"),
            category: Translation.tr("Lightweight"),
            provider: Translation.tr("llama.cpp")
        }
    ]

    /** {modelId: modelDef} for the models the loopback server has loaded. */
    property var runningModels: ({})
    property bool runningLoading: false
    property bool runningLoaded: false
    property string runningError: ""
    property var activeRequest: null

    /** The alias of the model the server was started with, for display. */
    readonly property string currentModelAlias: {
        const ids = Object.keys(root.runningModels);
        return ids.length > 0 ? String(root.runningModels[ids[0]]?.value ?? "") : "";
    }

    readonly property bool hasRunningModels: Object.keys(root.runningModels).length > 0

    /** Emitted after a fresh /props discovery replaces the running set. */
    signal runningRefreshed

    property int downloadNotificationId: 0
    property string downloadNotificationModel: ""
    property string downloadNotificationState: "idle"
    property int downloadNotificationProgress: -1
    property bool downloadNotificationPending: false

    function normalizeModelName(modelName): string {
        let normalized = String(modelName ?? "").trim();
        if (normalized.startsWith("/")) {
            const parts = normalized.split("/").filter(p => p.length > 0);
            normalized = parts.length > 0 ? parts[parts.length - 1] : "";
        }
        if (!/^[A-Za-z0-9][A-Za-z0-9._/-]*(?::[A-Za-z0-9][A-Za-z0-9._/-]*)?$/.test(normalized))
            return "";
        const repository = normalized.split(":")[0];
        const unsafeSegment = repository.split("/").some(segment => segment.length === 0 || segment === "." || segment === "..");
        return unsafeSegment ? "" : normalized;
    }

    function guessModelName(model: string): string {
        const replaced = model.replace(/-/g, ' ').replace(/[:_]/g, ' ');
        let words = replaced.split(' ');
        words[words.length - 1] = words[words.length - 1].replace(/(\d+)b$/i, (_, num) => `${num}B`);
        words = words.map(word => word.charAt(0).toUpperCase() + word.slice(1));
        if (words[words.length - 1] === "Latest")
            words.pop();
        else if (words.length > 1)
            words[words.length - 1] = `(${words[words.length - 1]})`;
        return words.join(' ');
    }

    /** Turns one `/props` entry into a catalog model definition. */
    function normalizeRunningModel(alias, path, contextLength) {
        const name = root.normalizeModelName(alias || path);
        if (name.length === 0)
            return null;
        const ctx = Number(contextLength ?? 0);
        return {
            value: name,
            title: root.guessModelName(name),
            description: Translation.tr("Running on local llama.cpp | %1").arg(name),
            homepage: "https://github.com/ggml-org/llama.cpp",
            contextWindow: isFinite(ctx) && ctx > 0 ? Math.round(ctx) : 0,
            // llama-server speaks the OpenAI dialect, but it does not know
            // which loaded model can call tools; leave them off unless the
            // user opts in through config.
            tools: Config.options?.ai?.tools?.localModels ?? false,
            capabilitySource: "detected"
        };
    }

    function setRunningModels(payload) {
        const result = {};
        const props = payload && typeof payload === "object" ? payload : {};
        const entries = [];
        if (Array.isArray(props.model_path))
            entries.push(...props.model_path);
        else if (typeof props.model_path === "string" && props.model_path.length > 0)
            entries.push(props.model_path);
        const aliases = Array.isArray(props.model_alias) ? props.model_alias
            : (typeof props.model_alias === "string" && props.model_alias.length > 0 ? [props.model_alias] : []);
        const rawCtx = props.default_generation_settings?.n_ctx ?? props.n_ctx;
        const contexts = Array.isArray(rawCtx) ? rawCtx
            : (rawCtx !== undefined && rawCtx !== null ? [rawCtx] : []);

        const count = Math.max(entries.length, aliases.length);
        for (let i = 0; i < count; i++) {
            const def = root.normalizeRunningModel(aliases[i] ?? "", entries[i] ?? "", contexts[i] ?? contexts[0]);
            if (!def)
                continue;
            result[def.value] = def;
        }
        root.runningModels = result;
        root.runningLoaded = true;
        root.runningError = "";
        root.runningRefreshed();
    }

    function refreshRunningModels() {
        if (root.runningLoading)
            return;
        root.runningLoading = true;
        root.runningError = "";
        const xhr = new XMLHttpRequest();
        root.activeRequest = xhr;
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE || root.activeRequest !== xhr)
                return;
            if (xhr.status !== 200) {
                root.runningError = xhr.status > 0
                    ? Translation.tr("llama-server returned HTTP %1.").arg(String(xhr.status))
                    : Translation.tr("Could not reach the local llama-server.");
                root.finishRequest();
                return;
            }
            try {
                root.setRunningModels(JSON.parse(xhr.responseText ?? "{}"));
            } catch (error) {
                root.runningError = Translation.tr("llama-server returned an invalid model list.");
                console.warn("[LlamaCppCatalog] Failed to parse /props:", error);
            }
            root.finishRequest();
        };
        xhr.open("GET", root.defaultEndpoint + "/props");
        xhr.setRequestHeader("Accept", "application/json");
        xhr.send();
        propsRequestTimeout.restart();
    }

    function finishRequest() {
        propsRequestTimeout.stop();
        root.activeRequest = null;
        root.runningLoading = false;
    }

    function notificationProgressPercent(): int {
        return 0;
    }

    function downloadNotificationCopy(state: string, percent: int): var {
        const model = root.downloadNotificationModel;
        if (state === "succeeded") {
            return {
                summary: Translation.tr("Model ready"),
                body: Translation.tr("%1 is running on llama.cpp.").arg(model),
                icon: "emblem-ok",
                urgency: "low"
            };
        }
        if (state === "failed") {
            return {
                summary: Translation.tr("Model download failed"),
                body: root.runningError.length > 0 ? root.runningError : model,
                icon: "dialog-error",
                urgency: "normal"
            };
        }
        return {
            summary: Translation.tr("Downloading %1").arg(model),
            body: "",
            icon: "folder-download",
            urgency: "low"
        };
    }

    function queueDownloadNotification(state = "idle", immediate = false) {
        if (root.downloadNotificationModel.length === 0)
            return;
        root.downloadNotificationState = state;
        root.downloadNotificationProgress = root.notificationProgressPercent();
        root.downloadNotificationPending = true;
        if (immediate || state !== "pulling") {
            downloadNotificationTimer.stop();
            root.dispatchDownloadNotification();
        } else if (!downloadNotificationTimer.running && !downloadNotificationProc.running) {
            downloadNotificationTimer.restart();
        }
    }

    function dispatchDownloadNotification() {
        if (!root.downloadNotificationPending || downloadNotificationProc.running)
            return;

        root.downloadNotificationPending = false;
        const percent = root.downloadNotificationProgress;
        const copy = root.downloadNotificationCopy(root.downloadNotificationState, percent);
        const command = [
            "notify-send",
            "--app-name=AI",
            "--icon=" + copy.icon,
            "--urgency=" + copy.urgency,
            "--expire-time=" + String(root.notificationTimeoutMs),
            "--print-id"
        ];
        if (root.downloadNotificationId > 0)
            command.push("--replace-id=" + String(root.downloadNotificationId));
        command.push(copy.summary, copy.body);
        downloadNotificationProc.command = command;
        downloadNotificationProc.running = true;
    }

    Timer {
        id: propsRequestTimeout
        interval: root.propsTimeoutMs
        repeat: false
        onTriggered: {
            const xhr = root.activeRequest;
            if (!xhr)
                return;
            root.activeRequest = null;
            root.runningLoading = false;
            root.runningError = Translation.tr("llama-server did not answer in time.");
            xhr.abort();
        }
    }

    Timer {
        id: downloadNotificationTimer
        interval: root.notificationUpdateIntervalMs
        repeat: false
        onTriggered: root.dispatchDownloadNotification()
    }

    Process {
        id: downloadNotificationProc

        stdout: SplitParser {
            onRead: line => {
                const id = Number(String(line ?? "").trim());
                if (isFinite(id) && id > 0)
                    root.downloadNotificationId = Math.round(id);
            }
        }

        onExited: {
            if (root.downloadNotificationPending)
                root.dispatchDownloadNotification();
        }
    }
}