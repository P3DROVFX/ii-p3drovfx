pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell

/**
 * Standalone RemindersSync IPC bridge.
 */
Singleton {
    id: root

    property bool syncing: false
    property string lastError: ""
    property string statusText: ""

    function syncNow() {
        Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "remindersSync", "sync"]);
    }
}
