pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components

/**
 * The phone's contacts as faces, the starred ones first. A face with a known
 * birthday shows it; any other one starts a birthday for that contact.
 */
DashboardCard {
    id: card

    required property var host
    readonly property var dash: card.host.dash
    signal dateSelected(string dateId)

    readonly property var birthdayOf: {
        const out = {};
        for (const item of card.dash.dates) {
            if (item.entry.kind === "birthday" && item.entry.contactId)
                out[item.entry.contactId] = item;
        }
        return out;
    }
    readonly property var people: {
        const favorites = PhoneContactsService.favoriteIds;
        const rank = contact => favorites.includes(String(contact.id)) ? 0 : card.birthdayOf[String(contact.id)] ? 1 : 2;
        return PhoneContactsService.contacts.filter(contact => !contact.nameless)
            .map(contact => ({ contact: contact, rank: rank(contact) }))
            .sort((a, b) => a.rank - b.rank || String(a.contact.displayName).localeCompare(String(b.contact.displayName)))
            .map(item => item.contact);
    }

    shape: MaterialShape.Shape.Clover4Leaf
    icon: "group"
    title: Translation.tr("People")
    subtitle: Translation.tr("From your phone's contacts · choose someone to set a birthday")
    showOpen: false

    ListView {
        id: strip
        width: parent.width
        height: 104
        orientation: ListView.Horizontal
        boundsBehavior: Flickable.StopAtBounds
        spacing: 4
        clip: true
        model: card.people

        WheelHandler {
            onWheel: event => strip.contentX = Math.max(0, Math.min(Math.max(0, strip.contentWidth - strip.width),
                strip.contentX - (event.angleDelta.y || event.angleDelta.x)))
        }

        delegate: RippleButton {
            id: person
            required property var modelData
            readonly property string contactId: String(person.modelData.id)
            readonly property var birthday: card.birthdayOf[person.contactId] ?? null
            implicitWidth: 84
            implicitHeight: 104
            buttonRadius: DashboardStyle.radiusField
            colBackground: "transparent"
            colBackgroundHover: DashboardStyle.l2
            colRipple: DashboardStyle.l2Active
            Accessible.name: person.modelData.displayName
            onClicked: person.birthday ? card.dateSelected(person.birthday.entry.id)
                : card.host.openSheet("date", { mode: "new", kind: "birthday", contactId: person.contactId })

            padding: 0
            contentItem: Column {
                topPadding: 8
                spacing: 2

                PersonFace {
                    anchors.horizontalCenter: parent.horizontalCenter
                    size: 52
                    name: person.modelData.displayName
                    photo: person.modelData.avatarPath
                }

                DText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(implicitWidth, 76)
                    topPadding: 3
                    text: String(person.modelData.displayName).split(" ")[0]
                    size: DashboardStyle.metaSize
                    weight: DashboardStyle.weightSemi
                }

                DText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(implicitWidth, 76)
                    text: person.birthday ? DashboardFormat.dayMonth(person.birthday.date) : Translation.tr("Add")
                    size: DashboardStyle.smallSize
                    color: person.birthday ? DashboardStyle.tx : DashboardStyle.sub
                }
            }
        }
    }
}
