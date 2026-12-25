pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.ii.dynamicIsland.core

/**
 * A live notification on the phone: an order on its way, a ride arriving.
 *
 * Only exists with the optional ii tools Android app, which relays the ongoing
 * notifications KDE Connect would drop (see KdeConnectService.liveUpdates). Without
 * the app the list is always empty and this never begins.
 *
 * A bubble for as long as it lasts, the newest in front and the others on its card; put away
 * by hand, it is back when it says something new. This source never takes the centre: a new
 * status ("out for delivery") is said by the bubble (BubbleNews), or, when it cannot, by the
 * shell notification every live update has (KdeConnectService._syncLivePopups).
 */
ContinuousSource {
    id: source

    activityId: "phoneLive"

    readonly property var current: (KdeConnectService.shownLives ?? [])[0] ?? null

    condition: source.current !== null
    payload: source.current
}
