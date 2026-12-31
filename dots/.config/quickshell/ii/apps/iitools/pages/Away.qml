import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.iitools.components
import qs.monitor

/// Instead of a page, while there is no phone to show: why, and the way out of it.
Item {
    id: root
    readonly property string why: ToolsStore.absence
    property bool looking: false
    readonly property var says: ({
        starting: { icon: "phonelink_ring", shape: MaterialShape.Shape.Cookie9Sided, title: Translation.tr("Looking for the phone"), body: "" },
        noShell: { icon: "desktop_access_disabled", shape: MaterialShape.Shape.Cookie6Sided, title: Translation.tr("The shell is not running"), body: Translation.tr("The phone is linked to the shell, and this window shows what it knows. Open the shell and the phone comes back here by itself.") },
        off: { icon: "sync_disabled", shape: MaterialShape.Shape.Cookie6Sided, title: Translation.tr("The integration is off"), body: Translation.tr("Turn ii tools on to bring back the phone's notifications, files and screen."),
            main: Translation.tr("Turn ii tools on"), icon1: "power_settings_new", run: () => PhoneLink.ask("service", "iiTools"), second: Translation.tr("Open settings"), run2: () => ToolsStore.go("settings") },
        unpaired: { icon: "phonelink_erase", shape: MaterialShape.Shape.Cookie7Sided, title: Translation.tr("No phone paired"), body: Translation.tr("Pair the phone with ii tools or KDE Connect. Its notifications, clipboard, files and screen show here."),
            main: Translation.tr("Pair with ii tools"), icon1: "qr_code_2", run: () => ToolsStore.openPairing(), second: PhoneLink.device.service === "kdeconnect" ? "" : Translation.tr("Use KDE Connect"), run2: () => PhoneLink.ask("service", "kdeconnect") },
        away: { icon: "phonelink_off", shape: MaterialShape.Shape.Cookie9Sided, title: Translation.tr("%1 is not connected").arg(ToolsStore.phoneName), body: Translation.tr("Open ii tools on the phone, or put both devices on the same network. The USB cable works too."),
            main: Translation.tr("Look again"), icon1: "refresh", run: () => root.look(), second: Translation.tr("Change device"), run2: () => ToolsStore.toggleSheet("devices") }
    })[root.why] ?? ({ icon: "", title: "", body: "", shape: MaterialShape.Shape.Circle })

    function look(): void {
        root.looking = true;
        PhoneLink.ask("device.refresh");
        enough.restart();
    }
    Timer {
        id: enough
        interval: 4000
        onTriggered: {
            root.looking = false;
            ToolsStore.say(Translation.tr("The phone has not answered yet"), false);
        }
    }
    NeuralCard {
        anchors.fill: parent
        radius: MonitorStyle.radiusCard
        busy: root.looking || root.why === "starting"
        outcome: root.why === "starting" ? NeuralCard.Outcome.Settled : NeuralCard.Outcome.Failed
        BigMessage {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: -40
            width: Math.min(460, parent.width - 48)
            icon: root.says.icon
            shape: root.says.shape
            title: root.says.title
            body: root.says.body
            NeuralButton {
                visible: root.says.main !== undefined
                tone: NeuralButton.Tone.Primary
                materialIcon: root.says.icon1 ?? ""
                mainText: root.says.main ?? ""
                textWidth: 125
                busy: root.looking
                onClicked: root.says.run()
            }
            TextButton {
                visible: (root.says.second ?? "") !== ""
                height: 50
                text: root.says.second ?? ""
                onClicked: root.says.run2()
            }
        }
    }
}
