pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common
import qs.modules.common.functions
import qs.services

/*
 * The Quickshell rebuild a Qt update calls for, offered and run by the shell itself.
 *
 * After a Qt update the running shell keeps the old Qt loaded and works until it
 * restarts, so it can host its own rebuild. The pacman hook
 * (scripts/quickshell-guard/quickshell-qt-check.sh) calls `offer` over IPC once the
 * packages are in. The offer is a notification, so it shows wherever notifications
 * do: on the island, or as a popup without it.
 *
 * ii's own package (quickshell-ii-git) is rebuilt here in the background by
 * qs-build.sh; without a terminal it installs through pkexec, so the password is
 * asked once, by the shell's polkit prompt. The build's progress stays on the
 * island as a progress job, or updates the notification without it. Any other package goes to qs-rebuild.sh
 * in a terminal, which knows the AUR and repository cases.
 */
Singleton {
    id: root

    readonly property string guardDir: `${Directories.scriptPath}/quickshell-guard`
    readonly property string builder: `${Directories.scriptPath}/quickshell-build/qs-build.sh`
    readonly property string logPath: `${FileUtils.trimFileProtocol(Directories.state)}/rebuild.log`

    property bool building: false
    /** The notification on screen (offer, progress or result); 0 for none. */
    property int noticeId: 0
    /** quickshell-ii-git, which qs-build.sh rebuilds. */
    property bool ours: false
    /** "", "build" or "install": the builder's phase, from its step records. */
    property string phase: ""
    property bool waitingForLock: false
    property int compiled: 0
    property int toCompile: 0
    property string lastWarning: ""
    property string lastLine: ""
    /** Reported to ProgressService: the island draws it for as long as it runs. */
    property bool islandJob: false

    IpcHandler {
        target: "quickshellRebuild"

        /** From the pacman hook. "silent" (do not disturb) leaves the warning to the hook. */
        function offer(): string {
            if (Notifications.effectiveSilent)
                return "silent";
            if (!root.building)
                check.running = true;
            return "ok";
        }
    }

    function rebuild(): void {
        if (root.building)
            return;
        root.building = true;
        root.phase = "";
        root.waitingForLock = false;
        root.compiled = 0;
        root.toCompile = 0;
        root.lastWarning = "";
        root.lastLine = "";
        root.islandJob = GlobalStates.islandOwnsProgress;
        if (root.islandJob) {
            if (root.noticeId !== 0)
                Notifications.discardNotification(root.noticeId);
            root.noticeId = 0;
            root._updateProgress();
        } else {
            root._notice(Translation.tr("Rebuilding Quickshell"), root._progressText(), [], -1);
        }
        build.running = true;
    }

    function openTerminal(): void {
        const terminal = Config.options?.apps?.terminal || "kitty -1";
        const cmd = terminal.split(" ").filter(part => part.length > 0);
        cmd.push("-e", "bash", `${root.guardDir}/qs-rebuild.sh`);
        Quickshell.execDetached(cmd);
    }

    // Detached into its own session: `qs kill` takes the shell's children with it.
    // Started through the guard, like Ctrl+Super+R (see hyprland/keybinds.lua).
    function restartShell(): void {
        Quickshell.execDetached(["setsid", "-f", "bash", "-c",
            'qs kill -c ii; MALLOC_CONF=narenas:1 exec "$1" -c ii', "qs-restart", `${root.guardDir}/qs-guard.sh`]);
    }

    function _notice(summary, body, actions, timeout): void {
        if (root.noticeId !== 0)
            Notifications.discardNotification(root.noticeId);
        root.noticeId = Notifications.publishInternalNotification({
            appName: "Quickshell",
            appIcon: "build",
            summary: summary,
            body: body,
            actions: actions,
            expireTimeout: timeout
        }) ?? 0;
    }

    function _percent(): int {
        return root.toCompile > 0 ? Math.floor(100 * root.compiled / root.toCompile) : 0;
    }

    function _progressText(): string {
        if (root.waitingForLock)
            return Translation.tr("Waiting for another package transaction to finish, then it asks for your password.");
        if (root.phase === "install")
            return Translation.tr("Installing: confirm with your password.");
        if (root.toCompile > 0)
            return Translation.tr("Compiling, %1 %. You can keep working meanwhile.").arg(root._percent());
        return Translation.tr("Preparing the build. You can keep working meanwhile.");
    }

    // Shorter: the island's progress face has one line for it, beside the percentage.
    function _islandText(): string {
        if (root.waitingForLock)
            return Translation.tr("Waiting for pacman");
        if (root.phase === "install")
            return Translation.tr("Installing: confirm with your password");
        return root.toCompile > 0 ? Translation.tr("Compiling") : Translation.tr("Preparing the build");
    }

    function _updateProgress(): void {
        if (root.islandJob) {
            ProgressService.reportShellJob("quickshellRebuild", {
                appName: Translation.tr("Rebuilding Quickshell"),
                icon: "build",
                percent: root._percent(),
                message: root._islandText()
            });
            return;
        }
        const notice = Notifications.findTrackedNotification(root.noticeId);
        const text = root._progressText();
        if (notice && notice.body !== text)
            notice.body = text;
    }

    function _home(path): string {
        const home = FileUtils.trimFileProtocol(Directories.home);
        return path.startsWith(home) ? "~" + path.slice(home.length) : path;
    }

    // `qs --private-check-compat` is the guard's test; `qs-build.sh check` prints
    // current or outdated only when quickshell-ii-git is the installed package.
    Process {
        id: check
        command: ["bash", "-c", 'out="$(qs --private-check-compat 2>&1)" && exit 0; '
            + 'printf "%s\\n" "$out"; printf "owner %s\\n" "$(bash "$1" check 2>/dev/null)"; exit 1',
            "qs-rebuild-check", root.builder]
        stdout: StdioCollector {
            id: checkOutput
        }
        onExited: code => {
            if (root.building)
                return;
            if (code === 0) {
                // Matches again (a repository build caught up): an earlier offer is moot.
                if (root.noticeId !== 0)
                    Notifications.discardNotification(root.noticeId);
                root.noticeId = 0;
                return;
            }
            const out = checkOutput.text.replace(/\x1b\[[0-9;]*m/g, "");
            const built = out.match(/built against Qt ([0-9.]+)/)?.[1] ?? "";
            const installed = out.match(/updated to Qt ([0-9.]+)/)?.[1] ?? "";
            root.ours = /^owner (current|outdated)$/m.test(out);
            const what = built && installed
                ? Translation.tr("Qt %1 is installed now, and Quickshell was built for Qt %2.").arg(installed).arg(built)
                : Translation.tr("Quickshell no longer matches the installed Qt.");
            root._notice(Translation.tr("Quickshell needs a rebuild"),
                what + " " + Translation.tr("The shell keeps running until it restarts; rebuild it before you log out or reboot."),
                [root.ours ? { identifier: "__qs_qtrebuild_build", text: Translation.tr("Rebuild") }
                    : { identifier: "__qs_qtrebuild_terminal", text: Translation.tr("Rebuild in a terminal") }],
                30000);
        }
    }

    // The builder's records (step, note, warn…; see qs-build.sh) and the tools'
    // own output on one stream, copied to the log for when it fails.
    Process {
        id: build
        command: ["bash", "-c", 'set -o pipefail; mkdir -p "$(dirname "$2")"; '
            + 'QS_BUILD_RECORDS=1 bash "$1" rebuild --yes 2>&1 | tee "$2"',
            "qs-rebuild", root.builder, root.logPath]
        stdout: SplitParser {
            onRead: line => {
                const [kind, text] = line.split("\t");
                // Its sleep prints nothing, so any next line means the wait is over.
                root.waitingForLock = kind === "note" && text.startsWith("Waiting for another package transaction");
                if (kind === "step") {
                    root.phase = text.startsWith("Installing") ? "install" : text.startsWith("Building") ? "build" : root.phase;
                } else if (kind === "warn") {
                    root.lastWarning = text;
                } else if (!["title", "kv", "note", "ask"].includes(kind)) {
                    const ninja = line.match(/^\[(\d+)\/(\d+)\]/);
                    if (ninja) {
                        root.compiled = Number(ninja[1]);
                        root.toCompile = Number(ninja[2]);
                    }
                    if (line.trim().length > 0)
                        root.lastLine = line.trim();
                }
                root._updateProgress();
            }
        }
        onExited: code => {
            root.building = false;
            // The island's job lingers a few seconds with the outcome; the notification
            // below carries what to do next.
            if (root.islandJob)
                ProgressService.finishShellJob("quickshellRebuild", code === 0 ? "completed" : "failed",
                    code === 0 ? Translation.tr("Rebuilt") : Translation.tr("Failed"));
            if (code === 0) {
                root._notice(Translation.tr("Quickshell rebuilt"),
                    Translation.tr("It matches the installed Qt again. The new build runs once the shell restarts."),
                    [{ identifier: "__qs_qtrebuild_restart", text: Translation.tr("Restart the shell") }], 30000);
                return;
            }
            const why = root.lastWarning || root.lastLine || Translation.tr("exit %1").arg(code);
            root._notice(Translation.tr("The Quickshell rebuild failed"),
                why + "\n" + Translation.tr("Log: %1").arg(root._home(root.logPath)),
                [{ identifier: "__qs_qtrebuild_build", text: Translation.tr("Try again") },
                    { identifier: "__qs_qtrebuild_terminal", text: Translation.tr("Rebuild in a terminal") }],
                30000);
        }
    }

    Connections {
        target: Notifications
        function onInternalActionInvoked(identifier, notificationId, payload) {
            if (identifier === "__qs_qtrebuild_build")
                root.rebuild();
            else if (identifier === "__qs_qtrebuild_terminal")
                root.openTerminal();
            else if (identifier === "__qs_qtrebuild_restart")
                root.restartShell();
        }
    }
}
