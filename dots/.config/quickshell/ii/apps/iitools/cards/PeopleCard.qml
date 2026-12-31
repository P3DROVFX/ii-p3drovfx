import QtQuick
import qs.services
import qs.iitools
import qs.iitools.components
import qs.monitor
import qs.monitor.components

/// The people who come first: a tap opens their card, with call and message.
Item {
    id: root
    property int columns: 2
    property int rows: 2
    readonly property var stars: PhoneLink.contacts.favorites
    readonly property var items: PhoneLink.contacts.list.filter(c => root.stars.includes(c.id)).slice(0, 4)
    Follow { topics: ["contacts"] }

    CardTitle {
        id: title
        x: 16
        y: 14
        width: parent.width - 32
        text: Translation.tr("Favorite contacts")
        RoundButton { size: 36; quiet: true; icon: "arrow_forward"; text: Translation.tr("See every contact"); onClicked: ToolsStore.go("people") }
    }
    CardNote {
        visible: root.items.length === 0
        anchors { fill: parent; topMargin: 48; margins: 12 }
        icon: "contacts"
        text: PhoneLink.contacts.list.length ? Translation.tr("Mark someone with the star in Contacts and they show here.") : Translation.tr("No contacts found")
    }
    Row {
        id: row
        anchors { left: parent.left; right: parent.right; margins: 16 }
        y: title.y + title.height + Math.max(0, (root.height - title.y - title.height - height) / 2)
        spacing: 4
        Repeater {
            model: root.items
            PersonTile {
                required property var modelData
                required property int index
                width: (row.width - 12) / 4
                person: modelData
                turn: index
                side: Math.min(66, width - 8)
            }
        }
    }
}
