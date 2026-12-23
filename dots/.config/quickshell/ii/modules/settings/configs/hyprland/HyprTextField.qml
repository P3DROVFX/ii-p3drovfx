import QtQuick
import qs.services

/// A text field bound to one Hyprland option.
HyprField {
    id: root

    required property string optionKey
    property string defaultValue: ""

    enabled: HyprlandGui.shellOwned(root.optionKey) === ""
    badgeText: HyprOrigin.label(root.optionKey)
    value: String(HyprlandGui.displayValue(root.optionKey, root.defaultValue) ?? "")
    onEdited: text => HyprlandGui.setKey(root.optionKey, text)

    Component.onCompleted: HyprlandGui.watch([root.optionKey])
}
