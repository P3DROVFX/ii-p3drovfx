pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Wayland
import qs.services
import qs.modules.ii.dynamicIsland.core

/**
 * A new clipboard entry.
 *
 * `Cliphist.entryAdded` already means "an entry with a new id and different content was
 * stored", which is the only signal that corresponds to the user copying something. The
 * island used to listen to `clipboardUpdated` - "the list was re-read" - which the three
 * external `wl-paste --watch` processes trigger through IPC on every selection offer,
 * including the re-advertisement that happens on unlock.
 */
TransientSource {
    id: source

    activityId: "clipboard"
    // In a bubble it is there to be used, not only read: long enough to reach it.
    ttlMs: IslandPolicy.auxiliaryBubble ? 8000 : 2500
    cooldownMs: 400   // one copy can reach cliphist through several MIME watchers

    readonly property string entry: source.payload ? String(source.payload) : ""

    /** The copy came from the phone: scrcpy writes the phone's clipboard to the
     *  desktop's, and it only does so while one of its windows — the mirror, an app,
     *  or the sidebar's embedded phone under the pointer — has the focus. */
    property bool fromPhone: false

    Component.onCompleted: IslandPolicy.offerSource(source, true)
    Component.onDestruction: IslandPolicy.offerSource(source, false)

    property Connections _cliphist: Connections {
        target: Cliphist
        function onEntryAdded(entry) {
            const phone = ToplevelManager.activeToplevel?.appId === "scrcpy";
            if (source.trigger(entry))
                source.fromPhone = phone;
        }
    }
}
