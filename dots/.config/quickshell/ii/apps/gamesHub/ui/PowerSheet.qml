import QtQuick
import Quickshell
import qs.services

HubSheet {
    id: root

    /// The row that was pressed once. Turning off takes two.
    property string armed: ""

    title: HubText.tr("System")
    // Leaving is what this is mostly opened for.
    index: 1
    onIndexChanged: root.armed = ""

    function confirm(what: string): void {
        if (root.armed === what)
            Quickshell.execDetached(["systemctl", what]);
        else
            root.armed = what;
    }

    rows: [
        {
            icon: HubAudio.icon,
            text: HubText.tr("Volume"),
            value: HubAudio.muted ? HubText.tr("Muted") : `${Math.round(HubAudio.volume * 100)}%`,
            act: () => HubAudio.toggleMute(),
            step: way => HubAudio.change(way * 0.05)
        },
        { icon: "logout", text: HubText.tr("Leave gaming mode"), value: GamingMode.leaving ? HubText.tr("Leaving…") : "", act: () => GamingMode.exit() },
        { icon: "bedtime", text: HubText.tr("Sleep"), close: true, act: () => Quickshell.execDetached(["systemctl", "suspend"]) },
        { icon: "restart_alt", text: HubText.tr("Restart"), value: root.armed === "reboot" ? HubText.tr("Press again") : "", act: () => root.confirm("reboot") },
        { icon: "power_settings_new", text: HubText.tr("Turn off"), value: root.armed === "poweroff" ? HubText.tr("Press again") : "", act: () => root.confirm("poweroff") }
    ]
}
