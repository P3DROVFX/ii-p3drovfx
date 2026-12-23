pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * Settings -> Hyprland -> Input: the keyboard, the touchpad, the mouse, and - in advanced mode -
 * the devices themselves.
 *
 * Every control shows what Hyprland is actually doing until this page sets the key. The footer
 * of each pane is where anything gets undone, and where the page admits that something else
 * - a hand-written line, a Mode, the shell itself - is having the last word.
 */
HyprSubPage {
    id: page

    title: Translation.tr("Input")
    subtitle: Translation.tr("Keyboard, touchpad and mouse")

    readonly property bool advanced: Config.options.hyprland.advancedSettings
    readonly property string layoutCode: String(HyprlandGui.displayValue("input:kb_layout", "us") ?? "")
    readonly property string layoutVariant: String(HyprlandGui.displayValue("input:kb_variant", "") ?? "")

    Component.onCompleted: {
        page.loadDevices();
        // Nothing else on this page asks Hyprland for the layout.
        HyprlandGui.watch(["input:kb_layout", "input:kb_variant"]);
    }

    /// Asking Hyprland for the device list is a process, and in basic mode there is nothing on
    /// the page that would show the answer.
    function loadDevices() {
        if (page.advanced) HyprlandDevices.refresh();
    }

    onAdvancedChanged: page.loadDevices()

    HyprPane {
        symbol: "keyboard"
        title: XkbCatalog.layoutLabel(page.layoutCode)
        subtitle: `${Translation.tr("Keyboard layout")} · ${[page.layoutCode, page.layoutVariant].filter(part => part !== "").join(" ")}`
        actions: HyprPill {
            materialIcon: "language"
            mainText: Translation.tr("Change layout")
            onClicked: HyprNavigation.open(page, Qt.resolvedUrl("HyprKeyboardLayoutPage.qml"))
        }

        GridLayout {
            Layout.fillWidth: true
            columns: page.wide ? 2 : 1
            columnSpacing: 28
            rowSpacing: 14
            uniformCellWidths: true

            HyprSlider {
                bare: true
                optionKey: "input:repeat_delay"
                defaultValue: 600
                integer: true
                text: Translation.tr("Delay before a key repeats")
                valueText: `${Math.round(value)} ms`
                from: 100
                to: 1500
                stepSize: 25
            }

            HyprSlider {
                bare: true
                optionKey: "input:repeat_rate"
                defaultValue: 25
                integer: true
                text: Translation.tr("Repeats per second")
                valueText: `${Math.round(value)}`
                from: 1
                to: 80
                stepSize: 1
            }
        }

        HyprTile {
            optionKey: "input:numlock_by_default"
            defaultValue: true
            symbol: "pin"
            text: Translation.tr("Num Lock on at startup")
            textOn: Translation.tr("Num Lock is on when the session starts.")
            textOff: Translation.tr("Num Lock is off when the session starts.")
        }

        HyprOptionNote {
            bare: true
            keys: ["input:kb_layout", "input:kb_variant", "input:numlock_by_default",
                "input:repeat_delay", "input:repeat_rate"]
        }
    }

    GridLayout {
        Layout.fillWidth: true
        columns: page.wide ? 2 : 1
        columnSpacing: 12
        rowSpacing: 12
        uniformCellWidths: true

        HyprPane {
            Layout.fillHeight: true
            symbol: "touchpad_mouse"
            shape: MaterialShape.Shape.Clover4Leaf
            title: Translation.tr("Touchpad")
            subtitle: Translation.tr("Taps and scrolling")

            HyprTile {
                optionKey: "input:touchpad:tap_to_click"
                defaultValue: true
                symbol: "touch_app"
                text: Translation.tr("Tap to click")
                textOn: Translation.tr("A tap on the pad is a click.")
                textOff: Translation.tr("Only pressing the pad clicks.")
            }

            HyprTile {
                optionKey: "input:touchpad:natural_scroll"
                symbol: "swap_vert"
                text: Translation.tr("Natural scrolling")
                textOn: Translation.tr("The page moves with your fingers, the way a phone does.")
                textOff: Translation.tr("The page moves against your fingers, the way a mouse wheel does.")
            }

            HyprTile {
                optionKey: "input:touchpad:disable_while_typing"
                defaultValue: true
                symbol: "keyboard_hide"
                text: Translation.tr("Ignore the touchpad while typing")
                textOn: Translation.tr("The pad ignores touches for a moment after each keystroke.")
                textOff: Translation.tr("The pad stays live while you type.")
            }

            HyprOptionNote {
                bare: true
                keys: ["input:touchpad:tap_to_click", "input:touchpad:natural_scroll",
                    "input:touchpad:disable_while_typing"]
            }
        }

        HyprPane {
            Layout.fillHeight: true
            symbol: "mouse"
            shape: MaterialShape.Shape.Cookie12Sided
            title: Translation.tr("Mouse")
            subtitle: Translation.tr("Speed and scrolling")

            HyprSlider {
                bare: true
                optionKey: "input:sensitivity"
                text: Translation.tr("Sensitivity")
                valueText: value.toFixed(2)
                from: -1
                to: 1
                stepSize: 0.05
            }

            HyprSelect {
                bare: true
                optionKey: "input:accel_profile"
                title: Translation.tr("Pointer acceleration")
                options: [
                    { "label": Translation.tr("Default"), "value": "" },
                    { "label": Translation.tr("Adaptive"), "value": "adaptive" },
                    { "label": Translation.tr("Flat"), "value": "flat" }
                ]
            }

            HyprTile {
                optionKey: "input:natural_scroll"
                symbol: "swap_vert"
                text: Translation.tr("Natural scrolling")
                textOn: Translation.tr("The content moves with the wheel, the way it does under a finger.")
                textOff: Translation.tr("The view moves with the wheel, the way a mouse usually works.")
            }

            HyprOptionNote {
                bare: true
                keys: ["input:sensitivity", "input:natural_scroll", "input:accel_profile"]
            }
        }
    }

    AppSettingsSection {
        Layout.topMargin: 12
        visible: page.advanced
        title: Translation.tr("More input settings")
        symbol: "tune"

        HyprNavRow {
            buttonIcon: "keyboard_option_key"
            text: Translation.tr("Advanced keyboard")
            description: Translation.tr("Caps Lock, Compose, XKB quirks, several layouts at once")
            keys: ["input:kb_options", "input:kb_model", "input:resolve_binds_by_sym"]
            configPage: Qt.resolvedUrl("HyprKeyboardAdvancedPage.qml")
        }

        HyprNavRow {
            buttonIcon: "touchpad_mouse"
            text: Translation.tr("Advanced touchpad")
            description: Translation.tr("Gestures, clicks, orientation")
            keys: ["input:touchpad:tap_and_drag", "input:touchpad:drag_lock", "input:touchpad:drag_3fg",
                "input:touchpad:scroll_factor", "input:touchpad:clickfinger_behavior",
                "input:touchpad:middle_button_emulation", "input:touchpad:tap_button_map",
                "input:touchpad:flip_x", "input:touchpad:flip_y"]
            configPage: Qt.resolvedUrl("HyprTouchpadAdvancedPage.qml")
        }

        HyprNavRow {
            buttonIcon: "mouse"
            text: Translation.tr("Advanced mouse")
            description: Translation.tr("Focus, scrolling, buttons")
            keys: ["input:left_handed", "input:force_no_accel", "input:scroll_factor",
                "input:scroll_button_lock", "input:scroll_method", "input:mouse_refocus",
                "input:follow_mouse", "input:follow_mouse_threshold", "input:focus_on_close"]
            configPage: Qt.resolvedUrl("HyprMouseAdvancedPage.qml")
        }

        HyprNavRow {
            readonly property int deviceCount: HyprlandDevices.realKeyboards.length
                + HyprlandDevices.realMice.length + HyprlandDevices.realTablets.length
                + HyprlandDevices.realTouch.length

            buttonIcon: "devices"
            text: Translation.tr("Per-device overrides")
            value: HyprlandDevices.ready ? Translation.tr("%1 devices").arg(deviceCount)
                : Translation.tr("Asking Hyprland what is plugged in…")
            configPage: Qt.resolvedUrl("HyprPerDevicePage.qml")
        }
    }

    HyprFooter {}
}
