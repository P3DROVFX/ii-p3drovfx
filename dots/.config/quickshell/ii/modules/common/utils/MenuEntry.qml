import QtQuick
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions

/**
 * Whether one of the shell's apps has a .desktop file, for launchers other than the shell's own
 * search, and the way to add it or take it out. `script` answers to status, install and
 * uninstall with {"installed": true|false} (scripts/iitools/menu_entry.sh).
 */
Process {
    id: root
    required property string script // under scripts/
    property bool installed: false

    function toggle(): void {
        root._run(root.installed ? "uninstall" : "install");
    }
    function _run(action: string): void {
        if (root.running)
            return;
        root.command = [`${FileUtils.trimFileProtocol(Directories.scriptPath)}/${root.script}`, action];
        root.running = true;
    }

    Component.onCompleted: root._run("status")
    stdout: StdioCollector {
        onStreamFinished: {
            try {
                root.installed = JSON.parse(this.text).installed === true;
            } catch (e) {}
        }
    }
}
