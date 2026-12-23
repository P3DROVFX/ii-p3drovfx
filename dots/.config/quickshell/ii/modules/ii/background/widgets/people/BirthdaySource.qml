import QtQuick
import qs.services

/*
 * Birthdays, soonest first: [{ id, name, avatar, date, days, age }] where
 * `date` is the next time it comes (today included), `days` how far that is
 * and `age` the age then (-1 when the year is unknown). The phone's contacts
 * and the ones set in the Calendar app, whether or not the timetable shows
 * them; `id` is the contact's when there is one.
 */
QtObject {
    id: source

    property date today: new Date()

    readonly property var upcoming: SpecialDates.upcoming(source.today).filter(item => item.entry.kind === "birthday").map(item => {
        const contact = SpecialDates.contactOf(item.entry);
        return {
            id: item.entry.contactId || item.entry.id,
            name: item.entry.title,
            avatar: String(contact?.avatarPath ?? ""),
            date: item.date,
            days: item.days,
            age: item.years > 0 ? item.years : -1
        };
    })
}
