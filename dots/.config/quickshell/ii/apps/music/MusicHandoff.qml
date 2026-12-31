pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io

// What another process of the app left for this one to go on from (see MusicSwap). It depends on
// nothing of the app: the backend and the stores read it while they are being created.
Singleton {
    id: root
    readonly property string folder: Quickshell.env("XDG_RUNTIME_DIR") || ""
    readonly property string incomingPath: Quickshell.env("II_MUSIC_HANDOFF") || ""
    property var incoming: null             // what the other process left, null on a normal start
    property bool alone: incoming === null  // the other process is gone: its MPRIS name is free
    property bool leaving: false            // this process is handing over (MusicSwap): start nothing in it

    FileView {
        id: inFile
        path: root.incomingPath
        blockLoading: true
        printErrors: false
    }
    Component.onCompleted: {
        if (!root.incomingPath) return;
        try { root.incoming = JSON.parse(inFile.text()); } catch (e) { root.incoming = null; }
        Quickshell.execDetached(["rm", "-f", "--", root.incomingPath]);
        // Already read (a hot reload of this process): a normal start, with a backend of its own.
        if (!root.incoming?.socket) root.incoming = null;
    }
}
