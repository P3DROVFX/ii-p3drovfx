pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell

/**
 * Slim IiLinkService stand-in for standalone apps.
 */
Singleton {
    id: root

    property bool usageEnabled: false
    property bool connected: false

    function requestPhoneUsage() {}
}
