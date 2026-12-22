pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions

/**
 * Front for ii-charge (scripts/battery/ii-charge), the root helper that writes the battery
 * charge limit. The shell only runs `detect` from the repo copy and hands changes to
 * `pkexec ii-charge`. Battery.qml keeps its own reading of the limit for every indicator;
 * this one is about changing it.
 *
 * Nothing polls: the state is read when a page starts watching, after each change, and when
 * the charger comes or goes while a page is open.
 */
Singleton {
    id: root

    readonly property string repoScript: FileUtils.trimFileProtocol(Quickshell.shellPath("scripts/battery/ii-charge"))
    readonly property string installScript: FileUtils.trimFileProtocol(Quickshell.shellPath("scripts/battery/install.sh"))
    readonly property string helperPath: "/usr/local/bin/ii-charge"

    // Pages bump this while they are visible.
    property int watchers: 0

    property var caps: null // ii-charge detect
    readonly property bool ready: root.caps !== null
    readonly property string kind: root.caps?.kind ?? "none" // range | steps | toggle | none
    readonly property bool supported: root.kind !== "none"
    readonly property bool adjustable: root.kind === "range" || root.kind === "steps"
    readonly property bool hasStart: root.caps?.hasStart ?? false
    readonly property int minEnd: root.caps?.min ?? 40
    readonly property int minStart: root.caps?.startMin ?? 0
    readonly property int gap: root.caps?.gap ?? 5
    readonly property var steps: root.caps?.steps ?? []
    readonly property int toggleLimit: root.caps?.toggleLimit ?? -1 // -1: the firmware doesn't say
    readonly property bool installed: root.caps?.installed ?? false
    readonly property bool outdated: root.caps?.outdated ?? false
    readonly property bool fullOnce: root.caps?.fullOnce ?? false
    readonly property var managedBy: root.caps?.managedBy ?? []
    readonly property bool canApply: root.supported && root.installed

    // The firmware's own charging mode, the one set in Dell's BIOS setup. A limit takes its place
    // (Custom), and the mode comes back when the limit goes.
    readonly property var modes: root.caps?.modes ?? []
    property string wantedMode: ""
    readonly property string mode: root.wantedMode || (root.caps?.mode ?? "")
    readonly property string biosMode: !root.limitOn && root.modes.includes(root.mode) ? root.mode : ""

    function modeLabel(name: string): string {
        switch (name) {
        case "Trickle": return Translation.tr("Mostly plugged in");
        case "Adaptive": return Translation.tr("Adaptive");
        case "Standard": return Translation.tr("Standard");
        case "Fast": return Translation.tr("Express charge");
        default: return name;
        }
    }

    function setMode(name: string): void {
        if (!root.canApply || root.outdated)
            return;
        root.wantedOn = false;
        root.wantedMode = name;
        root.run(["set", JSON.stringify({ "enabled": false, "end": root.chosenEnd, "mode": name })]);
    }

    // While a change is on its way the page shows what was asked for, and falls back to the
    // firmware's answer when the change fails.
    property var wantedOn: null
    property int wantedEnd: -1
    readonly property bool limitOn: root.wantedOn ?? (root.fullOnce || (root.caps?.limitOn ?? false))
    // The level in force, or the one that comes back when the limit is turned on
    readonly property int chosenEnd: {
        if (root.wantedEnd > 0)
            return root.wantedEnd;
        if (root.caps?.limitOn && !root.fullOnce && root.caps.end < 100)
            return root.caps.end;
        const stored = root.caps?.config?.end ?? 80;
        return stored < 100 ? stored : 80;
    }
    readonly property int start: root.caps?.start ?? -1
    readonly property int band: {
        const cfg = root.caps?.config;
        return cfg?.start ? Math.max(root.gap, cfg.end - cfg.start) : root.gap;
    }

    property bool busy: false
    property string lastError: ""
    property var queued: null

    function snap(level: real): int {
        if (root.kind === "steps")
            return root.steps.reduce((best, s) => Math.abs(s - level) < Math.abs(best - level) ? s : best, 100);
        return Math.max(root.minEnd, Math.min(100, Math.round(level)));
    }

    function setEnabled(value: bool): void {
        root.apply(value, root.chosenEnd, root.chosenEnd - root.band);
    }

    // 100 is "no limit"; the level chosen before stays remembered
    function setLimit(level: int): void {
        const end = root.snap(level);
        if (end >= 100)
            root.setEnabled(false);
        else
            root.apply(true, end, end - root.band);
    }

    function setStart(level: int): void {
        root.apply(true, root.chosenEnd, level);
    }

    function apply(enabled: bool, end: int, start: int): void {
        root.wantedMode = "";
        root.wantedOn = enabled;
        root.wantedEnd = end;
        if (!root.canApply) {
            Qt.callLater(root.dropWanted);
            return;
        }
        const cfg = { "enabled": enabled, "end": end, "start": root.hasStart ? Math.max(root.minStart, start) : null };
        root.run(["set", JSON.stringify(cfg)]);
    }

    function chargeFullOnce(value: bool): void {
        root.run([value ? "full" : "resume"]);
    }

    // For a switch that already flipped but changed nothing: take the state along and back
    function bounce(value: bool): void {
        root.wantedOn = value;
        Qt.callLater(root.dropWanted);
    }

    function dropWanted(): void {
        root.wantedOn = null;
        root.wantedEnd = -1;
        root.wantedMode = "";
    }

    // One pkexec at a time; of the changes made meanwhile only the last one matters.
    function run(args): void {
        if (!root.canApply)
            return;
        if (root.busy) {
            root.queued = args;
            return;
        }
        root.busy = true;
        root.lastError = "";
        setProc.command = ["pkexec", root.helperPath].concat(args);
        setProc.running = true;
    }

    function install(): void {
        if (root.busy)
            return;
        root.busy = true;
        root.lastError = "";
        installProc.running = true;
    }

    property bool detectAgain: false
    function refresh(): void {
        // A run already under way may have read the state from before the change
        if (detectProc.running)
            root.detectAgain = true;
        else
            detectProc.running = true;
    }

    function finish(code: int, errorText: string): void {
        root.busy = false;
        if (code !== 0) {
            root.queued = null;
            root.lastError = code === 126 || code === 127
                ? Translation.tr("Authorisation was refused")
                : (errorText.trim().split("\n").pop() || `ii-charge exited with ${code}`);
        }
        if (root.queued) {
            const next = root.queued;
            root.queued = null;
            root.run(next);
            return;
        }
        root.refresh();
        Battery.reloadChargeLimit();
    }

    onWatchersChanged: if (root.watchers > 0) root.refresh()

    Connections {
        target: Battery
        enabled: root.watchers > 0
        function onOnAcChanged() {
            settle.restart();
        }
    }

    // The udev rule puts the limit back right after the unplug; read once it is done
    Timer {
        id: settle
        interval: 1500
        onTriggered: {
            root.refresh();
            Battery.reloadChargeLimit();
        }
    }

    Process {
        id: detectProc
        command: ["python3", "-I", root.repoScript, "detect"]
        onExited: {
            if (!root.detectAgain)
                return;
            root.detectAgain = false;
            Qt.callLater(root.refresh);
        }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.caps = JSON.parse(text);
                } catch (e) {
                    console.warn("[ChargeLimit] detect failed:", e);
                }
                if (!root.busy)
                    root.dropWanted();
            }
        }
    }

    Process {
        id: setProc
        stderr: StdioCollector {
            id: setErr
        }
        onExited: (code, status) => root.finish(code, setErr.text)
    }

    Process {
        id: installProc
        command: ["pkexec", "sh", root.installScript]
        stderr: StdioCollector {
            id: installErr
        }
        onExited: (code, status) => root.finish(code, installErr.text)
    }
}
