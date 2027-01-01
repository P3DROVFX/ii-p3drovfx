import QtQuick
import Quickshell.Widgets
import qs.gallery
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.iitools.components
import qs.monitor
import qs.monitor.components

/// Everyone in the phone's contacts, by letter, in as many columns as fit.
Item {
    id: root
    readonly property var contacts: PhoneLink.contacts
    readonly property string query: search.text.trim().toLowerCase()
    readonly property var hits: {
        const digits = root.query.replace(/\D/g, "");
        return !root.contacts.enabled ? [] : root.query === "" ? root.contacts.list
            : root.contacts.list.filter(c => c.name.toLowerCase().includes(root.query) || digits !== "" && c.phones.some(p => p.value.replace(/\D/g, "").includes(digits)));
    }
    readonly property var stars: root.contacts.favorites
    readonly property int across: Math.max(1, Math.floor((root.width + 12) / 302))
    property bool refreshing: false
    Follow { topics: ["contacts"] }

    // Letters are dealt over the columns in order, so each one reads top to bottom. A row is either
    // a letter or a person, and only the rows on screen exist.
    readonly property var columns: {
        const groups = [];
        const plain = s => s.normalize("NFD").replace(/[\u0300-\u036f]/g, "");
        const list = root.hits.map(c => ({ person: c, key: plain(c.name).toLocaleLowerCase() })).sort((a, b) => a.key < b.key ? -1 : a.key > b.key ? 1 : 0);
        for (const it of list) {
            const letter = /^[a-z]/.test(it.key) ? it.key[0].toUpperCase() : "#";
            if (groups[groups.length - 1]?.letter !== letter)
                groups.push({ letter: letter, people: [] });
            groups[groups.length - 1].people.push(it.person);
        }
        const height = g => 40 + g.people.length * 67 + 13;
        const target = groups.reduce((h, g) => h + height(g), 0) / root.across;
        const columns = Array.from({ length: root.across }, () => ({ height: 0, rows: [] }));
        let at = 0;
        for (const g of groups) {
            if (at < root.across - 1 && columns[at].height > 0 && columns[at].height + height(g) / 2 > target)
                at++;
            const column = columns[at];
            column.rows.push({ y: column.height, h: 40, letter: g.letter });
            g.people.forEach((p, i) => column.rows.push({ y: column.height + 40 + i * 67, h: 64, person: p, first: i === 0, last: i === g.people.length - 1, turn: column.rows.length }));
            column.height += height(g);
        }
        return columns;
    }

    ClippingRectangle {
        anchors.fill: parent
        topLeftRadius: 26
        topRightRadius: 26
        bottomLeftRadius: 0
        bottomRightRadius: 0
        color: "transparent"
        contentUnderBorder: true

        Scroller {
            id: page
            anchors.fill: parent
            spacing: 18
            end: 112
            layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software && contentY > 1
            layer.effect: EdgeFadeMask {
                readonly property real h: Math.max(1, page.height)
                startClear: 0
                startSolid: Math.min(0.05, 18 / h)
                endSolid: 1
                endClear: 1
            }
        Item {
            width: page.width
            height: 52
            SearchField { id: search; width: Math.min(560, parent.width - 56); implicitHeight: 52; base: MonitorStyle.l1; placeholder: Translation.tr("Search contacts or numbers…") }
            RoundButton {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                icon: "refresh"
                spinning: root.refreshing
                text: Translation.tr("Refresh contacts")
                onClicked: {
                    root.refreshing = true;
                    rest.restart();
                    PhoneLink.ask("contacts.refresh");
                }
                Timer { id: rest; interval: 1200; onTriggered: root.refreshing = false }
            }
        }
        Column {
            readonly property var list: root.query === "" ? root.hits.filter(c => root.stars.includes(c.id)) : []
            id: favorites
            visible: list.length > 0
            width: page.width
            spacing: 6
            Section { text: Translation.tr("Favorites") }
            Flickable {
                width: parent.width
                height: 108
                contentWidth: faces.width
                boundsBehavior: Flickable.StopAtBounds
                Row {
                    id: faces
                    spacing: 4
                    Repeater {
                        model: favorites.list
                        PersonTile { required property var modelData; required property int index; width: 104; person: modelData; turn: index; side: 72 }
                    }
                }
            }
        }
        Item {
            id: grid
            visible: root.hits.length > 0
            width: page.width
            height: Math.max(0, ...root.columns.map(c => c.height))
            readonly property real above: page.contentY - grid.y - 300
            readonly property int pool: Math.ceil((page.height + 600) / 52)
            Repeater {
                model: root.columns
                Item {
                    id: column
                    required property var modelData
                    required property int index
                    readonly property real step: (grid.width + 12) / root.across
                    x: column.index * step
                    width: step - 12
                    readonly property int from: { const i = modelData.rows.findIndex(r => r.y + r.h > grid.above); return i < 0 ? 0 : i; }
                    Repeater {
                        model: Math.min(column.modelData.rows.length, grid.pool)
                        Item {
                            id: slot
                            required property int index
                            readonly property var row: column.modelData.rows[ToolsFormat.wrap(slot.index, column.from, Math.min(column.modelData.rows.length, grid.pool))]
                            readonly property var person: slot.row?.person ?? null
                            y: slot.row?.y ?? 0
                            width: column.width
                            height: slot.row?.h ?? 0
                            MText { visible: !slot.person; x: 8; y: 4; text: slot.row?.letter ?? ""; size: 28; leading: 28; axes: MonitorStyle.axesDigits; color: MonitorStyle.p }
                            DynCard {
                                id: card
                                readonly property bool on: slot.person !== null && ToolsStore.sheet === "contact" && ToolsStore.contact === slot.person.id
                                readonly property bool starred: slot.person !== null && root.stars.includes(slot.person.id)
                                visible: slot.person !== null
                                anchors.fill: parent
                                radii: card.on ? 32 : [slot.row?.first ? 23 : 6, slot.row?.first ? 23 : 6, slot.row?.last ? 23 : 6, slot.row?.last ? 23 : 6]
                                base: card.on ? MonitorStyle.sc : MonitorStyle.l1
                                clickable: true
                                label: slot.person?.name ?? ""
                                onClicked: ToolsStore.openContact(slot.person.id)
                                Face { id: face; x: 12; anchors.verticalCenter: parent.verticalCenter; size: 44; round: true; person: slot.person; turn: (slot.row?.turn ?? 0) % 3 }
                                Column {
                                    anchors { left: face.right; leftMargin: 12; right: star.left; rightMargin: 4; verticalCenter: parent.verticalCenter }
                                    MText { width: parent.width; text: slot.person?.name ?? ""; leading: 21; tabular: false; axes: MonitorStyle.axesStrong; color: card.on ? MonitorStyle.onsc : MonitorStyle.tx }
                                    MText { width: parent.width; visible: text !== ""; text: slot.person?.phones[0]?.value ?? slot.person?.org ?? ""; size: 13; leading: 18; color: card.on ? MonitorStyle.onsc : MonitorStyle.sub }
                                }
                                RoundButton {
                                    id: star
                                    anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                                    quiet: true
                                    checked: card.starred
                                    icon: "star"
                                    text: card.starred ? Translation.tr("Remove %1 from favorites").arg(card.label) : Translation.tr("Add %1 to favorites").arg(card.label)
                                    onClicked: PhoneLink.ask("contacts.star", slot.person.id)
                                }
                            }
                        }
                    }
                }
            }
        }
        Item {
            visible: root.hits.length === 0
            width: page.width
            height: Math.max(320, root.height - 240)
            BigMessage {
                anchors.centerIn: parent
                width: Math.min(460, parent.width - 32)
                icon: "contacts"
                shape: MaterialShape.Shape.Clover4Leaf
                title: root.query !== "" ? Translation.tr("No contact matches the search") : !root.contacts.enabled ? Translation.tr("Contacts are off") : !root.contacts.ready && PhoneLink.loaded.contacts !== true ? Translation.tr("Loading contacts…") : Translation.tr("No contacts found")
                body: root.query !== "" ? Translation.tr("Try another name, or part of the number.") : !root.contacts.enabled ? Translation.tr("Turn on Sync contacts from phone in Settings → Alerts and contacts.")
                    : root.contacts.error || (PhoneLink.device.isIi ? Translation.tr("Allow Contacts in ii tools → Phone data.") : Translation.tr("Turn on contact sync in KDE Connect on the phone."))
            }
        }
        }
    }
}
