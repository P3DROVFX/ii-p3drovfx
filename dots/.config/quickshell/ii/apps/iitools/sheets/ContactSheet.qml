import QtQuick
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.iitools.components
import qs.monitor
import qs.monitor.components

/// One person: their numbers and addresses, and what the phone can do with them.
Sheet {
    id: root
    readonly property int at: PhoneLink.contacts.list.findIndex(c => c.id === ToolsStore.contact)
    readonly property var person: PhoneLink.contacts.list[root.at] ?? ({ id: "", name: "", org: "", photo: "", phones: [], mails: [] })
    readonly property bool starred: PhoneLink.contacts.favorites.includes(root.person.id)
    readonly property int count: root.person.phones.length + root.person.mails.length
    readonly property var kinds: ({ cell: Translation.tr("Mobile"), mobile: Translation.tr("Mobile"), home: Translation.tr("Residential"), work: Translation.tr("Work") })
    title: Translation.tr("Contact")
    Follow { topics: ["contacts"] }
    actions: RoundButton {
        quiet: true
        checked: root.starred
        icon: "star"
        text: root.starred ? Translation.tr("Remove %1 from favorites").arg(root.person.name) : Translation.tr("Add %1 to favorites").arg(root.person.name)
        onClicked: PhoneLink.ask("contacts.star", root.person.id)
    }
    Column {
        width: root.scroller.width
        spacing: 12
        Face { anchors.horizontalCenter: parent.horizontalCenter; size: 128; person: root.person; turn: Math.max(0, root.at) }
        Column {
            width: parent.width
            bottomPadding: 8
            MText { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: root.person.name; size: 24; leading: 28; wrapMode: Text.Wrap; tabular: false; axes: MonitorStyle.axesStrong }
            MText { width: parent.width; visible: text !== ""; horizontalAlignment: Text.AlignHCenter; text: root.person.org; leading: 22; color: MonitorStyle.sub }
        }
    }
    Column {
        width: root.scroller.width
        spacing: 3
        Repeater {
            model: root.person.phones.concat(root.person.mails.map(m => ({ value: m, mail: true })))
            DynCard {
                id: row
                required property var modelData
                required property int index
                readonly property bool mail: row.modelData.mail === true
                width: parent.width
                height: 64
                radii: [index === 0 ? 23 : 6, index === 0 ? 23 : 6, index === root.count - 1 ? 23 : 6, index === root.count - 1 ? 23 : 6]
                base: MonitorStyle.hst
                MaterialSymbol { id: glyph; visible: row.mail; x: 14; anchors.verticalCenter: parent.verticalCenter; text: "mail"; iconSize: 22; color: MonitorStyle.sub }
                Column {
                    anchors { left: parent.left; leftMargin: row.mail ? 48 : 14; right: buttons.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    MText { width: parent.width; text: row.modelData.value; leading: 21; tabular: false; axes: MonitorStyle.axesStrong }
                    MText { width: parent.width; visible: !row.mail; text: root.kinds[row.modelData.type] ?? Translation.tr("Phone"); size: 13; leading: 18; color: MonitorStyle.sub }
                }
                Row {
                    id: buttons
                    anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    spacing: 6
                    RoundButton { visible: !row.mail; icon: "call"; filled: true; base: MonitorStyle.p; ink: MonitorStyle.onp; text: Translation.tr("Open the dialer on the phone"); onClicked: PhoneLink.ask("contacts.dial", row.modelData.value) }
                    RoundButton { visible: !row.mail; icon: "sms"; text: Translation.tr("Write an SMS on the phone"); onClicked: PhoneLink.ask("contacts.sms", row.modelData.value) }
                    RoundButton { quiet: true; icon: "content_copy"; text: row.mail ? Translation.tr("Copy email") : Translation.tr("Copy number"); onClicked: ToolsStore.copy(row.modelData.value, row.mail ? Translation.tr("Email copied") : Translation.tr("Number copied")) }
                }
            }
        }
    }
}
