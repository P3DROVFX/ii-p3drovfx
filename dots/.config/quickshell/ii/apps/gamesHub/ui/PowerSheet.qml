import QtQuick
import Quickshell
import qs.services

HubSheet {
    id: root

    /// The row that was pressed once. Turning off takes two.
    property string armed: ""

    title: HubText.tr("Leave")
    onIndexChanged: root.armed = ""

    function confirm(what: string): void {
        if (root.armed === what)
            Quickshell.execDetached(["systemctl", what]);
        else
            root.armed = what;
    }

    rows: [
        { icon: "logout", text: HubText.tr("Leave gaming mode"), value: GamingMode.leaving ? HubText.tr("Leaving…") : "", act: () => GamingMode.exit() },
        { icon: "bedtime", text: HubText.tr("Sleep"), close: true, act: () => Quickshell.execDetached(["systemctl", "suspend"]) },
        { icon: "restart_alt", text: HubText.tr("Restart"), value: root.armed === "reboot" ? HubText.tr("Press again") : "", act: () => root.confirm("reboot") },
        { icon: "power_settings_new", text: HubText.tr("Turn off"), value: root.armed === "poweroff" ? HubText.tr("Press again") : "", act: () => root.confirm("poweroff") }
    ]
}
