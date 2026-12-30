pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * Settings -> Hyprland -> Cursor & icons.
 *
 * The pointer and the icon pack are the two settings here that take effect at once. Everything
 * else on the page is an environment variable - it reaches the next program you open and nothing
 * that is already running - so presets, the raw variable list, what the shell set before this
 * page and the explanation of when any of it applies only show in advanced mode.
 */
HyprSubPage {
    id: page

    title: Translation.tr("Cursor & icons")
    subtitle: Translation.tr("What the pointer and the apps look like")

    readonly property bool advanced: Config.options.hyprland.advancedSettings
    readonly property var currentTheme: HyprlandEnv.themeEntry(HyprlandEnv.cursorTheme)
    readonly property bool cursorSetHere: HyprlandEnv.envSource("HYPRCURSOR_THEME") === "managed"
        || HyprlandEnv.envSource("XCURSOR_SIZE") === "managed"

    /// Everyday names, so what is on show is the pack itself rather than one app's icon.
    readonly property var sampleIcons: ["folder", "folder-download", "text-x-generic", "image-x-generic",
        "audio-x-generic", "utilities-terminal", "web-browser", "preferences-system", "user-trash"]

    Component.onCompleted: {
        HyprlandEnv.refreshThemes();
        IconThemes.refreshPacks();
        XdgDesktopPortal.refresh();
    }

    HyprPane {
        symbol: "arrow_selector_tool"
        title: page.currentTheme?.title ?? HyprlandEnv.cursorTheme
        subtitle: Translation.tr("Cursor theme")
        actions: RowLayout {
            spacing: 8

            HyprPill {
                materialIcon: "storefront"
                mainText: Translation.tr("Store")
                onClicked: HyprNavigation.open(page, Qt.resolvedUrl("HyprCursorStorePage.qml"))
            }

            HyprPill {
                materialIcon: "palette"
                mainText: Translation.tr("Change theme")
                onClicked: HyprNavigation.open(page, Qt.resolvedUrl("HyprCursorThemePage.qml"))
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 112
            radius: Appearance.rounding.large
            color: Appearance.colors.colLayer2

            HyprCursorShapes {
                anchors.centerIn: parent
                theme: HyprlandEnv.cursorTheme
                size: Math.min(56, (parent.width - 32) / shapes.length * 0.75)
                spacing: Math.min(48, size * 0.35 + (parent.width - 32 - shapes.length * size * 1.35) / shapes.length)
                shapes: ["left_ptr", "hand2", "xterm", "watch", "crosshair", "fleur", "sb_h_double_arrow", "not-allowed"]
            }
        }

        GridLayout {
            Layout.fillWidth: true
            columns: page.wide ? 2 : 1
            columnSpacing: 28
            rowSpacing: 14
            uniformCellWidths: true

            HyprSlider {
                bare: true
                enabled: HyprlandEnv.ready
                text: Translation.tr("Size")
                valueText: `${Math.round(value)} px`
                badgeText: page.cursorSetHere ? Translation.tr("Set here") : ""
                defaultValue: HyprlandEnv.cursorSize
                integer: true
                from: 8
                to: 128
                stepSize: 4
                onCommitted: value => HyprlandEnv.applyCursor(HyprlandEnv.cursorTheme, value)
            }

            HyprSlider {
                bare: true
                optionKey: "cursor:inactive_timeout"
                text: Translation.tr("Hide when idle")
                valueText: value < 0.5 ? Translation.tr("Never") : `${value.toFixed(1)} s`
                from: 0
                to: 30
                stepSize: 0.5
                decimals: 1
            }
        }

        HyprPill {
            visible: page.cursorSetHere || HyprlandGui.managedConfig["cursor:inactive_timeout"] !== undefined
            materialIcon: "undo"
            mainText: Translation.tr("Undo what this page set")
            onClicked: {
                if (page.cursorSetHere)
                    HyprlandEnv.resetCursor();
                HyprlandGui.resetKey("cursor:inactive_timeout");
            }
        }

        HyprOptionNote {
            bare: true
            // The button above already puts it back in basic mode.
            keys: page.advanced ? ["cursor:inactive_timeout"] : []
            notes: {
                const out = [{ "icon": "bolt", "text": Translation.tr("The pointer is the one thing here that changes at once: the compositor is told directly, and every other copy of the setting follows - GTK, KDE apps, the X11 fallback Steam reads, flatpaks. The four variables are written as well, so it survives a reboot.") }];
                if (HyprlandEnv.cursorSplit)
                    out.push({ "icon": "warning", "always": true, "text": Translation.tr("Hyprland is drawing %1 while X11 windows get %2. Picking a theme here sets both.")
                        .arg(HyprlandEnv.envValue("HYPRCURSOR_THEME")).arg(HyprlandEnv.envValue("XCURSOR_THEME")) });
                if (HyprlandEnv.gtkOutOfStep)
                    out.push({ "icon": "sync_problem", "always": true, "text": Translation.tr("GTK apps are still using %1. Choosing a theme here brings them into line.")
                        .arg(String(HyprlandEnv.probe.gtkTheme ?? "")) });
                if (page.currentTheme && !page.currentTheme.hypr)
                    out.push({ "icon": "info", "text": Translation.tr("%1 has no hyprcursor version, so Hyprland falls back to the X11 one. It works, and it does not scale as cleanly.")
                        .arg(page.currentTheme.title) });
                return out;
            }
        }
    }

    HyprCursorMakerPane {
        wide: page.wide
    }

    HyprPane {
        symbol: "category"
        shape: MaterialShape.Shape.Flower
        title: IconThemes.packEntry(IconThemes.currentPack)?.title ?? IconThemes.currentPack
        subtitle: IconThemes.themed ? Translation.tr("Icon pack · recoloured to match the wallpaper")
            : Translation.tr("Icon pack")
        actions: HyprPill {
            materialIcon: "apps"
            mainText: Translation.tr("Change pack")
            onClicked: HyprNavigation.open(page, Qt.resolvedUrl("HyprIconPackPage.qml"))
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 0

            Repeater {
                model: page.wide ? page.sampleIcons : page.sampleIcons.slice(0, 6)

                delegate: Item {
                    required property string modelData

                    Layout.fillWidth: true
                    implicitHeight: 52

                    IconImage {
                        anchors.centerIn: parent
                        implicitSize: 48
                        source: Quickshell.iconPath(parent.modelData, "application-x-executable")
                    }
                }
            }
        }
    }

    AppSettingsSection {
        Layout.topMargin: 12
        title: Translation.tr("System dialogs")
        symbol: "hub"

        AppChoiceRow {
            symbol: "folder_open"
            title: Translation.tr("File chooser")
            description: Translation.tr("The window apps open to pick a file. Hyprland keeps handling screen sharing.")
            enabled: XdgDesktopPortal.ready && !XdgDesktopPortal.writing && !XdgDesktopPortal.restarting
            currentValue: XdgDesktopPortal.selectedBackend
            options: Array.from(XdgDesktopPortal.portalOptions).map(option => ({
                "label": option.displayName, "value": option.value
            }))
            onSelected: value => XdgDesktopPortal.setBackend(String(value))
        }

        HyprOptionNote {
            notes: {
                const out = [];
                if (XdgDesktopPortal.errorMessage !== "")
                    out.push({ "icon": "error", "always": true, "text": XdgDesktopPortal.errorMessage });
                if (XdgDesktopPortal.statusMessage !== "")
                    out.push({ "icon": "check_circle", "always": true, "text": XdgDesktopPortal.statusMessage });
                out.push({ "icon": "restart_alt", "text": Translation.tr("Changing this restarts xdg-desktop-portal so new dialogs use the selection immediately. A dialog already open keeps its current backend.") });
                return out;
            }
        }
    }

    AppSettingsSection {
        Layout.topMargin: 12
        visible: page.advanced
        title: Translation.tr("More cursor settings")
        symbol: "tune"

        HyprSwitch {
            optionKey: "cursor:enable_hyprcursor"
            defaultValue: true
            buttonIcon: "brush"
            text: Translation.tr("Use hyprcursor themes")
            textOn: Translation.tr("A hyprcursor theme is used when one is installed, the XCursor one otherwise.")
            textOff: Translation.tr("Only classic XCursor themes are used.")
        }

        HyprNavRow {
            buttonIcon: "arrow_selector_tool"
            text: Translation.tr("Advanced cursor")
            description: Translation.tr("Zoom, warping, hardware")
            keys: ["cursor:hide_on_key_press", "cursor:hide_on_touch", "cursor:no_warps",
                "cursor:persistent_warps", "cursor:warp_on_change_workspace", "cursor:zoom_rigid",
                "cursor:zoom_factor", "cursor:no_hardware_cursors"]
            configPage: Qt.resolvedUrl("HyprCursorAdvancedPage.qml")
        }

        HyprOptionNote {
            keys: ["cursor:enable_hyprcursor"]
        }
    }

    AppSettingsSection {
        Layout.topMargin: 12
        visible: page.advanced
        title: Translation.tr("When the rest of this takes effect")
        symbol: "schedule"
        description: Translation.tr("Everything below is handed to a program when it starts, and never afterwards. A change here reaches something you open next; it does not reach anything already running, which on a desktop is nearly everything. Logging out and back in is the only way to be sure the whole session has it.")

        HyprOptionNote {
            notes: [
                { "icon": "search_off", "text": Translation.tr("Nothing can be asked what a variable currently is, so this page never guesses. It reads the files, in the order Hyprland loads them, and shows what the next program will be given.") },
                { "icon": "layers", "text": Translation.tr("hyprland/env.lua runs first and is replaced on every update. This page writes into the block at the end of custom/env.lua, which runs after it and wins.") }
            ]
        }
    }

    AppSettingsSection {
        Layout.topMargin: 12
        visible: page.advanced
        title: Translation.tr("Presets")
        symbol: "widgets"
        description: Translation.tr("Sets of variables that only make sense together. Choosing one writes all of them and clears the ones the others used, so switching cannot leave half of the old setting behind.")

        Repeater {
            model: page.advanced ? HyprlandEnv.presets : []

            delegate: AppChoiceRow {
                id: preset

                required property var modelData

                readonly property var held: HyprlandEnv.presetState(preset.modelData.id)
                /// A preset for hardware this machine does not have is shown, because a config is
                /// carried between machines, but it does not pretend to be useful here.
                readonly property bool irrelevant: {
                    const detects = String(preset.modelData.detects ?? "");
                    return detects !== "" && HyprlandEnv.probe[detects] === false;
                }

                symbol: preset.modelData.icon
                title: preset.modelData.label
                description: {
                    const lines = [preset.modelData.detail];
                    if (preset.held.variant === "")
                        lines.push(Translation.tr("These variables are set to something this page does not recognise. Choosing an option below replaces them."));
                    for (const conflict of preset.held.elsewhere)
                        lines.push(conflict.source === "upstream"
                            ? Translation.tr("%1 comes from hyprland/env.lua. Setting it here overrides that.").arg(conflict.name)
                            : Translation.tr("%1 is written by hand at custom/env.lua line %2. Setting it here adds a line below that one, which wins.")
                                .arg(conflict.name).arg(conflict.line));
                    const blanked = HyprlandEnv.blankedNames(preset.modelData.id);
                    if (blanked.length > 0)
                        lines.push(Translation.tr("A config file cannot unset a variable, so turning this off writes %1 as empty rather than removing it. Every program here reads that as off.")
                            .arg(blanked.join(", ")));
                    if (preset.irrelevant)
                        lines.push(Translation.tr("No card of this kind was found on this machine, so nothing here would change anything."));
                    if (preset.modelData.note !== undefined)
                        lines.push(preset.modelData.note);
                    return lines.join("\n");
                }
                currentValue: preset.held.variant
                options: Array.from(preset.modelData.variants).map(variant => ({
                    "label": HyprlandEnv.variantMissing(variant)
                        ? Translation.tr("%1 — not installed").arg(variant.label) : variant.label,
                    "value": variant.id
                }))
                onSelected: value => HyprlandEnv.applyPreset(preset.modelData.id, value)
            }
        }
    }

    AppSettingsSection {
        Layout.topMargin: 12
        visible: page.advanced
        title: Translation.tr("Variables")
        symbol: "code"
        description: HyprlandEnv.claimedCount > 0
            ? Translation.tr("Everything custom/env.lua sets that the sections above do not already have a control for. %1 more are handled up there.")
                .arg(HyprlandEnv.claimedCount)
            : Translation.tr("Everything custom/env.lua sets.")

        Repeater {
            model: page.advanced ? HyprlandEnv.otherVariables : []

            delegate: VariableRow {
                required property var modelData

                variable: modelData
            }
        }

        HyprNavRow {
            buttonIcon: "add"
            text: Translation.tr("Add a variable")
            value: Translation.tr("Goes in custom/env.lua")
            onOpenSubPage: {
                HyprlandEnv.beginNew();
                HyprNavigation.open(page, Qt.resolvedUrl("HyprEnvEditorPage.qml"));
            }
        }

        HyprOptionNote {
            notes: {
                const out = [];
                const hand = HyprlandEnv.otherVariables.filter(row => row.source === "hand");
                if (hand.length > 0)
                    out.push({ "icon": "edit_note", "text": Translation.tr("%1 of these were written by hand. Changing one leaves its line alone and adds one below it, which runs afterwards.")
                        .arg(hand.length) });
                const blanked = HyprlandEnv.otherVariables.filter(row => row.value === "");
                if (blanked.length > 0)
                    out.push({ "icon": "backspace", "text": Translation.tr("%1 are set to nothing. A config file cannot unset a variable, so that is what turning one off looks like.")
                        .arg(blanked.length) });
                return out;
            }
        }
    }

    AppSettingsSection {
        Layout.topMargin: 12
        visible: page.advanced
        title: Translation.tr("Set before this page")
        symbol: "inventory"
        description: Translation.tr("hyprland/env.lua, which the shell ships and every update replaces. Listed so you can see what a variable of the same name here would be replacing.")

        Repeater {
            model: page.advanced ? HyprlandEnv.upstream : []

            delegate: AppSettingRow {
                required property var modelData

                symbol: modelData.unresolved ? "function" : "inventory"
                title: modelData.unresolved ? Translation.tr("Built in code, line %1").arg(modelData.line)
                    : modelData.name
                description: modelData.unresolved
                    ? Translation.tr("Not readable")
                    : (HyprlandEnv.plainValue(modelData.value) || Translation.tr("Empty"))
            }
        }

        HyprOptionNote {
            notes: {
                const out = [];
                const replaced = HyprlandEnv.upstream.filter(entry =>
                    entry.name !== "" && HyprlandGui.managedEnv[entry.name] !== undefined);
                if (replaced.length > 0)
                    out.push({ "icon": "swap_horiz", "text": Translation.tr("This page replaces %1 of them.")
                        .arg(replaced.length) });
                if (HyprlandEnv.late.length > 0)
                    out.push({ "icon": "layers", "text": Translation.tr("%1 more are set later still, by hyprland/variables.lua, which loads through the keybind file. A variable of one of those names cannot be changed from here.")
                        .arg(HyprlandEnv.late.length) });
                return out;
            }
        }
    }

    AppSettingsSection {
        Layout.topMargin: 12
        visible: page.advanced
        title: Translation.tr("Related settings")
        symbol: "link"

        Flow {
            Layout.fillWidth: true
            spacing: 6

            RelatedChip {
                pageId: "displays"
                label: Translation.tr("Displays")
            }

            RelatedChip {
                pageId: "languageTime"
                label: Translation.tr("Language & Time")
            }

            RelatedChip {
                pageId: "interfaceFonts"
                label: Translation.tr("Interface & Fonts")
            }
        }
    }

    HyprFooter {}

    /// One variable, however it got there. Hand-written ones open the same editor, which writes a
    /// managed line below rather than changing the line itself.
    component VariableRow: HyprNavRow {
        required property var variable

        buttonIcon: variable.source === "managed" ? "edit" : "edit_note"
        text: variable.name
        value: variable.value === "" ? Translation.tr("Empty") : variable.value
        onOpenSubPage: {
            HyprlandEnv.beginEdit(variable.name);
            HyprNavigation.open(page, Qt.resolvedUrl("HyprEnvEditorPage.qml"));
        }
    }
}
