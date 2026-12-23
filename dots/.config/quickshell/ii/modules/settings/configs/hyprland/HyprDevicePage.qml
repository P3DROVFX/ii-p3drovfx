pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * Settings -> Hyprland -> Input -> Per device -> one device.
 *
 * The settings for a single keyboard, mouse, tablet or touch device. Which device it is comes
 * from HyprlandDevices, because a sub-page is opened by URL and a URL cannot carry a device.
 *
 * A device override is all or nothing in Lua - `hl.device{}` either exists for a name or it does
 * not - so the page is one switch and, behind it, the fields that make sense for what this
 * device is; turning the switch off deletes the whole block rather than leaving a stub behind.
 */
HyprSubPage {
    id: page

    readonly property var device: HyprlandDevices.editing
    readonly property string deviceName: HyprlandDevices.editName
    readonly property var spec: HyprlandGui.deviceSpec(page.deviceName)
    readonly property bool overridden: page.spec !== null
    readonly property bool isKeyboard: HyprlandDevices.editKind === "keyboard"
    readonly property bool isSurface: HyprlandDevices.editKind === "tablet" || HyprlandDevices.editKind === "touch"
    readonly property bool isPointer: !page.isKeyboard && !page.isSurface

    title: page.deviceName
    subtitle: page.overridden
        ? Translation.tr("Settings of its own, on top of the Input page")
        : Translation.tr("Following the settings on the Input page")

    function put(key: string, value: var) {
        const next = Object.assign({ "name": page.deviceName }, page.spec ?? {});
        next[key] = value;
        HyprlandGui.setDevice(page.deviceName, next);
    }

    /**
     * The global setting each field falls back to.
     *
     * A device override only covers what it names; everything else follows the global input
     * settings. Showing a constant instead meant the page opened claiming a repeat rate the
     * keyboard did not have, and the first thing you touched wrote that constant in for all
     * the fields you had not looked at.
     */
    readonly property var globalFor: ({
        "sensitivity": "input:sensitivity",
        "accel_profile": "input:accel_profile",
        "natural_scroll": HyprlandDevices.isTouchpad(page.device)
            ? "input:touchpad:natural_scroll" : "input:natural_scroll",
        "left_handed": "input:left_handed",
        "kb_layout": "input:kb_layout",
        "kb_variant": "input:kb_variant",
        "repeat_rate": "input:repeat_rate",
        "repeat_delay": "input:repeat_delay"
    })

    function setting(key: string, fallback: var): var {
        if (page.spec && page.spec[key] !== undefined) return page.spec[key];
        const global = page.globalFor[key];
        return global === undefined ? fallback : (HyprlandGui.displayValue(global, undefined) ?? fallback);
    }

    Component.onCompleted: HyprlandGui.watch(Object.values(page.globalFor))

    StyledText {
        Layout.fillWidth: true
        Layout.margins: 12
        visible: page.device === null
        horizontalAlignment: Text.AlignHCenter
        text: Translation.tr("This device is no longer plugged in.")
        font.pixelSize: Appearance.font.pixelSize.small
        color: Appearance.colors.colSubtext
    }

    AppSettingsSection {
        visible: page.device !== null
        title: Translation.tr("This device")
        symbol: {
            if (page.isKeyboard) return "keyboard";
            if (HyprlandDevices.editKind === "tablet") return "stylus";
            if (HyprlandDevices.editKind === "touch") return "touch_app";
            return HyprlandDevices.isTouchpad(page.device) ? "touchpad_mouse" : "mouse";
        }

        HyprToggle {
            buttonIcon: "tune"
            text: Translation.tr("Settings just for this device")
            help: Translation.tr("Overrides the global input settings for this one device.")
            switchOn: page.overridden
            onRequested: wanted => {
                if (wanted) HyprlandGui.setDevice(page.deviceName, { "name": page.deviceName });
                else HyprlandGui.removeDevice(page.deviceName);
            }
        }
    }

    AppSettingsSection {
        Layout.topMargin: 12
        visible: page.device !== null && page.overridden
        title: Translation.tr("Settings of its own")
        symbol: "tune"

        HyprToggle {
            buttonIcon: "power_settings_new"
            text: Translation.tr("Device enabled")
            switchOn: page.setting("enabled", true) === true
            onRequested: wanted => page.put("enabled", wanted)
        }

        HyprSlider {
            visible: page.isPointer
            buttonIcon: "speed"
            text: Translation.tr("Sensitivity")
            from: -1
            to: 1
            stepSize: 0.05
            defaultValue: Number(page.setting("sensitivity", 0))
            valueText: value.toFixed(2)
            onCommitted: value => page.put("sensitivity", Number(value.toFixed(2)))
        }

        HyprSelect {
            visible: page.isPointer
            title: Translation.tr("Pointer acceleration")
            icon: "trending_up"
            currentOverride: String(page.setting("accel_profile", ""))
            options: [
                { "label": Translation.tr("Global setting"), "value": "" },
                { "label": Translation.tr("Adaptive"), "value": "adaptive" },
                { "label": Translation.tr("Flat"), "value": "flat" }
            ]
            onSelected: newValue => page.put("accel_profile", newValue)
        }

        HyprToggle {
            visible: page.isPointer
            buttonIcon: "swap_vert"
            text: Translation.tr("Natural scrolling")
            switchOn: page.setting("natural_scroll", false) === true
            onRequested: wanted => page.put("natural_scroll", wanted)
        }

        HyprToggle {
            visible: page.isPointer
            buttonIcon: "back_hand"
            text: Translation.tr("Left handed")
            switchOn: page.setting("left_handed", false) === true
            onRequested: wanted => page.put("left_handed", wanted)
        }

        HyprField {
            visible: page.isKeyboard
            icon: "keyboard"
            text: Translation.tr("Layout codes")
            placeholderText: "us,fr"
            value: String(page.setting("kb_layout", ""))
            onEdited: text => page.put("kb_layout", text)
        }

        HyprField {
            visible: page.isKeyboard
            icon: "language"
            text: Translation.tr("Variants")
            placeholderText: ",intl"
            value: String(page.setting("kb_variant", ""))
            onEdited: text => page.put("kb_variant", text)
        }

        HyprSlider {
            visible: page.isKeyboard
            buttonIcon: "timer"
            text: Translation.tr("Delay before a key repeats")
            integer: true
            from: 100
            to: 2000
            stepSize: 50
            defaultValue: Number(page.setting("repeat_delay", 600))
            valueText: `${Math.round(value)} ms`
            onCommitted: value => page.put("repeat_delay", Math.round(value))
        }

        HyprSlider {
            visible: page.isKeyboard
            buttonIcon: "repeat"
            text: Translation.tr("Repeats per second")
            integer: true
            from: 1
            to: 100
            stepSize: 1
            defaultValue: Number(page.setting("repeat_rate", 25))
            valueText: String(Math.round(value))
            onCommitted: value => page.put("repeat_rate", Math.round(value))
        }

        HyprField {
            visible: page.isSurface
            icon: "monitor"
            text: Translation.tr("Bind to one screen")
            placeholderText: "eDP-1"
            value: String(page.setting("output", ""))
            onEdited: text => page.put("output", text)
        }

        HyprSelect {
            visible: page.isSurface
            title: Translation.tr("Rotation")
            icon: "screen_rotation"
            currentOverride: Number(page.setting("transform", 0))
            options: [
                { "label": Translation.tr("None"), "value": 0 },
                { "label": "90°", "value": 1 },
                { "label": "180°", "value": 2 },
                { "label": "270°", "value": 3 }
            ]
            onSelected: newValue => page.put("transform", newValue)
        }
    }
}
