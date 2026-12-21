pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell

/**
 * Standalone PhoneAlarmService bridge (read-only).
 */
Singleton {
    id: root

    property var nextAt: null
    property bool mismatch: false
    property bool reachable: false
    property bool ringing: false

    function refresh() {
        Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "phoneAlarm", "refresh"]);
    }
}
