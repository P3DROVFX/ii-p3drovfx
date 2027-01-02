pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.SystemTray

/**
 * The programs that stay in the tray: Steam, Discord and the like. This process is the one that
 * shows them while the full shell is not here, and without it they would have nowhere to go.
 */
Singleton {
    id: root

    /// Not the ones that say they have nothing to tell.
    readonly property var items: SystemTray.items.values.filter(i => i && i.status !== Status.Passive)
    /// The one whose menu is open.
    property var chosen: null

    // "Exit" in its own menu takes it away.
    onItemsChanged: if (root.chosen && !root.items.includes(root.chosen))
        root.chosen = null

    function name(item: var): string {
        return item ? item.title || item.tooltipTitle || item.id : "";
    }

    /// What a click does. Some only have a menu.
    function press(item: var): void {
        if (item.onlyMenu)
            root.openMenu(item);
        else
            item.activate();
    }

    function openMenu(item: var): void {
        if (item.hasMenu)
            root.chosen = item;
        else
            item.activate();
    }
}
