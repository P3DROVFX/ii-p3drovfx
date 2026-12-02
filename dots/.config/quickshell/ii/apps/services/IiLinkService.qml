pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

/**
 * Slim IiLinkService stand-in for standalone apps.
 *
 * The shell's real IiLinkService owns the network (the `ii_link` helper) and
 * pushes the phone's calendar to CalendarService. An app must never boot that
 * helper (it would drag in half the shell), so this stand-in only reports what
 * the shell already wrote to disk: whether a phone is paired (peers.json). The
 * calendar feed itself is read by CalendarService from the shell's cache
 * (calendar.json), which the shell keeps current while the phone is connected.
 */
Singleton {
    id: root

    property bool usageEnabled: false
    property bool connected: false
    /// A phone is paired (the shell's helper wrote peers.json).
    property bool hasPeers: false

    function requestPhoneUsage() {}

    FileView {
        id: peersFile
        path: Directories.phonePeersPath
        printErrors: false
        onLoaded: root.hasPeers = peersFile.text().trim().length > 0
    }
}