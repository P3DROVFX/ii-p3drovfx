pragma Singleton

import QtQuick

/**
 * Opens a page of the hub from anywhere inside it.
 *
 * The host that owns the slide-in overlay is somewhere up the parent chain, several files away;
 * the page or row that wants a sub-page does not know it by name.
 */
QtObject {
    function open(from: Item, page: url) {
        for (let node = from; node; node = node.parent) {
            if (typeof node.activeSubPage !== "undefined") {
                node.activeSubPage = page;
                return;
            }
        }
    }

    /// The hub page itself, which is the only thing here that can host a dialog.
    function hub(from: Item): Item {
        let node = from;
        while (node && node.requestDropInherited === undefined)
            node = node.parent;
        return node;
    }
}
