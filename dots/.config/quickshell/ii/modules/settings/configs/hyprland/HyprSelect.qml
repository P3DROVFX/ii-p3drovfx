import QtQuick
import qs.services
import qs.modules.common.widgets

/**
 * A row of choices, bound to a Hyprland option key or driven by hand.
 *
 * With `optionKey` set it reads and writes that key. With `currentOverride` set instead it just
 * reports what was chosen. That is what the per-device cards need, a device override being one
 * Lua table rather than a set of independent keys - and what a chooser standing in for several
 * keys needs, with `keys` naming them so the row still knows who set them and watches them.
 */
AppChoiceRow {
    id: root

    property string icon: ""
    property string optionKey: ""
    property var defaultValue: ""
    /// Used in place of an option key. Ignored when `optionKey` is set.
    property var currentOverride: undefined
    /// The keys a hand-driven chooser reads and writes. Ignored when `optionKey` is set.
    property var keys: []
    /// Off for a chooser whose key is shared with rows it has nothing to do with - every XKB
    /// option group lives in the same string.
    property bool showOrigin: true

    readonly property var ownKeys: root.optionKey !== "" ? [root.optionKey] : Array.from(root.keys ?? [])

    symbol: root.icon
    enabled: !root.ownKeys.some(key => HyprlandGui.shellOwned(key) !== "")
    currentValue: root.optionKey === ""
        ? root.currentOverride : HyprlandGui.displayValue(root.optionKey, root.defaultValue)
    onSelected: newValue => {
        if (root.optionKey !== "")
            HyprlandGui.setKey(root.optionKey, newValue);
    }

    HyprBadge {
        text: root.showOrigin ? HyprOrigin.label(root.ownKeys) : ""
    }

    Component.onCompleted: {
        if (root.ownKeys.length > 0)
            HyprlandGui.watch(root.ownKeys);
    }
}
