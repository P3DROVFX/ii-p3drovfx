import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.monitor
import qs.monitor.components

/// The link itself: whether a phone is here, and the code that brings another one.
NeuralCard {
    id: root
    readonly property var pairing: PhoneLink.link.pairing
    readonly property bool asked: root.pairing !== null || PhoneLink.link.asked
    readonly property bool ii: PhoneLink.device.service === "iiTools"
    readonly property bool narrow: root.width < 560
    property int remaining: 0
    radius: MonitorStyle.radiusCard
    busy: root.asked
    implicitHeight: Math.max(words.height, code.visible && !root.narrow ? code.height : 0) + 52 + (root.narrow && code.visible ? code.height + 20 : 0)

    Timer {
        interval: 1000
        repeat: true
        triggeredOnStart: true
        running: root.pairing !== null
        onTriggered: root.remaining = Math.max(0, root.pairing.expires - Date.now())
    }
    Column {
        id: words
        x: 28
        y: 26
        width: (root.narrow || !code.visible ? root.width - 28 : code.x - 24) - x
        spacing: 12
        Flow {
            width: parent.width
            spacing: 8
            NeuralPill { accented: true; icon: root.ii ? "lock" : PhoneLink.device.service === "off" ? "sync_disabled" : "devices"; label: root.ii ? Translation.tr("Encrypted link") : PhoneLink.device.service === "off" ? Translation.tr("Integration is off") : "KDE Connect" }
            NeuralPill { icon: "extension"; label: Translation.tr("%1 of %2 modules").arg(ToolsOptions.modulesOn).arg(ToolsOptions.modulePaths.length) }
        }
        MText {
            width: parent.width
            text: root.pairing ? Translation.tr("Scan with ii tools") : ToolsStore.absence === "unpaired" ? Translation.tr("Bring your Android here") : ToolsStore.connected ? Translation.tr("%1 is here").arg(ToolsStore.phoneName)
                : PhoneLink.link.peers.length > 0 ? Translation.tr("%1 phones paired").arg(PhoneLink.link.peers.length) : Translation.tr("Bring your Android here")
            size: 38
            leading: 42
            wrapMode: Text.Wrap
            maximumLineCount: 3
            axes: MonitorStyle.axesWide
        }
        MText {
            width: Math.min(620, parent.width)
            text: root.pairing ? Translation.tr("Open ii tools on the phone and tap Scan QR code, on the same network, on Tailscale or over the USB cable. The code expires in %1.").arg(ToolsFormat.clock(root.remaining))
                : root.asked ? Translation.tr("Getting the code ready…")
                : ToolsStore.connected ? Translation.tr("Connected through ii's encrypted link. You can pair another phone whenever you want.")
                : PhoneLink.link.peers.length > 0 ? Translation.tr("Waiting for a paired phone on the network, the USB cable or Tailscale.") : Translation.tr("Install ii tools on a phone with Android 12 or newer and pair it with a QR code.")
            leading: 22
            wrapMode: Text.Wrap
            tabular: false
        }
        MText {
            visible: (PhoneLink.link.error ?? "") !== ""
            width: parent.width
            text: PhoneLink.link.error ?? ""
            size: 13
            wrapMode: Text.Wrap
            color: MonitorStyle.er
        }
        Flow {
            width: parent.width
            spacing: 8
            NeuralButton {
                tone: NeuralButton.Tone.Primary
                textWidth: 125
                mainText: root.asked ? Translation.tr("Close code") : PhoneLink.link.peers.length > 0 ? Translation.tr("Pair another phone") : Translation.tr("Pair phone")
                onClicked: PhoneLink.ask(root.asked ? "link.cancel" : "link.pair")
            }
            NeuralButton {
                visible: root.pairing !== null
                lightIndex: 1
                materialIcon: "content_copy"
                mainText: Translation.tr("Copy link")
                onClicked: ToolsStore.copy(root.pairing.url, Translation.tr("Pairing link copied"))
            }
        }
    }
    StyledQrCode {
        id: code
        visible: root.asked
        x: root.narrow ? 28 : root.width - width - 28
        y: root.narrow ? words.y + words.height + 20 : (root.height - height) / 2
        implicitSize: 176
        radius: 23
        matrix: root.pairing ? QrCode.fromRows(root.pairing.qr) : null
        busy: root.pairing === null
    }
}
