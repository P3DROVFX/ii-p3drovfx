pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

/**
 * Settings -> Hyprland -> Layout.
 *
 * The tiling engine and everything that follows from it, plus the focus and workspace rules that
 * decide where attention goes once the windows are placed.
 *
 * The diagram is the point of the page: it runs the same arithmetic the layout does and draws
 * where the next window lands, so the options beside it stop being folklore. Only the engine that
 * is actually running shows its options, because the five of them share almost none. The two or
 * three settings people come back to are here; a door to the rest appears in advanced mode, and
 * says how many of them have been changed.
 */
HyprSubPage {
    id: page

    title: Translation.tr("Layout")
    subtitle: Translation.tr("Tiling, focus and workspaces")

    readonly property bool advanced: Config.options.hyprland.advancedSettings

    readonly property string engine:
        String(HyprlandGui.displayValue("general:layout", "dwindle") ?? "dwindle")
    readonly property var engines: ["dwindle", "master", "scrolling", "lua:zscroll", "monocle"]

    readonly property var engineKeys: ({
        "dwindle": ["dwindle:force_split", "dwindle:smart_split", "dwindle:default_split_ratio",
            "dwindle:split_bias"],
        "master": ["master:mfact", "master:orientation", "master:new_status"],
        "scrolling": ["scrolling:column_width", "scrolling:direction", "scrolling:wrap_focus",
            "scrolling:wrap_swapcol"]
    })

    /// zscroll's settings are Lua globals (custom/variables.lua) that its layout reads on every
    /// pass, not Hyprland options - there is nothing for hyprctl to report.
    function zscrollOn(name: string, fallback: bool): bool {
        const value = HyprlandGui.globalValue(name, fallback);
        return value === true || value === 1 || value === "true";
    }
    function zscrollNumber(name: string, fallback: real): real {
        const value = Number(HyprlandGui.globalValue(name, fallback));
        return isNaN(value) ? fallback : value;
    }

    /// A bool option as the hub shows it: what this page set, else what Hyprland reports.
    function isOn(key: string, fallback: bool): bool {
        const value = HyprlandGui.displayValue(key, fallback);
        return value === true || value === 1;
    }

    Component {
        id: dwindleOptions

        ColumnLayout {
            spacing: 16

            HyprSelect {
                id: dwindlePlacement
                bare: true

                // Two keys, one decision. smart_split takes the quarter the pointer is in and
                // overrides force_split while it is on, so it is a fourth answer to the same
                // question - as a switch of its own it needed a footnote to say so.
                readonly property bool smart: page.isOn("dwindle:smart_split", false)
                readonly property int side: Number(HyprlandGui.displayValue("dwindle:force_split", 0)) || 0

                keys: ["dwindle:force_split", "dwindle:smart_split"]
                title: Translation.tr("Where a new window goes")
                currentOverride: dwindlePlacement.smart ? "quarter"
                    : (["pointer", "left", "right"][dwindlePlacement.side] ?? "pointer")
                options: [
                    { "label": Translation.tr("The side the pointer is on"), "value": "pointer" },
                    { "label": Translation.tr("Left or top"), "value": "left" },
                    { "label": Translation.tr("Right or bottom"), "value": "right" },
                    { "label": Translation.tr("The quarter nearest the pointer"), "value": "quarter" }
                ]
                onSelected: newValue => HyprlandGui.batch(() => {
                    HyprlandGui.setKey("dwindle:smart_split", newValue === "quarter");
                    if (newValue !== "quarter")
                        HyprlandGui.setKey("dwindle:force_split", ({ "pointer": 0, "left": 1, "right": 2 })[newValue] ?? 0);
                })
            }

            HyprSlider {
                id: splitRatioSlider
                bare: true

                optionKey: "dwindle:default_split_ratio"
                defaultValue: 1
                text: Translation.tr("How evenly a window splits")
                // Hyprland spells this as a 0.1-1.9 number where 1 is even; what it means to
                // anyone looking at it is the share the first side takes.
                readonly property int firstShare:
                    Math.round(Math.max(0.08, Math.min(0.92, value / 2)) * 100)
                valueText: `${splitRatioSlider.firstShare}% / ${100 - splitRatioSlider.firstShare}%`
                from: 0.1
                to: 1.9
                stepSize: 0.05
            }

            HyprSelect {
                bare: true
                optionKey: "dwindle:split_bias"
                defaultValue: 0
                title: Translation.tr("Which window keeps that share")
                options: [
                    { "label": Translation.tr("The left or top one"), "value": 0 },
                    { "label": Translation.tr("The one already open"), "value": 1 }
                ]
            }
        }
    }

    Component {
        id: masterOptions

        ColumnLayout {
            spacing: 16

            HyprSlider {
                bare: true
                optionKey: "master:mfact"
                defaultValue: 0.55
                text: Translation.tr("Size of the master area")
                valueText: `${Math.round(value * 100)}%`
                from: 0.1
                to: 0.9
                stepSize: 0.01
            }

            HyprSelect {
                bare: true
                optionKey: "master:orientation"
                defaultValue: "left"
                title: Translation.tr("Where the master area sits")
                options: [
                    { "label": Translation.tr("Left"), "value": "left" },
                    { "label": Translation.tr("Right"), "value": "right" },
                    { "label": Translation.tr("Top"), "value": "top" },
                    { "label": Translation.tr("Bottom"), "value": "bottom" },
                    { "label": Translation.tr("Centre"), "value": "center" }
                ]
            }

            HyprSelect {
                bare: true
                optionKey: "master:new_status"
                defaultValue: "slave"
                title: Translation.tr("A new window becomes")
                options: [
                    { "label": Translation.tr("The master"), "value": "master" },
                    { "label": Translation.tr("Part of the stack"), "value": "slave" },
                    { "label": Translation.tr("Whatever the focused one is"), "value": "inherit" }
                ]
            }
        }
    }

    Component {
        id: scrollingOptions

        ColumnLayout {
            spacing: 16

            HyprSlider {
                bare: true
                optionKey: "scrolling:column_width"
                defaultValue: 0.5
                text: Translation.tr("Width of a new column")
                valueText: `${Math.round(value * 100)}%`
                from: 0.1
                to: 1
                stepSize: 0.01
            }

            HyprSelect {
                bare: true
                optionKey: "scrolling:direction"
                defaultValue: "right"
                title: Translation.tr("New columns appear on the")
                options: [
                    { "label": Translation.tr("Right"), "value": "right" },
                    { "label": Translation.tr("Left"), "value": "left" }
                ]
            }

            HyprSelect {
                id: scrollingWrap
                bare: true

                // Two switches that read as one question: what happens at the end of the row.
                readonly property bool focusWraps: page.isOn("scrolling:wrap_focus", true)
                readonly property bool movingWraps: page.isOn("scrolling:wrap_swapcol", true)

                keys: ["scrolling:wrap_focus", "scrolling:wrap_swapcol"]
                title: Translation.tr("Wrap around at the ends of the row")
                currentOverride: scrollingWrap.focusWraps
                    ? (scrollingWrap.movingWraps ? "both" : "focus")
                    : (scrollingWrap.movingWraps ? "moving" : "never")
                options: [
                    { "label": Translation.tr("Never"), "value": "never" },
                    { "label": Translation.tr("Focus only"), "value": "focus" },
                    { "label": Translation.tr("Focus and moving"), "value": "both" },
                    { "label": Translation.tr("Moving only"), "value": "moving" }
                ]
                onSelected: newValue => HyprlandGui.batch(() => {
                    HyprlandGui.setKey("scrolling:wrap_focus", newValue === "focus" || newValue === "both");
                    HyprlandGui.setKey("scrolling:wrap_swapcol", newValue === "both" || newValue === "moving");
                })
            }
        }
    }

    Component {
        id: zscrollOptions

        ColumnLayout {
            spacing: 16

            HyprSelect {
                bare: true
                title: Translation.tr("Windows in a row")
                keys: []
                currentOverride: Math.round(page.zscrollNumber("zscroll_windows_per_row", 2))
                options: [1, 2, 3, 4].map(count => ({ "label": String(count), "value": count }))
                onSelected: newValue => HyprlandGui.setGlobal("zscroll_windows_per_row", newValue)
            }

            HyprSelect {
                bare: true
                title: Translation.tr("Width change per Super + [ or ]")
                keys: []
                currentOverride: page.zscrollNumber("zscroll_resize_step", 0.05)
                options: [0.03, 0.05, 0.1].map(step => ({
                    "label": `${Math.round(step * 100)}%`, "value": step
                }))
                onSelected: newValue => HyprlandGui.setGlobal("zscroll_resize_step", newValue)
            }
        }
    }

    HyprPane {
        symbol: "dashboard"
        title: preview.engineName
        subtitle: preview.engineSummary

        GridLayout {
            Layout.fillWidth: true
            columns: page.wide ? 2 : 1
            columnSpacing: 24
            rowSpacing: 18
            uniformCellWidths: true

            HyprLayoutPreview {
                id: preview
                Layout.fillWidth: true
                Layout.maximumWidth: 480
                Layout.alignment: Qt.AlignTop | Qt.AlignHCenter
                engine: page.engine
            }

            Loader {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                visible: status === Loader.Ready
                sourceComponent: ({ "dwindle": dwindleOptions, "master": masterOptions,
                    "scrolling": scrollingOptions, "lua:zscroll": zscrollOptions })[page.engine] ?? null
            }
        }

        StyledText {
            Layout.fillWidth: true
            text: preview.captionLines.join(" ")
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.colors.colSubtext
            wrapMode: Text.WordWrap
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Repeater {
                model: page.engines

                delegate: EngineTile {}
            }
        }

        HyprOptionNote {
            bare: true
            keys: ["general:layout"].concat(page.engineKeys[page.engine] ?? [])
            notes: page.engines.includes(page.engine) ? [] : [{
                "icon": "help",
                "text": Translation.tr("The layout in use is \"%1\", which is neither built in nor drawn here. A Lua layout is written as lua:<name>.").arg(page.engine)
            }]
        }
    }

    AppSettingsSection {
        Layout.topMargin: 12
        visible: page.advanced && (moreDwindle.visible || moreMaster.visible || moreScrolling.visible)
        title: preview.engineName
        symbol: "tune"

        HyprNavRow {
            id: moreDwindle
            visible: page.engine === "dwindle"
            buttonIcon: "tune"
            text: Translation.tr("More dwindle settings")
            description: Translation.tr("Sideways splits, what a closing window leaves behind, dragging, scratchpad size")
            keys: ["dwindle:split_width_multiplier", "dwindle:preserve_split",
                "dwindle:use_active_for_splits", "dwindle:permanent_direction_override",
                "dwindle:smart_resizing", "dwindle:precise_mouse_move",
                "dwindle:special_scale_factor"]
            configPage: Qt.resolvedUrl("HyprDwindleAdvancedPage.qml")
        }

        HyprNavRow {
            id: moreMaster
            visible: page.engine === "master"
            buttonIcon: "tune"
            text: Translation.tr("More master settings")
            description: Translation.tr("Stack order, several masters, a centred master, dragging, scratchpad size")
            keys: ["master:new_on_top", "master:new_on_active", "master:allow_small_split",
                "master:always_keep_position", "master:focus_master_on_close",
                "master:slave_count_for_center_master", "master:center_master_fallback",
                "master:center_ignores_reserved", "master:smart_resizing", "master:drop_at_cursor",
                "master:special_scale_factor"]
            configPage: Qt.resolvedUrl("HyprMasterAdvancedPage.qml")
        }

        HyprNavRow {
            id: moreScrolling
            visible: page.engine === "scrolling"
            buttonIcon: "tune"
            text: Translation.tr("More scrolling settings")
            description: Translation.tr("A lone column, following focus, preset widths")
            keys: ["scrolling:fullscreen_on_one_column", "scrolling:follow_focus",
                "scrolling:follow_min_visible", "scrolling:focus_fit_method",
                "scrolling:explicit_column_widths"]
            configPage: Qt.resolvedUrl("HyprScrollingAdvancedPage.qml")
        }
    }

    Loader {
        active: page.engine === "lua:zscroll"
        visible: active
        Layout.fillWidth: true
        Layout.topMargin: 12

        sourceComponent: AppSettingsSection {
            title: Translation.tr("Rows (zscroll)")
            symbol: "view_agenda"
            description: Translation.tr("Windows fill rows left to right, then the next row down. The focused row fills the screen; the rows above and below peek through the outer gaps and can be clicked. The overview shows a workspace's rows side by side.")

            HyprToggle {
                buttonIcon: "fullscreen"
                text: Translation.tr("A window alone on its workspace fills the screen")
                switchOn: page.zscrollOn("zscroll_single_window_fills", true)
                textOn: Translation.tr("The only tiled window takes the whole row; the second one splits it.")
                textOff: Translation.tr("The only window keeps its slot width.")
                onRequested: wanted => HyprlandGui.setGlobal("zscroll_single_window_fills", wanted)
            }

            HyprToggle {
                buttonIcon: "format_align_center"
                text: Translation.tr("Centre a row that is not full")
                switchOn: page.zscrollOn("zscroll_center_incomplete_rows", false)
                textOn: Translation.tr("A row with free slots sits in the middle of the screen.")
                textOff: Translation.tr("A row with free slots starts at the left edge.")
                onRequested: wanted => HyprlandGui.setGlobal("zscroll_center_incomplete_rows", wanted)
            }

            HyprToggle {
                buttonIcon: "open_in_new"
                text: Translation.tr("A new window takes focus and brings its row")
                switchOn: page.zscrollOn("zscroll_focus_new_windows", true)
                textOn: Translation.tr("Opening an app on this workspace scrolls to its row.")
                textOff: Translation.tr("New windows join the end of the tape; the view stays where it is.")
                onRequested: wanted => HyprlandGui.setGlobal("zscroll_focus_new_windows", wanted)
            }

            HyprToggle {
                buttonIcon: "mouse"
                text: Translation.tr("Pointer follows keyboard navigation")
                switchOn: page.zscrollOn("zscroll_pointer_follows", true)
                textOn: Translation.tr("Moving focus with the keyboard or wheel centres the pointer on the new window.")
                textOff: Translation.tr("The pointer stays where it is.")
                onRequested: wanted => HyprlandGui.setGlobal("zscroll_pointer_follows", wanted)
            }

            HyprToggle {
                buttonIcon: "swap_vert"
                text: Translation.tr("Super + scroll moves between rows")
                switchOn: page.zscrollOn("zscroll_wheel_rows", true)
                textOn: Translation.tr("On a zscroll workspace the wheel walks rows; elsewhere it still switches workspaces.")
                textOff: Translation.tr("Super + scroll always switches workspaces.")
                onRequested: wanted => HyprlandGui.setGlobal("zscroll_wheel_rows", wanted)
            }

            HyprToggle {
                buttonIcon: "keyboard"
                text: Translation.tr("zscroll shortcuts")
                alwaysExplain: true
                switchOn: page.zscrollOn("zscroll_keybinds", false)
                textOn: Translation.tr("Super + arrows focus, Super + Shift + arrows swap, Super + [ ] resize, Super + ; ' change windows per row, Super + Shift + PgUp/PgDn move the row. Outside zscroll they do what they did before.")
                textOff: Translation.tr("Off by default, so no default shortcut is replaced. Turn it on to navigate zscroll from the keyboard.")
                onRequested: wanted => HyprlandGui.setGlobal("zscroll_keybinds", wanted)
            }

            HyprField {
                id: zscrollFullWidth

                readonly property string optionValue:
                    String(HyprlandGui.globalValue("zscroll_full_width_classes", "") ?? "")

                Layout.fillWidth: true
                icon: "fit_screen"
                text: Translation.tr("Apps that always get a whole row")
                placeholderText: Translation.tr("Window classes, comma separated (e.g. firefox, steam)")
                onOptionValueChanged: {
                    if (!zscrollFullWidth.textField.activeFocus)
                        zscrollFullWidth.inputText = zscrollFullWidth.optionValue;
                }
                Component.onCompleted: zscrollFullWidth.inputText = zscrollFullWidth.optionValue

                Connections {
                    target: zscrollFullWidth.textField

                    function onEditingFinished() {
                        const cleaned = zscrollFullWidth.inputText.split(",")
                            .map(name => name.trim()).filter(name => name !== "").join(", ");
                        if (cleaned !== zscrollFullWidth.optionValue)
                            HyprlandGui.setGlobal("zscroll_full_width_classes", cleaned);
                    }
                }
            }
        }
    }

    // Both scrolling layouts delegate their overview to the scrolloverview
    // plugin (yayuuu/hyprland-scroll-overview), built and loaded from here.
    // The options keep their zscroll_ names so existing configs still apply.
    Loader {
        active: page.engine === "scrolling" || page.engine === "lua:zscroll"
        visible: active
        Layout.fillWidth: true
        Layout.topMargin: 12

        sourceComponent: AppSettingsSection {
            title: Translation.tr("Overview")
            symbol: "overview_key"

            ZscrollPluginCard {}

            HyprToggle {
                buttonIcon: "overview_key"
                text: Translation.tr("Search opens over the plugin overview")
                alwaysExplain: true
                switchOn: page.zscrollOn("zscroll_super_overview", true)
                textOn: Translation.tr("On a scrolling or zscroll workspace, the search opens with the scrolloverview plugin zoomed out behind its bar, and both close together. Without the plugin loaded, the shell's regular overview is used.")
                textOff: Translation.tr("The search opens with the shell's regular overview.")
                onRequested: wanted => HyprlandGui.setGlobal("zscroll_super_overview", wanted)
            }

            HyprSelect {
                visible: page.zscrollOn("zscroll_super_overview", true)
                title: Translation.tr("Overview zoom")
                icon: "zoom_out"
                keys: []
                currentOverride: page.zscrollNumber("zscroll_overview_scale", 0.6)
                options: [0.4, 0.5, 0.6, 0.7].map(scale => ({
                    "label": `${Math.round(scale * 100)}%`, "value": scale
                }))
                onSelected: newValue => HyprlandGui.setGlobal("zscroll_overview_scale", newValue)
            }

            HyprSelect {
                visible: page.zscrollOn("zscroll_super_overview", true)
                title: Translation.tr("Overview lays workspaces out")
                icon: "view_stream"
                keys: []
                currentOverride: String(HyprlandGui.globalValue("zscroll_overview_layout", "vertical"))
                options: [
                    { "label": Translation.tr("Top to bottom"), "value": "vertical" },
                    { "label": Translation.tr("Side by side"), "value": "horizontal" }
                ]
                onSelected: newValue => HyprlandGui.setGlobal("zscroll_overview_layout", newValue)
            }
        }
    }

    AppSettingsSection {
        Layout.topMargin: 12
        title: Translation.tr("Focus")
        symbol: "center_focus_strong"

        HyprSwitch {
            optionKey: "misc:focus_on_activate"
            buttonIcon: "notifications_active"
            text: Translation.tr("An app asking for attention gets focus")
            textOn: Translation.tr("A window that asks to be raised takes focus from whatever you were doing.")
            textOff: Translation.tr("A window that asks to be raised is only marked urgent.")
        }

        HyprSwitch {
            optionKey: "binds:window_direction_monitor_fallback"
            defaultValue: true
            buttonIcon: "monitor"
            text: Translation.tr("Moving past the edge of a screen crosses to the next")
            textOn: Translation.tr("Moving focus off the last window in a direction carries on to the next screen.")
            textOff: Translation.tr("Moving focus stops at the edge of the screen.")
        }

        HyprNavRow {
            visible: page.advanced
            buttonIcon: "tune"
            text: Translation.tr("More focus settings")
            description: Translation.tr("Which neighbour is picked, fullscreen, groups")
            keys: ["binds:focus_preferred_method", "binds:movefocus_cycles_fullscreen",
                "binds:movefocus_cycles_groupfirst", "binds:ignore_group_lock"]
            configPage: Qt.resolvedUrl("HyprFocusAdvancedPage.qml")
        }

        HyprOptionNote {
            keys: ["misc:focus_on_activate", "binds:window_direction_monitor_fallback"]
        }
    }

    AppSettingsSection {
        Layout.topMargin: 12
        title: Translation.tr("Workspaces")
        symbol: "dashboard"

        HyprSelect {
            id: backAndForth

            // Two switches, one behaviour: what the shortcut of the workspace you are already on
            // does. The second one only means anything once the first is on.
            readonly property bool goesBack: page.isOn("binds:workspace_back_and_forth", false)
            readonly property bool cycles: page.isOn("binds:allow_workspace_cycles", false)

            keys: ["binds:workspace_back_and_forth", "binds:allow_workspace_cycles"]
            title: Translation.tr("The shortcut of the workspace you are already on")
            icon: "swap_horiz"
            currentOverride: !backAndForth.goesBack ? "nothing" : (backAndForth.cycles ? "cycle" : "back")
            options: [
                { "label": Translation.tr("Does nothing"), "value": "nothing" },
                { "label": Translation.tr("Goes back to the previous one"), "value": "back" },
                { "label": Translation.tr("Keeps flipping between the two"), "value": "cycle" }
            ]
            onSelected: newValue => HyprlandGui.batch(() => {
                HyprlandGui.setKey("binds:workspace_back_and_forth", newValue !== "nothing");
                if (newValue !== "nothing")
                    HyprlandGui.setKey("binds:allow_workspace_cycles", newValue === "cycle");
            })
        }

        HyprSelect {
            optionKey: "binds:workspace_center_on"
            defaultValue: 1
            title: Translation.tr("After switching, the pointer goes to")
            icon: "my_location"
            options: [
                { "label": Translation.tr("The middle of the screen"), "value": 0 },
                { "label": Translation.tr("The last window used there"), "value": 1 }
            ]
        }

        AppChoiceRow {
            visible: page.engine === "scrolling"
            symbol: "join"
            title: Translation.tr("Icon Merge")
            description: Translation.tr("Stacked windows in one scrolling column share one split workspace icon.")
            currentValue: Config.options.hyprland.layout?.scrolling?.workspace?.columnIcons ?? "none"
            options: [
                { "label": Translation.tr("Merge icon in column"), "value": "merge" },
                { "label": Translation.tr("Do not merge"), "value": "none" }
            ]
            onSelected: value => Config.options.hyprland.layout.scrolling.workspace.columnIcons = value
        }

        HyprNavRow {
            visible: page.advanced
            buttonIcon: "tune"
            text: Translation.tr("More workspace settings")
            description: Translation.tr("Scratchpad, pinned windows, scroll-wheel and drag thresholds")
            keys: ["binds:hide_special_on_workspace_change", "binds:allow_pin_fullscreen",
                "binds:scroll_event_delay", "binds:drag_threshold"]
            configPage: Qt.resolvedUrl("HyprWorkspacesAdvancedPage.qml")
        }

        HyprOptionNote {
            keys: ["binds:workspace_back_and_forth", "binds:allow_workspace_cycles",
                "binds:workspace_center_on"]
        }
    }

    AppSettingsSection {
        Layout.topMargin: 12
        title: Translation.tr("Workspace swipe")
        symbol: "swipe"

        HyprSlider {
            optionKey: "gestures:workspace_swipe_distance"
            defaultValue: 300
            integer: true
            buttonIcon: "straighten"
            text: Translation.tr("Finger travel for a full workspace")
            valueText: `${Math.round(value)} px`
            from: 50
            to: 2000
            stepSize: 10
        }

        HyprSwitch {
            optionKey: "gestures:workspace_swipe_invert"
            defaultValue: true
            buttonIcon: "swap_horiz"
            text: Translation.tr("Invert the touchpad direction")
            textOn: Translation.tr("The workspaces move with your fingers, the way pages do on a phone.")
            textOff: Translation.tr("The workspaces move against your fingers.")
        }

        HyprNavRow {
            visible: page.advanced
            buttonIcon: "tune"
            text: Translation.tr("Advanced workspace swipe")
            description: Translation.tr("When a swipe commits, direction lock, touchscreen, wrap-around")
            keys: ["gestures:workspace_swipe_cancel_ratio", "gestures:workspace_swipe_min_speed_to_force",
                "gestures:workspace_swipe_create_new", "gestures:workspace_swipe_forever",
                "gestures:workspace_swipe_use_r", "gestures:workspace_swipe_direction_lock",
                "gestures:workspace_swipe_direction_lock_threshold", "gestures:workspace_swipe_touch",
                "gestures:workspace_swipe_touch_invert"]
            configPage: Qt.resolvedUrl("HyprWorkspaceSwipeAdvancedPage.qml")
        }

        HyprOptionNote {
            keys: ["gestures:workspace_swipe_distance", "gestures:workspace_swipe_invert"]
        }
    }

    AppSettingsSection {
        Layout.topMargin: 12
        title: Translation.tr("Related settings")
        symbol: "link"

        Flow {
            Layout.fillWidth: true
            spacing: 8

            RelatedChip {
                pageId: "windows"
                label: Translation.tr("Windows")
            }

            RelatedChip {
                pageId: "tiling"
                label: Translation.tr("Window tiling")
            }

            RelatedChip {
                pageId: "workspaces"
                label: Translation.tr("Workspaces")
            }

            RelatedChip {
                pageId: "touchGestures"
                label: Translation.tr("Touch & gestures")
            }
        }
    }

    HyprFooter {}

    /// One engine: a small picture of what it does with the options as they are set, and its name.
    component EngineTile: RippleButton {
        id: tile

        required property string modelData
        readonly property bool chosen: tile.modelData === page.engine

        Layout.fillWidth: true
        Layout.preferredWidth: 1
        implicitHeight: 124
        padding: 10
        enabled: HyprlandGui.shellOwned("general:layout") === ""
        buttonRadius: Appearance.rounding.large
        colBackground: tile.chosen ? Appearance.colors.colSecondaryContainer : Appearance.colors.colLayer2
        colBackgroundHover: tile.chosen ? Appearance.colors.colSecondaryContainerHover : Appearance.colors.colLayer2Hover
        colRipple: tile.chosen ? Appearance.colors.colSecondaryContainerActive : Appearance.colors.colLayer2Active
        Accessible.name: picture.engineName
        onClicked: HyprlandGui.setKey("general:layout", tile.modelData)

        contentItem: ColumnLayout {
            spacing: 8

            HyprLayoutPreview {
                id: picture
                Layout.fillWidth: true
                Layout.fillHeight: true
                engine: tile.modelData
                labels: false
                gap: 2
                windowRadius: 5
                colScreen: "transparent"
                colWindow: tile.chosen
                    ? ColorUtils.applyAlpha(Appearance.colors.colOnSecondaryContainer, 0.25) : Appearance.colors.colLayer3
            }

            StyledText {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: tile.modelData === "lua:zscroll" ? Translation.tr("Rows") : picture.engineName
                elide: Text.ElideRight
                font.pixelSize: Appearance.font.pixelSize.smaller
                font.weight: Font.Bold
                color: tile.chosen ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer2
            }
        }
    }
}
