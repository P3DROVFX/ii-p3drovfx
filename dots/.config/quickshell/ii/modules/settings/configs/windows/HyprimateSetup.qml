import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions

/**
 * Headless state & lifecycle runner for the Hyprimate Hyprland plugin:
 * queries build/load/ABI/runtime status (--status-json), installs dependencies,
 * builds/updates/loads/unloads via scripts/hyprimate/build-hyprimate-plugin.sh.
 */
Item {
    id: root

    property bool active: true

    readonly property int statusPollInterval: 3000
    readonly property int statusPollTimeout: 600000

    readonly property string scriptPath: FileUtils.trimFileProtocol(`${Directories.scriptPath}/hyprimate/build-hyprimate-plugin.sh`)

    property var buildStatus: null
    readonly property var missingDeps: root.buildStatus?.missing ?? []
    readonly property string installCommand: root.buildStatus?.installCommand ?? ""
    readonly property string compatError: root.buildStatus?.compatibilityError ?? ""
    readonly property bool depsReady: root.buildStatus !== null && root.missingDeps.length === 0 && root.compatError.length === 0
    readonly property bool pluginBuilt: root.buildStatus?.built ?? false
    readonly property bool abiMatch: root.buildStatus?.abiMatch ?? false
    readonly property bool needsRebuild: root.buildStatus?.needsRebuild ?? false
    readonly property bool enabledOnDisk: root.buildStatus?.enabled ?? false
    readonly property bool pluginLoaded: root.buildStatus?.loaded ?? false
    readonly property bool hyprpmConflict: root.buildStatus?.hyprpmConflict ?? false
    readonly property string loadedVersion: root.buildStatus?.loadedVersion ?? ""
    readonly property string hyprlandVersion: root.buildStatus?.hyprlandVersion ?? ""
    readonly property string liveWindowStyle: root.buildStatus?.windowStyle ?? ""
    readonly property string liveWorkspaceStyle: root.buildStatus?.workspaceStyle ?? ""
    readonly property bool liveWorkspaceEnabled: root.buildStatus?.workspaceEnabled ?? false

    property bool busy: false
    property bool building: false
    property bool buildFailed: false
    property string buildLine: ""
    property real buildProgress: 0
    property bool waitingForDeps: false

    function refreshStatus(): void {
        if (!statusProc.running)
            statusProc.running = true;
    }

    function _runAction(args, isBuild): void {
        if (actionProc.running)
            return;
        root.buildFailed = false;
        root.buildProgress = 0;
        root.buildLine = "";
        root.busy = true;
        root.building = isBuild;
        actionProc.command = ["bash", root.scriptPath].concat(args);
        actionProc.running = true;
    }

    function loadPlugin(): void {
        root._runAction(["--load"], false);
    }

    function unloadPlugin(): void {
        root._runAction(["--unload"], false);
    }

    function rebuildAndActivate(): void {
        root._runAction(["--build-and-activate"], true);
    }

    function updateAndRebuild(): void {
        root._runAction(["--update"], true);
    }

    function disableHyprpmUpstream(): void {
        root._runAction(["--disable-hyprpm"], false);
    }

    function runInTerminal(args): void {
        const terminal = Config.options?.apps?.terminal || "kitty -1";
        const cmd = terminal.split(" ").filter(part => part.length > 0);
        cmd.push("-e", "bash", "-c", 'script="$1"; shift; bash "$script" "$@"; printf "\\n[Press Enter to close] "; read -r', "ii-hyprimate", root.scriptPath, ...args);
        Quickshell.execDetached(cmd);
    }

    function installDependencies(): void {
        root.runInTerminal(["--install-deps"]);
        root.waitingForDeps = true;
    }

    onActiveChanged: if (root.active) root.refreshStatus()
    Component.onCompleted: if (root.active) root.refreshStatus()

    Process {
        id: statusProc
        command: ["bash", root.scriptPath, "--status-json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.buildStatus = JSON.parse(text);
                } catch (e) {
                    console.warn("[HyprimateSetup] status unreadable:", text);
                }
                if (root.waitingForDeps && root.depsReady)
                    root.waitingForDeps = false;
            }
        }
    }

    Timer {
        interval: root.statusPollInterval
        repeat: true
        running: root.waitingForDeps
        onTriggered: root.refreshStatus()
    }
    Timer {
        interval: root.statusPollTimeout
        running: root.waitingForDeps
        onTriggered: root.waitingForDeps = false
    }

    Process {
        id: actionProc
        function readLine(data) {
            const line = String(data).trim();
            if (line.length === 0)
                return;
            const step = line.match(/^\[(\d+)\/(\d+)\]/);
            if (step)
                root.buildProgress = Number(step[1]) / Math.max(1, Number(step[2]));
            root.buildLine = line;
        }
        stdout: SplitParser {
            onRead: data => actionProc.readLine(data)
        }
        stderr: SplitParser {
            onRead: data => actionProc.readLine(data)
        }
        onExited: (exitCode, exitStatus) => {
            root.busy = false;
            root.building = false;
            root.buildFailed = exitCode !== 0;
            root.refreshStatus();
            if (exitCode === 0 && Config.ready)
                Appearance.scheduleHyprimateUpdate();
        }
    }
}
