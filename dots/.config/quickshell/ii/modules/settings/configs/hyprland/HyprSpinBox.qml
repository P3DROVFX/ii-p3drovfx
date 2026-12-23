import QtQuick
import qs.services
import qs.modules.common.widgets

/// A number row bound to one Hyprland option. Only a change made by hand is staged.
AppStepperRow {
    id: root

    property string text: ""
    property string icon: ""
    required property string optionKey
    property int defaultValue: 0

    title: root.text
    symbol: root.icon
    enabled: HyprlandGui.shellOwned(root.optionKey) === ""
    value: {
        const value = Number(HyprlandGui.displayValue(root.optionKey, root.defaultValue));
        return isNaN(value) ? root.defaultValue : Math.round(value);
    }
    onMoved: value => HyprlandGui.setKey(root.optionKey, value)

    Component.onCompleted: HyprlandGui.watch([root.optionKey])
}
