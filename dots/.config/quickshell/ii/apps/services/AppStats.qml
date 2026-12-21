pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell

/**
 * Slim AppStats stand-in for standalone apps.
 */
Singleton {
    id: root

    property var dayHistory: ({})
    property var phoneHistory: ({})

    function ensureDates(dates) {}
}
