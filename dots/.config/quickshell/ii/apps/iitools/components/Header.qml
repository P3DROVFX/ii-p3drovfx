import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.monitor
import qs.monitor.components

/// Where one is, which phone it is about, and the page's own button.
RowLayout {
    id: root
    /// "" | "device" shrinks to its shape | "tiny" is a phone-wide window.
    property bool compact: false
    property bool tiny: false
    signal closed

    readonly property var names: ({
        home: ["ii tools", MaterialShape.Shape.Cookie9Sided], screen: [Translation.tr("Screen & apps"), MaterialShape.Shape.Cookie12Sided],
        camera: [Translation.tr("Camera & mic"), MaterialShape.Shape.Flower], gallery: [Translation.tr("Gallery"), MaterialShape.Shape.Clover4Leaf],
        people: [Translation.tr("Contacts"), MaterialShape.Shape.Cookie7Sided], settings: [Translation.tr("Settings"), MaterialShape.Shape.Sunny]
    })
    readonly property int alerts: PhoneLink.notifs.groups.reduce((n, g) => n + g.items.length, 0)
    readonly property int inUse: (ToolsStore.mirrorState === "live") + ToolsStore.cameraOn + ToolsStore.micOn
    readonly property string line: {
        if (ToolsStore.editing)
            return Translation.tr("%1 cards on Home · %2 out").arg(ToolsStore.cards.length).arg(ToolsStore.hiddenCards.length);
        if (ToolsStore.page === "settings")
            return ToolsOptions.categories.find(c => c.id === ToolsStore.category)?.name ?? "";
        if (ToolsStore.absence === "starting")
            return "";
        if (!ToolsStore.connected)
            return ToolsStore.absence === "off" ? Translation.tr("Integration is off") : ToolsStore.absence === "noShell" ? Translation.tr("The shell is not running") : Translation.tr("No connection to the phone");
        const count = PhoneLink.gallery.total;
        return ({
            home: root.alerts > 0 ? Translation.tr("%1 notifications · %2").arg(root.alerts).arg(root.inUse > 0 ? Translation.tr("%1 in use now").arg(root.inUse) : Translation.tr("nothing in use")) : root.inUse > 0 ? Translation.tr("%1 in use now").arg(root.inUse) : Translation.tr("All caught up"),
            screen: `${ToolsStore.mirrorState === "live" ? Translation.tr("Mirror on") : ToolsStore.mirrorState === "busy" ? Translation.tr("Connecting…") : Translation.tr("Mirror off")} · ${PhoneLink.apps.running.length === 1 ? Translation.tr("1 app open") : Translation.tr("%1 apps open").arg(PhoneLink.apps.running.length)}`,
            camera: `${ToolsStore.cameraOn ? Translation.tr("Camera on") : Translation.tr("Camera off")} · ${ToolsStore.micOn ? Translation.tr("microphone on") : Translation.tr("microphone off")}`,
            gallery: PhoneLink.gallery.state === "setup" ? Translation.tr("Still to be turned on, on the phone") : count >= 0 ? Translation.tr("%1 photos and videos").arg(ToolsFormat.number(count)) : Translation.tr("Photos and videos"),
            people: !PhoneLink.contacts.enabled ? Translation.tr("Sync is off") : PhoneLink.contacts.hidden > 0 ? Translation.tr("%1 contacts · %2 hidden").arg(PhoneLink.contacts.list.length).arg(PhoneLink.contacts.hidden) : Translation.tr("%1 contacts").arg(PhoneLink.contacts.list.length)
        })[ToolsStore.page] ?? "";
    }
    readonly property string deviceLine: ToolsStore.connected ? ToolsStore.linkLabel
        : ({ off: Translation.tr("Integration is off"), unpaired: Translation.tr("Tap to pair"), away: Translation.tr("Disconnected · paired") })[ToolsStore.absence] ?? "…"

    spacing: 8

    Mark {
        Layout.preferredWidth: 46
        Layout.preferredHeight: 46
        shape: root.names[ToolsStore.page][1]
    }
    ColumnLayout {
        Layout.fillWidth: true
        Layout.leftMargin: 6
        spacing: 0
        MText {
            Layout.fillWidth: true
            text: root.names[ToolsStore.page][0]
            size: root.tiny ? 21 : 30
            leading: root.tiny ? 26 : 34
            axes: MonitorStyle.axesStrong
        }
        MText {
            Layout.fillWidth: true
            visible: text !== ""
            text: root.line
            size: 13
            leading: 18
            tabular: false
            color: MonitorStyle.sub
        }
    }

    DynCard {
        id: device
        Layout.preferredHeight: 48
        Layout.preferredWidth: deviceRow.implicitWidth + 6 + (root.tiny ? 8 : 14)
        radii: 24
        base: ToolsStore.sheet === "devices" ? MonitorStyle.l2 : MonitorStyle.l1
        clickable: true
        label: Translation.tr("Change device")
        onClicked: ToolsStore.toggleSheet("devices")
        RowLayout {
            id: deviceRow
            anchors.verticalCenter: parent.verticalCenter
            x: 6
            spacing: 10
            ShapeBadge {
                size: 36
                iconSize: 19
                shape: ToolsStore.connected ? MonitorStyle.shapes.cookie9 : MonitorStyle.shapes.circle
                icon: ToolsStore.phone ? (ToolsStore.phone.type === "tablet" ? "tablet_android" : "smartphone") : "phonelink_off"
                color: ToolsStore.connected ? MonitorStyle.p : MonitorStyle.alpha(MonitorStyle.tx, 0.1)
                iconColor: ToolsStore.connected ? MonitorStyle.onp : MonitorStyle.tx
            }
            ColumnLayout {
                visible: !root.compact
                spacing: 0
                MText {
                    Layout.maximumWidth: 220
                    text: ToolsStore.phone ? ToolsStore.phoneName : Translation.tr("No phone")
                    leading: 19
                    axes: MonitorStyle.axesStrong
                }
                MText {
                    Layout.maximumWidth: 220
                    text: root.deviceLine
                    size: 13
                    leading: 16
                    color: MonitorStyle.sub
                }
            }
            Rectangle {
                visible: ToolsStore.connected && ToolsStore.phone.charge >= 0
                implicitWidth: charge.implicitWidth + 16
                implicitHeight: 22
                radius: 9
                color: MonitorStyle.p
                Row {
                    id: charge
                    anchors.centerIn: parent
                    spacing: 4
                    MaterialSymbol {
                        anchors.verticalCenter: parent.verticalCenter
                        text: ToolsStore.phone?.charging ? "bolt" : "battery_android_full"
                        iconSize: 14
                        fill: 1
                        color: MonitorStyle.onp
                    }
                    MText {
                        text: ToolsStore.phone?.charge ?? ""
                        size: 13
                        axes: MonitorStyle.axesValue
                        color: MonitorStyle.onp
                    }
                }
            }
            MaterialSymbol {
                visible: !root.tiny
                text: "expand_more"
                iconSize: 20
                color: MonitorStyle.sub
            }
        }
    }

    RoundButton {
        readonly property string sheet: ({ screen: "mirror", camera: "camera" })[ToolsStore.page] ?? ""
        readonly property bool home: ToolsStore.page === "home"
        visible: ToolsStore.connected && (home || sheet !== "")
        icon: ToolsStore.editing ? "check" : home ? "dashboard_customize" : "tune"
        text: ToolsStore.editing ? Translation.tr("Finish editing") : home ? Translation.tr("Edit Home") : sheet === "mirror" ? Translation.tr("Screen options") : Translation.tr("Camera options")
        base: ToolsStore.editing ? MonitorStyle.p : MonitorStyle.sc
        ink: ToolsStore.editing ? MonitorStyle.onp : MonitorStyle.onsc
        onClicked: {
            if (home) {
                ToolsStore.editing = !ToolsStore.editing;
                ToolsStore.sheet = ToolsStore.editing && !root.compact ? "cards" : "";
            } else {
                ToolsStore.toggleSheet(sheet);
            }
        }
    }
    RoundButton {
        visible: !root.compact
        icon: "close"
        text: Translation.tr("Close")
        onClicked: root.closed()
    }
}
