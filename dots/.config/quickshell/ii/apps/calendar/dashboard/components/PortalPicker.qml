import QtQuick
import QtQuick.Dialogs
import Quickshell
import Quickshell.Io
import qs.modules.common

/**
 * Files or a folder through xdg-desktop-portal's FileChooser, so the user's
 * own picker opens (portals.conf; ii-filemanager here) rather than Qt's
 * dialog. Qt's dialog is only the fallback when no portal answers.
 *
 *   picker.pickFolder(title, start, path => ...)
 *   picker.pickFile(title, start, path => ...)
 */
Item {
    id: root

    property var _callback: null
    property bool _directory: false
    property string _title: ""
    readonly property bool busy: pick.running

    function pickFolder(title: string, start: string, callback): void {
        root._open(true, title, start, callback);
    }

    function pickFile(title: string, start: string, callback): void {
        root._open(false, title, start, callback);
    }

    function _open(directory: bool, title: string, start: string, callback): void {
        if (pick.running)
            return;
        root._callback = callback;
        root._directory = directory;
        root._title = title;
        const command = ["python3", `${Directories.scriptPath}/portal_pick.py`, "--title", title];
        if (directory)
            command.push("--directory");
        if (start)
            command.push("--folder", start);
        pick.command = command;
        pick.running = true;
    }

    function _deliver(path: string): void {
        const callback = root._callback;
        root._callback = null;
        if (callback && path)
            callback(path);
    }

    Process {
        id: pick
        stdout: StdioCollector {
            id: output
        }
        onExited: code => {
            if (code === 2) {
                // No portal: Qt's own dialog.
                if (root._directory) {
                    folderDialog.title = root._title;
                    folderDialog.open();
                } else {
                    fileDialog.title = root._title;
                    fileDialog.open();
                }
                return;
            }
            root._deliver(code === 0 ? String(output.text).split("\n")[0].trim() : "");
        }
    }

    FileDialog {
        id: fileDialog
        onAccepted: root._deliver(decodeURIComponent(String(fileDialog.selectedFile).replace(/^file:\/\//, "")))
        onRejected: root._callback = null
    }

    FolderDialog {
        id: folderDialog
        onAccepted: root._deliver(decodeURIComponent(String(folderDialog.selectedFolder).replace(/^file:\/\//, "")))
        onRejected: root._callback = null
    }
}
