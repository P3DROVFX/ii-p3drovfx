pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

/**
 * Slim Ai IPC bridge for standalone apps.
 *
 * Keeps zero model catalog, zero keyring access, and zero background processes
 * by default. Apps that display or run AI tasks (such as `apps/notes.qml`) call
 * `refreshInfo()` on startup to fetch the shell's active model metadata once.
 */
Singleton {
    id: root

    property string currentModel: ""
    property var currentModelEntry: null
    property var responseProfile: ({ toolMode: "none" })
    readonly property var catalog: ({
        isModelLocal: function(entry) {
            return Boolean(entry && entry.isLocal);
        }
    })

    function refreshInfo(): void {
        if (infoProc.running)
            return;
        infoProc.running = true;
    }

    function openChat(): void {
        Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "sidebarLeft", "open"]);
    }

    function submit(prompt): void {
        const text = String(prompt ?? "").trim();
        if (!text)
            return;
        root.openChat();
    }

    function estimateTokens(text): int {
        const str = String(text ?? "");
        return Math.max(0, Math.ceil(str.length / 4));
    }

    Process {
        id: infoProc
        command: ["qs", "-c", "ii", "ipc", "call", "aiTask", "info"]
        stdout: StdioCollector {
            id: infoOut
            onStreamFinished: {
                const raw = infoOut.text.trim();
                if (!raw)
                    return;
                try {
                    const parsed = JSON.parse(raw);
                    root.currentModel = String(parsed.currentModel ?? "");
                    root.currentModelEntry = parsed.modelEntry ?? null;
                    root.responseProfile = { toolMode: String(parsed.toolMode ?? "none") };
                } catch (e) {
                    // Shell not ready or IPC unavailable.
                }
            }
        }
    }
}
