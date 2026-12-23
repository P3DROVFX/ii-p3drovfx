pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io

/**
 * The trash: how many things are in it and the ways in and out. The home trash
 * is watched live; those of other drives, which emptying clears too, are asked
 * for when that one changes and by refresh().
 */
Singleton {
    id: root

    readonly property string folder: {
        const data = Quickshell.env("XDG_DATA_HOME");
        return (data ? data : Quickshell.env("HOME") + "/.local/share") + "/Trash/files";
    }
    readonly property int count: root._home + root._elsewhere
    /** From the request until the trash is empty or the command gave up. */
    readonly property bool emptying: emptyProc.running

    property bool _ready: false
    readonly property int _home: root._ready ? model.count : 0
    property int _elsewhere: 0
    on_HomeChanged: settle.restart()
    // A sandboxed shell shares the user's home: it only looks.
    readonly property bool _sandboxed: Quickshell.env("II_SANDBOX") === "1"

    function refresh(): void {
        if (!root._sandboxed && root._ready)
            listProc.running = true;
    }
    /** Shows the trash in the user's default file manager. */
    function open(): void {
        Quickshell.execDetached(["bash", Quickshell.shellPath("scripts/filemanager/open_trash.sh")]);
    }
    /** Deletes what is in the trash for good. */
    function empty(): void {
        if (root._sandboxed || emptyProc.running)
            return;
        emptyProc.running = true;
    }
    /** Moves local files, given as urls or paths, to the trash. */
    function trash(files): void {
        const targets = Array.from(files ?? []).map(file => String(file)).filter(file => file.startsWith("file://") || file.startsWith("/"));
        if (targets.length > 0 && !root._sandboxed)
            Quickshell.execDetached(["gio", "trash", "--"].concat(targets));
    }

    Process {
        id: emptyProc
        command: ["gio", "trash", "--empty"]
        onExited: settle.restart()
    }
    Timer {
        id: settle
        interval: 700
        onTriggered: root.refresh()
    }
    Process {
        id: listProc
        command: ["gio", "list", "-h", "trash:///"]
        stdout: StdioCollector {
            onStreamFinished: root._elsewhere = Math.max(0, this.text.split("\n").filter(line => line.length > 0).length - root._home)
        }
    }
    // A folder that does not exist yet cannot be watched.
    Process {
        running: true
        command: root._sandboxed ? ["true"] : ["mkdir", "-p", "-m", "700", root.folder]
        onExited: {
            root._ready = true;
            settle.restart();
        }
    }
    FolderListModel {
        id: model
        folder: root._ready ? "file://" + root.folder : ""
        showDirs: true
        showFiles: true
        showHidden: true
        showDotAndDotDot: false
        sortField: FolderListModel.Unsorted
    }
}
