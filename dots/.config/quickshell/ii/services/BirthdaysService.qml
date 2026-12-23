pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.modules.common
import qs.services

// The read-only, all-day entries the calendar views show besides khal's: the
// dates kept in SpecialDates and, when the option is on, the birthdays in the
// phone's contacts. They are projected per day and never touch khal/ICS.
Singleton {
    id: root

    readonly property bool enabled: Config.ready
        && (Config.options?.calendar?.timetable?.birthdays?.enable ?? false)

    function birthdaysForDate(date) {
        if (!(date instanceof Date) || isNaN(date.getTime()))
            return [];
        return SpecialDates.eventsOn(date, root.enabled);
    }
}
