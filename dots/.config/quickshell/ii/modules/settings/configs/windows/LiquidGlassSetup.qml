import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions
import qs.services

/**
 * Headless state of the ii Hyprglass Liquid Glass plugin: queries build/load/ABI/upstream
 * status (--status), compiles & safely hot-swaps the patched plugin, and manages hyprpm conflicts.
 */
Item {
    id: root

    property bool active: true

    readonly property int statusPollInterval: 3000
    readonly property int statusPollTimeout: 600000

    readonly property string buildScript: FileUtils.trimFileProtocol(`${Directories.scriptPath}/hyprglass/build-hyprglass-plugin.sh`)

    property var buildStatus: null
    readonly property var missingDeps: root.buildStatus?.missing ?? []
    readonly property bool depsReady: root.buildStatus !== null && root.missingDeps.length === 0
    readonly property bool pluginBuilt: root.buildStatus?.built ?? false
    readonly property bool abiMatch: root.buildStatus?.abiMatch ?? false
    readonly property bool needsRebuild: root.buildStatus?.needsRebuild ?? false
    readonly property bool enabledOnDisk: root.buildStatus?.enabled ?? false
    readonly property bool pluginLoaded: root.buildStatus?.loaded ?? false
    readonly property bool loadedIsIi: root.buildStatus?.loadedIsIi ?? false
    readonly property bool loadedIsUpstream: root.buildStatus?.loadedIsUpstream ?? false
    readonly property bool hyprpmConflict: root.buildStatus?.hyprpmConflict ?? false
    readonly property bool shadersReady: root.buildStatus?.shadersReady ?? false
    readonly property string loadedVersion: root.buildStatus?.loadedVersion ?? ""
    readonly property string targetVersion: root.buildStatus?.targetVersion ?? ""
    readonly property string hyprlandVersion: root.buildStatus?.hyprlandVersion ?? ""
    readonly property bool iiUpdateAvailable: root.loadedIsIi && root.targetVersion.length > 0 && root.loadedVersion !== root.targetVersion

    // What the compositor reports, as opposed to what is merely loaded.
    readonly property string pausedReason: root.buildStatus?.pausedReason ?? ""
    readonly property bool layersActive: root.buildStatus?.layersActive ?? false
    readonly property string layersReason: root.buildStatus?.layersReason ?? ""
    readonly property bool adapterLoaded: root.buildStatus?.adapterLoaded ?? false
    readonly property bool canCommit: root.buildStatus?.canCommit ?? false

    readonly property var glassOptions: Config.options.appearance.liquidGlass
    readonly property bool glassOn: root.glassOptions?.enable ?? false
    readonly property bool panelsSolid: Appearance.backgroundTransparency < 0.02
    readonly property bool windowsForcedOpaque: (Config.options.appearance.blur?.opaqueWindows ?? false)
        && ((root.glassOptions?.applyToShellApps ?? true) || (root.glassOptions?.windowClasses?.length ?? 0) > 0)

    // True while a change is still on its way to the compositor: the main shell applies it,
    // up to 3 s after a reload, and until then the status would report a false problem.
    property bool settling: false
    property bool _settleEnding: false

    // Loading the installed file is enough; an outdated one, or one that just failed, is rebuilt.
    readonly property bool canActivate: root.pluginBuilt && root.abiMatch && (!root.depsReady || (!root.needsRebuild && !root.buildFailed))

    readonly property bool diagnosed: root.buildStatus !== null && !root.busy && !root.settling
    readonly property bool working: root.diagnosed && root.loadedIsIi && root.glassOn && root.problems.length === 0

    /// What keeps the glass from showing, most fundamental first: { id, symbol, title, text, action }.
    readonly property var problems: {
        if (!root.diagnosed)
            return [];
        const out = [];
        const activate = root.canActivate ? Translation.tr("Activate") : (root.depsReady ? Translation.tr("Build & activate") : "");
        if (!root.loadedIsIi) {
            if (root.pausedReason !== "")
                out.push({ id: "paused", symbol: "pause_circle", title: Translation.tr("Hyprland loaded the plugin, but it paused itself"),
                    text: root.pausedReason, action: activate });
            else if (root.loadedIsUpstream)
                out.push({ id: "upstream", symbol: "swap_horiz", title: Translation.tr("Another Hyprglass is running"),
                    text: Translation.tr("The original plugin is loaded, so the shell's panels and the controls below have no effect. If a Hyprland config file loads it, remove that line too."), action: activate });
            else if (root.glassOn)
                out.push({ id: "unloaded", symbol: "extension_off", title: Translation.tr("The plugin is not loaded"),
                    text: Translation.tr("Liquid Glass is on, but Hyprland is not running the plugin that draws it."), action: activate });
            return out;
        }
        if (!root.glassOn) {
            out.push({ id: "disabled", symbol: "toggle_off", title: Translation.tr("Liquid Glass is turned off"),
                text: Translation.tr("The plugin is loaded and waiting. Nothing is drawn until you turn it on."), action: Translation.tr("Turn on") });
            return out;
        }
        if (!root.adapterLoaded) {
            if (root.canCommit || (root.buildStatus?.hookInstalled ?? false))
                out.push({ id: "presets", symbol: "tune", title: Translation.tr("The panel presets did not load"),
                    text: Translation.tr("Hyprland runs the plugin, but the shell's settings never reached it. Reloading Hyprland applies them again."), action: Translation.tr("Reload Hyprland") });
            else
                out.push({ id: "hook", symbol: "link_off", title: Translation.tr("Your Hyprland files do not load the panel presets"),
                    text: Translation.tr("The Liquid Glass block in ~/.config/hypr/hyprland/general.lua is missing or commented out, and this plugin build depends on it. A new build does not."),
                    action: root.depsReady ? Translation.tr("Rebuild & reload") : "" });
        } else if (!root.layersActive) {
            if (root.layersReason === "hook_missing")
                out.push({ id: "conflict", symbol: "extension", title: Translation.tr("Another plugin is in the way"),
                    text: Translation.tr("Hyprglass could not attach to Hyprland's panel rendering, usually because another plugin already did. Disable your other plugins one at a time and log in again."), action: "" });
            else if (root.layersReason === "shaders_failed")
                out.push({ id: "shaders", symbol: "broken_image", title: Translation.tr("The glass shaders did not compile"),
                    text: Translation.tr("The graphics driver refused them. Update the driver, then rebuild the plugin."), action: root.depsReady ? Translation.tr("Rebuild & reload") : "" });
            else
                out.push({ id: "layers", symbol: "layers_clear", title: Translation.tr("Glass is off for panels in Hyprland"),
                    text: Translation.tr("A Hyprglass setting in your own Hyprland files may be turning it off. Reload Hyprland, and check ~/.config/hypr/custom if this comes back."), action: Translation.tr("Reload Hyprland") });
        }
        if (root.panelsSolid)
            out.push({ id: "solid", symbol: "opacity", title: Translation.tr("The panels are solid"),
                text: Translation.tr("Glass bends what is behind a panel, so nothing shows through a solid one. Turn on transparency to see it."), action: Translation.tr("Turn on transparency") });
        if (root.windowsForcedOpaque)
            out.push({ id: "windows", symbol: "select_window", title: Translation.tr("App windows are forced opaque"),
                text: Translation.tr("Opaque windows hide the glass behind them. Panels are not affected."), action: Translation.tr("Allow transparent windows") });
        return out;
    }

    function fixProblem(id) {
        switch (id) {
        case "paused":
        case "upstream":
        case "unloaded":
            if (root.canActivate)
                root.loadPlugin();
            else
                root.buildAndActivate();
            break;
        case "hook":
        case "shaders":
            root.buildAndActivate();
            break;
        case "disabled":
            root.glassOptions.enable = true;
            break;
        case "presets":
        case "layers":
            Quickshell.execDetached(["hyprctl", "reload"]);
            root.settle(4000);
            break;
        case "solid": {
            const transparency = Config.options.appearance.transparency;
            if (transparency.enable) {
                transparency.automatic = false;
                if (transparency.backgroundTransparency < 0.02)
                    transparency.backgroundTransparency = 0.48;
            }
            transparency.enable = true;
            break;
        }
        case "windows":
            Config.options.appearance.blur.opaqueWindows = false;
            break;
        }
    }

    /// Plain-text diagnosis to paste in a bug report. Paths stay out: they carry the user name.
    function reportText() {
        const status = Object.assign({}, root.buildStatus ?? {});
        for (const key of ["builtPath", "loadedPaths", "buildScript"])
            delete status[key];
        const report = {
            problems: root.problems.map(problem => problem.id),
            glassOn: root.glassOn,
            panelsSolid: root.panelsSolid,
            transparency: Appearance.backgroundTransparency,
            opaqueWindows: Config.options.appearance.blur?.opaqueWindows ?? false,
            buildFailed: root.buildFailed,
            lastLine: root.buildLine,
            status: status
        };
        return JSON.stringify(report, null, 2).split(FileUtils.trimFileProtocol(Directories.home)).join("~");
    }

    function settle(ms) {
        root.settling = true;
        root._settleEnding = false;
        settleTimer.interval = ms;
        settleTimer.restart();
    }

    readonly property string _watchedOptions: [root.glassOn, root.glassOptions?.applyToShellApps ?? true].join()
    on_WatchedOptionsChanged: if (root.buildStatus !== null && !root.settling) root.settle(900)

    Timer {
        id: settleTimer
        onTriggered: {
            if (statusProc.running) {
                settleTimer.interval = 300;
                settleTimer.restart();
                return;
            }
            root._settleEnding = true;
            root.refreshStatus();
        }
    }

    property bool busy: false
    property bool _enableWhenDone: false
    property bool building: false
    property bool buildFailed: false
    property string buildLine: ""
    property real buildProgress: 0
    property bool waitingForDeps: false

    function refreshStatus() {
        if (!statusProc.running)
            statusProc.running = true;
    }

    function _runAction(args, isBuild) {
        if (actionProc.running)
            return;
        root.buildFailed = false;
        root.buildProgress = 0;
        root.buildLine = "";
        root.busy = true;
        root.building = isBuild;
        actionProc.command = ["bash", root.buildScript].concat(args);
        actionProc.running = true;
    }

    function buildAndActivate() {
        root._enableWhenDone = true;
        root._runAction(["--build-and-activate"], true);
    }

    function buildOnly() {
        root._runAction([], true);
    }

    function loadPlugin() {
        root._enableWhenDone = true;
        root._runAction(["--load"], false);
    }

    function unloadPlugin() {
        root._runAction(["--unload"], false);
    }

    function disableHyprpmUpstream() {
        root._runAction(["--disable-hyprpm"], false);
    }

    function runInTerminal(args) {
        const terminal = Config.options?.apps?.terminal || "kitty -1";
        const cmd = terminal.split(" ").filter(part => part.length > 0);
        cmd.push("-e", "bash", "-c", 'script="$1"; shift; bash "$script" "$@"; printf "\\n[Press Enter to close] "; read -r', "ii-hyprglass", root.buildScript, ...args);
        Quickshell.execDetached(cmd);
    }

    function installDependencies() {
        root.runInTerminal(["--install-deps"]);
        root.waitingForDeps = true;
    }

    onActiveChanged: if (root.active) root.refreshStatus()
    Component.onCompleted: if (root.active) root.refreshStatus()

    Process {
        id: statusProc
        command: ["bash", root.buildScript, "--status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.buildStatus = JSON.parse(text);
                } catch (e) {
                    console.warn("[LiquidGlassSetup] build status unreadable:", text);
                }
                if (root._settleEnding) {
                    root._settleEnding = false;
                    root.settling = false;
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
            // Set before `busy` drops, so the page never flashes a problem in between.
            root.settle(exitCode === 0 ? 4000 : 300);
            if (exitCode === 0 && root._enableWhenDone)
                root.glassOptions.enable = true;
            root._enableWhenDone = false;
            root.busy = false;
            root.building = false;
            root.buildFailed = exitCode !== 0;
            root.refreshStatus();
            if (exitCode === 0 && Config.ready)
                Appearance.scheduleBlurUpdate();
        }
    }
}
