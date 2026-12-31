import QtQuick
import qs.services
import qs.iitools
import qs.iitools.components
import qs.monitor

/// What is live on the phone, and its notifications.
Item {
    id: root
    property int columns: 2
    property int rows: 6
    /// Let everything show and the page scroll, instead of a list inside a card.
    property bool open: false
    readonly property real fullHeight: root.open ? list.y + list.contentHeight + 12 : 0
    readonly property var groups: PhoneLink.notifs.groups
    readonly property var lives: PhoneLink.notifs.lives
    property var opened: ({})
    property bool syncing: false

    CardTitle {
        id: title
        x: 12
        y: 14
        width: parent.width - 24
        text: Translation.tr("Now")
        RoundButton {
            size: 36
            quiet: true
            icon: "sync"
            spinning: root.syncing
            text: Translation.tr("Sync notifications")
            onClicked: {
                root.syncing = true;
                rest.restart();
                PhoneLink.ask("notifs.sync");
            }
            Timer { id: rest; interval: 1200; onTriggered: root.syncing = false }
        }
        RoundButton {
            size: 36
            quiet: true
            icon: "delete_sweep"
            enabled: root.groups.length > 0
            text: Translation.tr("Clear the phone's notifications")
            onClicked: PhoneLink.ask("notifs.clear")
        }
    }
    CardNote {
        visible: root.groups.length === 0 && root.lives.length === 0
        anchors { fill: parent; topMargin: 56; margins: 12 }
        icon: "notifications_active"
        text: PhoneLink.option("iiTools.notifications.enable", true) || !PhoneLink.device.isIi
            ? Translation.tr("No notifications from the phone. If one is missing, check Notification access for ii tools on the phone.")
            : Translation.tr("Notifications are off in Settings → Modules.")
    }
    Scroller {
        id: list
        anchors { left: parent.left; right: parent.right; top: title.bottom; bottom: parent.bottom; leftMargin: 12; rightMargin: 12; topMargin: 10 }
        interactive: !root.open
        spacing: 8
        end: 12
        Repeater {
            model: root.lives
            LiveCard {
                required property var modelData
                live: modelData
                width: list.width
            }
        }
        Repeater {
            model: root.groups
            NotifGroup {
                required property var modelData
                group: modelData
                width: list.width
                open: root.opened[modelData.app] === true
                onToggled: root.opened = Object.assign({}, root.opened, { [modelData.app]: !open })
            }
        }
    }
}
