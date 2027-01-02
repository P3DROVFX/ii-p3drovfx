pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell

/**
 * The ways a file can leave this PC right now: the phone service picked in Settings (ii tools
 * or KDE Connect, never both) while its phone is connected, and LocalSend while its receiver
 * runs. The same rule the file manager's "Send to phone" follows, for a surface that shows
 * every way at once.
 */
Singleton {
    id: root

    /** The phone that would get the files, or null. */
    readonly property var phone: {
        const device = KdeConnectService.serviceEnabled ? KdeConnectService.activeDevice : null;
        if (!device || !device.reachable || !device.paired)
            return null;
        // A service just switched in Settings can still have the other one's phone picked.
        const service = device.backend === "iitools" ? "iiTools" : "kdeconnect";
        return service === KdeConnectService.activePhoneService ? device : null;
    }
    readonly property bool phoneReady: root.phone !== null

    /**
     * The receiver switch in Settings → LocalSend, on and running. A send stops the receiver
     * for as long as it lasts (see LocalSend.sendToDevice), which is not LocalSend going away.
     * Without pyte it can receive but not send.
     */
    readonly property bool localSendReady: LocalSend.available
        && (LocalSend.serverRunning || LocalSend.sending)
        && !(LocalSend.pyteChecked && !LocalSend.pyteAvailable)
}
