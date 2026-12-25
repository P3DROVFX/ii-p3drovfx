pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.ii.dynamicIsland.core

/**
 * The next calendar event, from a quarter of an hour before it starts until a little after.
 *
 * CalendarNotifier keeps the time: it wakes once for the next event and then every minute
 * while one is near, and only while somebody watches. Only while bubbles are on, like
 * BluetoothPhoneSource; with them off, the reminder notification is the way it is said.
 */
ContinuousSource {
    id: source

    activityId: "event"

    condition: CalendarNotifier.soon !== null && IslandPolicy.auxiliaryBubble
    payload: CalendarNotifier.soon

    Component.onCompleted: CalendarNotifier.soonWatchers += 1
    Component.onDestruction: CalendarNotifier.soonWatchers -= 1
}
