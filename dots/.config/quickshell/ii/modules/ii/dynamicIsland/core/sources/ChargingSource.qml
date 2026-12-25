pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.ii.dynamicIsland.core

/**
 * The laptop is charging, as a bubble beside the island.
 *
 * Charging, not plugged in: held at its limit or full it has nothing to wait for, and a
 * laptop that lives on its charger would keep the bubble for ever. Only while bubbles are
 * on, like BluetoothPhoneSource, and by the battery toggle, since it stands in for that
 * announcement (see BatterySource).
 */
ContinuousSource {
    id: source

    activityId: "charging"

    readonly property bool charging: Battery.available && Battery.isPluggedIn && Battery.isCharging
    /** Firmware lets go for a moment between stages, and near the limit: not an end. */
    property bool held: false
    onChargingChanged: {
        if (source.charging) {
            source._release.stop();
            source.held = true;
        } else {
            source._release.interval = Battery.isPluggedIn ? 4000 : 1;
            source._release.restart();
        }
    }
    property Timer _release: Timer {
        onTriggered: source.held = false
    }

    condition: (source.charging || source.held) && IslandPolicy.auxiliaryBubble && IslandPolicy.widgetEnabled("battery")
}
