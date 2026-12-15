pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

/**
 * Wrapper around `scripts/texteditor/system_integration.sh` (§10.2).
 * Always reflects real system status from xdg-mime / .desktop files, never optimistic.
 */
Item {
    id: root

    property bool busy: false
    property string errorText: ""
    property bool desktopInstalled: false
    property bool showInLauncher: false
    property bool defaultMarkdown: false
    property bool defaultText: false
    property string currentMarkdown: ""
    property string currentText: ""
    property string previousMarkdown: ""
    property string previousText: ""
    property bool xdgMimeAvailable: true

    readonly property string scriptPath: `${Directories.scriptPath}/texteditor/system_integration.sh`

    function _run(args): void {
        if (proc.running)
            return;
        root.busy = true;
        root.errorText = "";
        proc.command = ["bash", root.scriptPath].concat(args);
        proc.running = true;
    }

    function refreshStatus(): void {
        _run(["status"]);
    }

    function setShowInLauncher(show: bool): void {
        if (show)
            _run(["install-desktop"]);
        else if (root.defaultMarkdown || root.defaultText)
            _run(["install-desktop", "--hidden"]);
        else
            _run(["uninstall-desktop"]);
    }

    function setDefaultMarkdown(enable: bool): void {
        _run([enable ? "enable-default" : "disable-default", "markdown"]);
    }

    function setDefaultText(enable: bool): void {
        _run([enable ? "enable-default" : "disable-default", "text"]);
    }

    function openShellShortcuts(): void {
        Quickshell.execDetached([
            "qs", "-c", "ii", "ipc", "call", "settings", "openPage", "hyprland", "shortcuts"
        ]);
    }

    Process {
        id: proc
        stdout: StdioCollector { id: outCol }
        stderr: StdioCollector { id: errCol }
        onExited: code => {
            root.busy = false;
            const raw = String(outCol.text || "").trim();
            if (!raw) {
                root.errorText = String(errCol.text || "").trim() || "Integration script failed";
                return;
            }
            try {
                const data = JSON.parse(raw);
                if (!data.ok) {
                    root.errorText = String(data.error ?? "Integration error");
                    if (data.xdgMimeAvailable === false)
                        root.xdgMimeAvailable = false;
                    return;
                }
                root.desktopInstalled = Boolean(data.desktopInstalled);
                root.showInLauncher = Boolean(data.showInLauncher);
                root.defaultMarkdown = Boolean(data.defaultMarkdown);
                root.defaultText = Boolean(data.defaultText);
                root.currentMarkdown = String(data.currentMarkdown ?? "");
                root.currentText = String(data.currentText ?? "");
                root.previousMarkdown = String(data.previousMarkdown ?? "");
                root.previousText = String(data.previousText ?? "");
                root.xdgMimeAvailable = data.xdgMimeAvailable !== false;
                root.errorText = "";
            } catch (e) {
                root.errorText = String(e);
            }
        }
    }
}
