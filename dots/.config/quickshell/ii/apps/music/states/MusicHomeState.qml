pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

// What the home says instead of its blocks: the backend being installed, or why nothing loaded.
ColumnLayout {
    id: root
    property string status: ""
    readonly property var setup: MusicStore.backend.setup
    readonly property bool preparing: MusicStore.backend.preparing && ["loading", "idle"].includes(status)
    readonly property string reason: {
        switch (MusicStore.homeError) {
        case "network": return Translation.tr("No connection. It tries again by itself when the network is back");
        case "server": return Translation.tr("The service is having trouble. Try again in a moment");
        case "backend": return setup?.reason === "corrupted" ? Translation.tr("The download of the playback engine was damaged. Try again")
            : Translation.tr("The playback engine could not be installed. Update the shell, or install Java (JDK 21 or newer) to build it here");
        default: return "";
        }
    }
    visible: preparing || ["error", "expired", "empty"].includes(status)
    spacing: MusicStyle.gap

    MusicEmptyState {
        Layout.alignment: Qt.AlignHCenter
        kind: root.preparing ? "empty" : root.status
        symbol: root.preparing ? "download" : kind === "error" && MusicStore.homeError === "network" ? "wifi_off" : ""
        title: root.preparing ? Translation.tr("Getting the player ready")
            : kind === "error" ? Translation.tr("Could not load")
            : kind === "expired" ? Translation.tr("Your session expired") : Translation.tr("Nothing here yet")
        text: root.preparing ? (root.setup?.state === "building"
                ? Translation.tr("Building the playback engine on this computer. It can take a few minutes")
                : Translation.tr("Downloading the playback engine. This happens only once"))
            : kind === "empty" ? Translation.tr("The service sent no sections for this filter")
            : kind === "error" ? root.reason : ""
        actionLabel: root.preparing ? "" : kind === "expired" ? Translation.tr("Reconnect") : Translation.tr("Try again")
        onAction: root.status === "expired" ? MusicStore.signIn() : MusicStore.reload(MusicStore.homeFilter)
    }
    StyledProgressBar {
        Layout.alignment: Qt.AlignHCenter
        Layout.preferredWidth: MusicStyle.toastWidth / 2
        visible: root.preparing && root.setup?.state === "downloading"
        value: (root.setup?.percent || 0) / 100
    }
}
