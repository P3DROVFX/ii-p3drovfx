pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

Singleton {
    id: root

    // "unknown" | "checking" | "installing" | "ready" | "unavailable"
    property string state: "unknown"
    property string error: ""
    property string origin: ""
    property string dir: ""
    property string rawStatusState: ""
    property bool pluginLoaded: false
    property bool needsRestart: false
    // Whether libmpv itself is on this system, and the command that installs it when it is not.
    property bool mpvAvailable: true
    property string mpvInstallCommand: ""

    readonly property string scriptPath: {
        const override = String(Quickshell.env("II_VIDEO_PLUGIN_SCRIPT") ?? "").trim();
        return override.length > 0 ? override : `${Directories.scriptPath}/video/player-plugin.sh`;
    }

    property bool _hadStalePlugin: false
    property string _lastLine: ""

    function _parseLastJson(text: string): var {
        const lines = String(text || "").split(/\r?\n/);
        for (let i = lines.length - 1; i >= 0; i--) {
            const s = lines[i].trim();
            if (!s || s[0] !== "{")
                continue;
            try {
                return JSON.parse(s);
            } catch (e) {
                return null;
            }
        }
        return null;
    }

    // Idempotent and lazy: nothing runs until the first video or app start asks for it.
    function ensure(): void {
        if (root.state !== "unknown")
            return;
        if (statusProc.running || installProc.running)
            return;
        root.error = "";
        root.state = "checking";
        root._lastLine = "";
        statusProc.command = ["bash", root.scriptPath, "status"];
        statusProc.running = true;
    }

    // Forced download/install regardless of current state.
    function retry(): void {
        if (statusProc.running || installProc.running)
            return;
        root.error = "";
        root.state = "installing";
        root._lastLine = "";
        installProc.isFetch = true;
        installProc.command = ["bash", root.scriptPath, "fetch"];
        installProc.running = true;
    }

    function markPluginLoaded(): void {
        root.pluginLoaded = true;
    }

    function markPluginReplaced(): void {
        if (root.pluginLoaded)
            root.needsRestart = true;
        if (!statusProc.running && !installProc.running) {
            statusProc.silent = true;
            statusProc.command = ["bash", root.scriptPath, "status"];
            statusProc.running = true;
        }
    }

    function _runEnsureInstall(): void {
        if (installProc.running)
            return;
        root.state = "installing";
        root._lastLine = "";
        installProc.isFetch = false;
        installProc.command = ["bash", root.scriptPath, "ensure"];
        installProc.running = true;
    }

    Process {
        id: statusProc
        property bool silent: false
        property string buffer: ""

        stdout: StdioCollector {
            onStreamFinished: {
                statusProc.buffer = String(this.text || "");
            }
        }

        onExited: exitCode => {
            const silent = statusProc.silent;
            statusProc.silent = false;
            const parsed = root._parseLastJson(statusProc.buffer);
            statusProc.buffer = "";
            if (parsed && parsed.mpv !== undefined) {
                root.mpvAvailable = Boolean(parsed.mpv);
                root.mpvInstallCommand = String(parsed.mpvInstall || "");
            }

            if (silent) {
                if (parsed && parsed.state) {
                    root.rawStatusState = String(parsed.state);
                    if (parsed.origin !== undefined)
                        root.origin = String(parsed.origin || "");
                    if (parsed.dir !== undefined)
                        root.dir = String(parsed.dir || "");
                    if (parsed.state === "ok") {
                        root._hadStalePlugin = false;
                        root.error = "";
                        root.state = "ready";
                    }
                }
                return;
            }

            if (exitCode === 0 && parsed && parsed.state) {
                const st = String(parsed.state);
                root.rawStatusState = st;
                root.origin = String(parsed.origin || "");
                root.dir = String(parsed.dir || "");
                if (st === "ok") {
                    root._hadStalePlugin = false;
                    root.error = "";
                    root.state = "ready";
                    return;
                }
                if (st === "stale") {
                    root._hadStalePlugin = true;
                    root._runEnsureInstall();
                    return;
                }
                // Only when nothing is installed: a broken one is on that path too, and must be replaced.
                if (st === "missing") {
                    const qimp = String(Quickshell.env("QML_IMPORT_PATH") ?? "").trim();
                    if (qimp.length > 0 && !importPathProbe.running) {
                        importPathProbe.command = [
                            "python3", "-c",
                            "import os, sys\nfor p in sys.argv[1].split(':'):\n  d = os.path.join(p, 'MpvPlayer')\n  if p and os.path.isfile(os.path.join(d, 'qmldir')):\n    print(d); break\n",
                            qimp
                        ];
                        importPathProbe.running = true;
                        return;
                    }
                }
                root._hadStalePlugin = false;
                root._runEnsureInstall();
                return;
            }

            root._hadStalePlugin = false;
            root._runEnsureInstall();
        }
    }

    Process {
        id: installProc
        property bool isFetch: false

        stdout: SplitParser {
            onRead: line => {
                const s = String(line || "").trim();
                if (s.length > 0)
                    root._lastLine = s;
            }
        }

        onExited: exitCode => {
            const parsed = root._parseLastJson(root._lastLine);
            root._lastLine = "";
            // `ensure` prints nothing when the plugin is already there, e.g. installed meanwhile by another app.
            const ok = parsed ? (parsed.ok === true || (parsed.ok === undefined && parsed.state === "ok")) : exitCode === 0;
            if (ok) {
                const prevLoaded = root.pluginLoaded;
                root.origin = String(parsed?.origin || "prebuilt");
                if (parsed?.dir !== undefined)
                    root.dir = String(parsed.dir || "");
                root.rawStatusState = String(parsed?.state || "ok");
                root._hadStalePlugin = false;
                root.error = "";
                root.state = "ready";
                if (prevLoaded)
                    root.needsRestart = true;
                return;
            }

            // A stale plugin whose update fails still counts as ready; loading fallback handles real breakage.
            if (root._hadStalePlugin) {
                root.error = "";
                root.state = "ready";
                return;
            }

            root.error = (parsed && parsed.error) ? String(parsed.error) : "install";
            root.state = "unavailable";
        }
    }

    // Tests (e.g. gallery) may provide MpvPlayer via QML_IMPORT_PATH without installing to ~/.local.
    Process {
        id: importPathProbe
        property string buffer: ""

        stdout: StdioCollector {
            onStreamFinished: {
                importPathProbe.buffer = String(this.text || "").trim();
            }
        }

        onExited: {
            const found = importPathProbe.buffer;
            importPathProbe.buffer = "";
            if (found.length > 0) {
                root.dir = found;
                root.origin = "built";
                root.rawStatusState = "ok";
                root._hadStalePlugin = false;
                root.error = "";
                root.state = "ready";
                return;
            }
            root._hadStalePlugin = false;
            root._runEnsureInstall();
        }
    }
}
