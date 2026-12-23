import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * A slider bound to one Hyprland option, with its value spelled out beside the title.
 *
 * Only a move made by hand is ever staged, and only the value the handle is left on: a value
 * that differs because this control clamped or rounded what Hyprland reported is not an edit,
 * and staging every frame of a drag rebuilt every map the page reads sixty times a second.
 *
 * Without an `optionKey` it shows `defaultValue` and reports through `committed` instead.
 */
AppSettingRow {
    id: root

    property string text: ""
    property string buttonIcon: ""
    property string optionKey: ""
    property real defaultValue: 0
    /// Hyprland types its options; writing 0.5 into an int key is rejected on reload.
    property bool integer: false
    property int decimals: 2

    property real from: 0
    property real to: 1
    property real stepSize: 0
    /// Follows the handle while it is dragged.
    readonly property real value: slider.value
    /// The value in words, with its unit.
    property string valueText: String(root.committedValue())
    property string badgeText: root.optionKey !== "" ? HyprOrigin.label(root.optionKey) : ""

    /// The value the user left the handle on.
    signal committed(real value)

    readonly property real optionValue: {
        if (root.optionKey === "")
            return root.defaultValue;
        const value = Number(HyprlandGui.displayValue(root.optionKey, root.defaultValue));
        return isNaN(value) ? root.defaultValue : value;
    }

    function committedValue(): real {
        return root.integer ? Math.round(slider.value) : Number(slider.value.toFixed(root.decimals));
    }

    function commit() {
        const next = root.committedValue();
        if (next !== root.optionValue) {
            if (root.optionKey !== "")
                HyprlandGui.setKey(root.optionKey, next);
            root.committed(next);
        }
        slider.value = Qt.binding(() => root.optionValue);
    }

    title: root.text
    symbol: root.buttonIcon
    enabled: root.optionKey === "" || HyprlandGui.shellOwned(root.optionKey) === ""

    HyprBadge {
        text: root.badgeText
    }

    StyledText {
        text: root.valueText
        font.pixelSize: Appearance.font.pixelSize.normal
        font.weight: Font.Bold
        color: Appearance.colors.colPrimary
    }

    below: StyledSlider {
        id: slider

        property bool moving: false

        Layout.fillWidth: true
        configuration: StyledSlider.Configuration.M
        stopIndicatorValues: []
        from: root.from
        to: root.to
        stepSize: root.stepSize
        snapMode: Slider.SnapAlways
        tooltipContent: root.valueText
        value: root.optionValue
        Accessible.name: root.text
        onMoved: {
            slider.moving = true;
            // An arrow key moves the handle without ever pressing it.
            if (!slider.pressed) {
                slider.moving = false;
                root.commit();
            }
        }
        onPressedChanged: {
            if (slider.pressed || !slider.moving)
                return;
            slider.moving = false;
            root.commit();
        }
    }

    Component.onCompleted: {
        if (root.optionKey !== "")
            HyprlandGui.watch([root.optionKey]);
    }
}
