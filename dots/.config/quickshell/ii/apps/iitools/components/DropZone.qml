import QtQuick
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.monitor
import qs.monitor.components

/// Files dropped anywhere on the window wait here for one confirmation, then go to the phone.
DropArea {
    id: root
    property var staged: []
    property int sent: -1 // how many went, -1 while nobody asked
    readonly property bool sending: root.sent >= 0
    enabled: ToolsStore.connected && !root.sending && !ToolsStore.editing
    keys: ["text/uri-list"]
    onDropped: drop => {
        root.staged = Array.from(drop.urls).map(String).filter(u => u.startsWith("file:"));
        drop.accept();
    }
    function name(url: string): string {
        try {
            return decodeURIComponent(url).split("/").filter(Boolean).pop();
        } catch (e) {
            return url.split("/").pop();
        }
    }
    function close(): void {
        root.staged = [];
        root.sent = -1;
    }

    Timer { // one at a time: the link queues them, and each one says it went
        interval: 350
        repeat: true
        running: root.sending
        onTriggered: {
            if (root.sent < root.staged.length)
                PhoneLink.ask("device.sendFile", root.staged[root.sent++]);
            else
                root.close();
        }
    }
    Loader {
        anchors.fill: parent
        active: root.containsDrag || root.staged.length > 0
        sourceComponent: Rectangle {
            color: MonitorStyle.alpha(MonitorStyle.bg, 0.94)
            TapHandler {} // nothing under it takes the click
            BigMessage {
                anchors.centerIn: parent
                width: Math.min(460, parent.width - 48)
                icon: root.containsDrag ? "upload_file" : root.sending ? "send" : root.staged.length > 1 ? "file_copy" : "draft"
                shape: root.containsDrag ? MaterialShape.Shape.SoftBurst : root.sending ? MaterialShape.Shape.Sunny : MaterialShape.Shape.Cookie12Sided
                tone: root.containsDrag || root.sending ? "primary" : "container"
                title: root.containsDrag ? Translation.tr("Drop the file here") : root.sending ? Translation.tr("Sending files…")
                    : root.staged.length === 1 ? root.name(root.staged[0]) : Translation.tr("%1 files selected").arg(root.staged.length)
                body: root.containsDrag ? Translation.tr("Ready to send with %1").arg(PhoneLink.device.backend)
                    : root.sending ? `${Math.min(root.sent, root.staged.length)}/${root.staged.length}` : Translation.tr("Ready to send to %1").arg(ToolsStore.phoneName)
                TextButton {
                    visible: root.staged.length > 0 && !root.sending && !root.containsDrag
                    tone: "dashed"
                    icon: "close"
                    text: Translation.tr("Cancel")
                    width: 150
                    onClicked: root.close()
                }
                TextButton {
                    visible: root.staged.length > 0 && !root.sending && !root.containsDrag
                    tone: "primary"
                    icon: "send"
                    text: Translation.tr("Send")
                    width: 150
                    onClicked: root.sent = 0
                }
            }
        }
    }
}
